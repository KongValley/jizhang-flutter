import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/app.dart';
import 'package:jizhang_app/core/file_io.dart';
import 'package:jizhang_app/core/models.dart';
import 'package:jizhang_app/core/storage.dart';
import 'package:jizhang_app/core/store.dart';
import 'package:jizhang_app/core/turso_client.dart';
import 'package:jizhang_app/core/turso_env.dart';
import 'package:jizhang_app/core/turso_sync.dart';
import 'package:jizhang_app/pages/settings_page.dart';
import 'package:jizhang_app/theme/app_theme.dart';

class _NoopFileIo implements FileIo {
  @override
  Future<bool> saveTextFile({
    required String fileName,
    required String content,
    required String mimeType,
    String? dialogTitle,
  }) async => true;

  @override
  Future<String?> pickJsonText({String? dialogTitle}) async => null;
}

class _FakeTursoServer implements TursoHttpTransport {
  _FakeTursoServer({this.expectedToken = 'valid-token'});

  final String expectedToken;
  bool schemaCreated = false;
  TursoRemoteSnapshot? row;
  int? forceHttpError;

  @override
  Future<TursoHttpResponse> postJson({
    required Uri url,
    required Map<String, String> headers,
    required String body,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (forceHttpError != null) {
      return TursoHttpResponse(statusCode: forceHttpError!, body: '{}');
    }
    if (headers['Authorization'] != 'Bearer $expectedToken') {
      return const TursoHttpResponse(statusCode: 401, body: 'Unauthorized');
    }

    final decoded = jsonDecode(body) as Map<String, dynamic>;
    final requests = decoded['requests'] as List<dynamic>;
    final results = <Map<String, dynamic>>[];

    for (final req in requests) {
      final reqMap = req as Map<String, dynamic>;
      final type = reqMap['type'];
      if (type == 'close') {
        results.add({
          'type': 'ok',
          'response': {'type': 'close'},
        });
        continue;
      }
      if (type == 'execute') {
        final stmt = reqMap['stmt'] as Map<String, dynamic>;
        final sql = (stmt['sql'] as String).trim();
        final rawArgs = (stmt['args'] as List<dynamic>?) ?? const [];
        final args = rawArgs.map((a) {
          final m = a as Map<String, dynamic>;
          if (m['type'] == 'integer') return int.parse(m['value'].toString());
          if (m['type'] == 'null') return null;
          return m['value']?.toString();
        }).toList();

        if (sql.startsWith('CREATE TABLE IF NOT EXISTS ledger_sync')) {
          schemaCreated = true;
          results.add(_okExecute(rows: const [], affected: 0));
        } else if (sql.startsWith('SELECT rev, updated_at, device_id, payload')) {
          if (!schemaCreated) {
            results.add({
              'type': 'error',
              'error': {'message': 'no such table: ledger_sync'},
            });
          } else if (row == null) {
            results.add(_okExecute(rows: const [], affected: 0));
          } else {
            results.add(
              _okExecute(
                rows: [
                  [
                    {'type': 'integer', 'value': row!.rev.toString()},
                    {'type': 'integer', 'value': row!.updatedAt.toString()},
                    {'type': 'text', 'value': row!.deviceId},
                    {'type': 'text', 'value': row!.payloadRaw},
                  ],
                ],
                affected: 0,
              ),
            );
          }
        } else if (sql.startsWith('INSERT INTO ledger_sync')) {
          if (row == null) {
            row = TursoRemoteSnapshot(
              rev: 1,
              updatedAt: args[1] as int,
              deviceId: args[2] as String,
              payloadRaw: args[3] as String,
            );
            results.add(_okExecute(rows: const [], affected: 1));
          } else {
            results.add(_okExecute(rows: const [], affected: 0));
          }
        } else if (sql.startsWith('UPDATE ledger_sync')) {
          final nextRev = args[0] as int;
          final updatedAt = args[1] as int;
          final deviceId = args[2] as String;
          final payload = args[3] as String;
          final expectedRev = args[5] as int;
          if (row != null && row!.rev == expectedRev) {
            row = TursoRemoteSnapshot(
              rev: nextRev,
              updatedAt: updatedAt,
              deviceId: deviceId,
              payloadRaw: payload,
            );
            results.add(_okExecute(rows: const [], affected: 1));
          } else {
            results.add(_okExecute(rows: const [], affected: 0));
          }
        } else {
          results.add({
            'type': 'error',
            'error': {'message': 'unexpected SQL: $sql'},
          });
        }
      }
    }

    return TursoHttpResponse(
      statusCode: 200,
      body: jsonEncode({'baton': null, 'base_url': null, 'results': results}),
    );
  }

  static Map<String, dynamic> _okExecute({
    required List<List<Map<String, dynamic>>> rows,
    required int affected,
  }) => {
    'type': 'ok',
    'response': {
      'type': 'execute',
      'result': {
        'cols': const [],
        'rows': rows,
        'affected_row_count': affected,
      },
    },
  };
}

void main() {
  group('normalizeTursoBaseUrl', () {
    test('规范化 libsql / turso / 裸域名 / https 地址并拒绝非法输入', () {
      expect(
        normalizeTursoBaseUrl(
          'libsql://jizhang-kongvalley.aws-ap-northeast-1.turso.io',
        ),
        'https://jizhang-kongvalley.aws-ap-northeast-1.turso.io',
      );
      expect(
        normalizeTursoBaseUrl('turso://demo-org.turso.io/'),
        'https://demo-org.turso.io',
      );
      expect(
        normalizeTursoBaseUrl('demo-org.turso.io'),
        'https://demo-org.turso.io',
      );
      expect(
        () => normalizeTursoBaseUrl('   '),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => normalizeTursoBaseUrl('ftp://demo-org.turso.io'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('TursoClient & TursoSyncService', () {
    test('设备 A 上传初始数据后，全新设备 B 自动拉取云端，且 Token 绝不进入 JSON 备份', () async {
      final server = _FakeTursoServer(expectedToken: 'secret-rw-token');

      // 设备 A（例如 Windows 端）
      final adapterA = InMemoryStorageAdapter();
      final storeA = AppStore(
        adapter: adapterA,
        debounceDuration: const Duration(milliseconds: 5),
      );
      addTearDown(storeA.dispose);
      storeA.addTransaction(
        type: TxType.expense,
        amount: 3500,
        categoryId: 'c-food',
        accountId: 'a-wechat',
        note: '午饭牛肉面',
        date: '2026-12-02',
      );
      storeA.flushSave();

      final syncA = TursoSyncService(
        store: storeA,
        adapter: adapterA,
        transport: server,
        autoSyncDelay: const Duration(milliseconds: 20),
      );
      addTearDown(syncA.dispose);

      await syncA.saveAndVerifyConfig(
        databaseUrl: defaultTursoDatabaseUrl,
        authToken: 'secret-rw-token',
        autoSync: false,
      );
      final pushRes = await syncA.syncNow();
      expect(pushRes.kind, SyncOutcomeKind.pushed);
      expect(syncA.config.lastSyncRev, 1);
      expect(syncA.config.dirty, isFalse);
      expect(server.row?.rev, 1);

      // 确认导出的 JSON 备份中绝不包含 Token
      final backupJson = toBackup(storeA.data);
      expect(backupJson, isNot(contains('secret-rw-token')));

      // 设备 B（例如 红米 Turbo 4 Pro 新装）
      final adapterB = InMemoryStorageAdapter();
      final storeB = AppStore(
        adapter: adapterB,
        debounceDuration: const Duration(milliseconds: 5),
      );
      addTearDown(storeB.dispose);
      final syncB = TursoSyncService(
        store: storeB,
        adapter: adapterB,
        transport: server,
        autoSyncDelay: const Duration(milliseconds: 20),
      );
      addTearDown(syncB.dispose);

      await syncB.saveAndVerifyConfig(
        databaseUrl: defaultTursoDatabaseUrl,
        authToken: 'secret-rw-token',
        autoSync: false,
      );
      final pullRes = await syncB.syncNow();
      expect(pullRes.kind, SyncOutcomeKind.pulled);
      expect(syncB.config.lastSyncRev, 1);
      expect(storeB.data.transactions.length, 1);
      expect(storeB.data.transactions.first.note, '午饭牛肉面');
      // 拉取同步不应触发本地 dirty 回环
      expect(syncB.config.dirty, isFalse);
    });

    test('双端离线并发编辑产生冲突时绝不静默覆盖，支持智能合并', () async {
      final server = _FakeTursoServer(expectedToken: 'tok');

      final adapterA = InMemoryStorageAdapter();
      final storeA = AppStore(
        adapter: adapterA,
        debounceDuration: const Duration(milliseconds: 5),
      );
      addTearDown(storeA.dispose);
      final syncA = TursoSyncService(
        store: storeA,
        adapter: adapterA,
        transport: server,
      );
      addTearDown(syncA.dispose);
      await syncA.saveAndVerifyConfig(
        databaseUrl: defaultTursoDatabaseUrl,
        authToken: 'tok',
        autoSync: false,
      );
      storeA.addTransaction(
        type: TxType.expense,
        amount: 2000,
        categoryId: 'c-food',
        accountId: 'a-cash',
        note: '早餐',
        date: '2026-12-01',
      );
      expect((await syncA.syncNow()).kind, SyncOutcomeKind.pushed);

      // 设备 B 同步到 rev 1 后再离线记一笔并推到 rev 2
      final adapterB = InMemoryStorageAdapter();
      final storeB = AppStore(
        adapter: adapterB,
        debounceDuration: const Duration(milliseconds: 5),
      );
      addTearDown(storeB.dispose);
      final syncB = TursoSyncService(
        store: storeB,
        adapter: adapterB,
        transport: server,
      );
      addTearDown(syncB.dispose);
      await syncB.saveAndVerifyConfig(
        databaseUrl: defaultTursoDatabaseUrl,
        authToken: 'tok',
        autoSync: false,
      );
      expect((await syncB.syncNow()).kind, SyncOutcomeKind.pulled);
      storeB.addTransaction(
        type: TxType.expense,
        amount: 5000,
        categoryId: 'c-transport',
        accountId: 'a-alipay',
        note: '打车',
        date: '2026-12-02',
      );
      expect((await syncB.syncNow()).kind, SyncOutcomeKind.pushed);
      expect(server.row?.rev, 2);

      // 同时设备 A 在本地 rev 1 基础上又记了一笔
      storeA.addTransaction(
        type: TxType.expense,
        amount: 3200,
        categoryId: 'c-food',
        accountId: 'a-wechat',
        note: '咖啡',
        date: '2026-12-02',
      );
      final conflictRes = await syncA.syncNow();
      expect(conflictRes.kind, SyncOutcomeKind.conflict);
      expect(syncA.status, SyncStatus.conflict);
      expect(server.row?.rev, 2); // 云端未被静默覆盖

      // 执行智能合并
      final mergedRes = await syncA.syncNow(
        conflictResolution: SyncConflictResolution.smartMerge,
      );
      expect(mergedRes.kind, SyncOutcomeKind.merged);
      expect(syncA.config.lastSyncRev, 3);
      expect(server.row?.rev, 3);
      final notes = storeA.data.transactions.map((t) => t.note).toSet();
      expect(notes, {'早餐', '打车', '咖啡'});
    });

    test('本地只读损坏保护状态下拒绝云端同步写入', () async {
      final server = _FakeTursoServer(expectedToken: 'tok');
      final adapter = InMemoryStorageAdapter();
      adapter.store[storageKey] = '{corrupted';
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 5),
      );
      addTearDown(store.dispose);
      final sync = TursoSyncService(
        store: store,
        adapter: adapter,
        transport: server,
      );
      addTearDown(sync.dispose);

      final res = await sync.syncNow();
      expect(res.kind, SyncOutcomeKind.corrupted);
    });

    test('Token 错误返回友好鉴权报错', () async {
      final server = _FakeTursoServer(expectedToken: 'right-token');
      final adapter = InMemoryStorageAdapter();
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 5),
      );
      addTearDown(store.dispose);
      final sync = TursoSyncService(
        store: store,
        adapter: adapter,
        transport: server,
      );
      addTearDown(sync.dispose);

      await expectLater(
        sync.saveAndVerifyConfig(
          databaseUrl: defaultTursoDatabaseUrl,
          authToken: 'wrong-token',
          autoSync: false,
        ),
        throwsA(
          isA<TursoException>().having(
            (e) => e.message,
            'message',
            contains('Token 无效'),
          ),
        ),
      );
    });
  });

  group('Turso 云同步 UI', () {
    testWidgets('我的页配置 Turso Token 并完成首次同步', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final server = _FakeTursoServer(expectedToken: 'ui-token');
      final adapter = InMemoryStorageAdapter();
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);
      store.addTransaction(
        type: TxType.expense,
        amount: 1500,
        categoryId: 'c-food',
        accountId: 'a-wechat',
        note: '测试同步',
        date: '2026-12-02',
      );
      store.updateSettings(seenBadges: ['first-tx']);

      final syncService = TursoSyncService(
        store: store,
        adapter: adapter,
        transport: server,
      );
      addTearDown(syncService.dispose);

      await tester.pumpWidget(
        StoreScope(
          store: store,
          child: SyncScope(
            syncService: syncService,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: SettingsPage(
                  onOpenAchievements: () {},
                  fileIo: _NoopFileIo(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Turso 云同步'),
        200,
        scrollable: scrollable,
      );
      expect(find.text('未配置'), findsOneWidget);

      await tester.tap(find.text('Turso 云同步'));
      await tester.pumpAndSettle();
      expect(find.text('保存并立即同步'), findsOneWidget);

      // 第二个输入框为 Auth Token
      await tester.enterText(find.byType(TextField).at(1), 'ui-token');
      await tester.tap(find.text('保存并立即同步'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));

      expect(syncService.config.isConfigured, isTrue);
      expect(syncService.config.lastSyncRev, 1);
      expect(server.row?.rev, 1);
      expect(find.text('已同步'), findsOneWidget);
      expect(find.text('立即同步'), findsOneWidget);
    });

    testWidgets('完整 App 在 SyncScope 下支持云同步配置无异常', (tester) async {
      tester.view.physicalSize = const Size(1280, 2772);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final server = _FakeTursoServer(expectedToken: 'app-tok');
      final adapter = InMemoryStorageAdapter();
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);
      final sync = TursoSyncService(
        store: store,
        adapter: adapter,
        transport: server,
      );
      addTearDown(sync.dispose);

      await tester.pumpWidget(
        JizhangApp(store: store, syncService: sync, fileIo: _NoopFileIo()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Turso 云同步'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Turso 云同步'), findsOneWidget);
    });

    testWidgets('检测到 envConfig 时弹窗提供从 .env 填入并成功保存同步', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final server = _FakeTursoServer(expectedToken: 'dotenv-ui-token==');
      final adapter = InMemoryStorageAdapter();
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      // 模拟用户曾手动清除过配置，但本地 .env 中仍有配置
      final sync = TursoSyncService(
        store: store,
        adapter: adapter,
        transport: server,
        envConfig: const TursoEnvConfig(
          databaseUrl: defaultTursoDatabaseUrl,
          authToken: 'dotenv-ui-token==',
          autoSync: true,
          sourceDescription: '.env',
        ),
      );
      addTearDown(sync.dispose);
      sync.clearConfig();

      await tester.pumpWidget(
        StoreScope(
          store: store,
          child: SyncScope(
            syncService: sync,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: SettingsPage(
                  onOpenAchievements: () {},
                  fileIo: _NoopFileIo(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Turso 云同步'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Turso 云同步'));
      await tester.pumpAndSettle();

      expect(find.text('从 .env 填入'), findsOneWidget);
      await tester.tap(find.text('从 .env 填入'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('保存并立即同步'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));

      expect(sync.config.isConfigured, isTrue);
      expect(sync.config.tokenSource, 'env');
      expect(sync.config.manuallyCleared, isFalse);
      expect(sync.config.lastSyncRev, 1);
    });
  });

  group('.env 配置读取与同步服务集成', () {
    test('parseDotEnvContent 支持注释、export、引号、BOM、CRLF 与等号尾缀', () {
      const sample =
          '\uFEFF# 注释行\r\n'
          'export TURSO_DATABASE_URL="libsql://demo.turso.io"\r\n'
          "TURSO_AUTH_TOKEN='abc==def=' # inline comment\r\n"
          'TURSO_AUTO_SYNC=false\r\n'
          'EMPTY_KEY=\r\n';
      final parsed = parseDotEnvContent(sample);
      expect(parsed['TURSO_DATABASE_URL'], 'libsql://demo.turso.io');
      expect(parsed['TURSO_AUTH_TOKEN'], 'abc==def=');
      expect(parsed['TURSO_AUTO_SYNC'], 'false');
      expect(parsed['EMPTY_KEY'], '');
    });

    test('TursoEnvLoader 按 .env.local > .env 合并且忽略空值', () async {
      final dir = await Directory.systemTemp.createTemp('jizhang_env_test_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      await File('${dir.path}/.env').writeAsString(
        'TURSO_DATABASE_URL=libsql://base.turso.io\n'
        'TURSO_AUTH_TOKEN=base-tok\n'
        'TURSO_AUTO_SYNC=false\n',
      );
      await File('${dir.path}/.env.local').writeAsString(
        'TURSO_DATABASE_URL=\n'
        'TURSO_AUTH_TOKEN=local-tok\n',
      );

      final env = await TursoEnvLoader.load(
        searchDirectories: [dir],
        processEnvironment: const {},
        includeDartDefines: false,
      );
      expect(env.databaseUrl, 'libsql://base.turso.io');
      expect(env.authToken, 'local-tok');
      expect(env.autoSync, isFalse);
      expect(env.sourceDescription, contains('.env.local'));

      final overridden = await TursoEnvLoader.load(
        searchDirectories: [dir],
        processEnvironment: const {'TURSO_AUTH_TOKEN': 'proc-tok'},
        includeDartDefines: false,
      );
      expect(overridden.authToken, 'proc-tok');
      expect(overridden.databaseUrl, 'libsql://base.turso.io');
    });

    test('TursoSyncService 从 envConfig 自动填充、跟随轮换且不覆盖手动配置或清除状态', () async {
      final server = _FakeTursoServer(expectedToken: 'env-tok-2');
      final adapter = InMemoryStorageAdapter();

      final store1 = AppStore(adapter: adapter);
      final sync1 = TursoSyncService(
        store: store1,
        adapter: adapter,
        transport: server,
        envConfig: const TursoEnvConfig(
          databaseUrl: defaultTursoDatabaseUrl,
          authToken: 'env-tok-1',
          autoSync: false,
        ),
      );
      expect(sync1.config.isConfigured, isTrue);
      expect(sync1.config.authToken, 'env-tok-1');
      expect(sync1.config.autoSync, isFalse);
      expect(sync1.config.tokenSource, 'env');
      sync1.dispose();
      store1.dispose();

      // Token 在 .env 中轮换后，下次启动自动更新并同步成功
      final store2 = AppStore(adapter: adapter);
      final sync2 = TursoSyncService(
        store: store2,
        adapter: adapter,
        transport: server,
        envConfig: const TursoEnvConfig(
          databaseUrl: defaultTursoDatabaseUrl,
          authToken: 'env-tok-2',
        ),
      );
      expect(sync2.config.authToken, 'env-tok-2');
      final push = await sync2.syncNow();
      expect(push.kind, SyncOutcomeKind.pushed);

      // 显式清除配置后，即使 .env 存在也不会擅自重新启用
      sync2.clearConfig();
      sync2.dispose();
      store2.dispose();

      final store3 = AppStore(adapter: adapter);
      final sync3 = TursoSyncService(
        store: store3,
        adapter: adapter,
        transport: server,
        envConfig: const TursoEnvConfig(
          databaseUrl: defaultTursoDatabaseUrl,
          authToken: 'env-tok-2',
        ),
      );
      expect(sync3.config.isConfigured, isFalse);
      expect(sync3.config.manuallyCleared, isTrue);

      // 手动保存后 tokenSource='manual'，不再受后续 .env 覆盖
      await sync3.saveAndVerifyConfig(
        databaseUrl: defaultTursoDatabaseUrl,
        authToken: 'env-tok-2',
        autoSync: true,
      );
      sync3.dispose();
      store3.dispose();

      final store4 = AppStore(adapter: adapter);
      final sync4 = TursoSyncService(
        store: store4,
        adapter: adapter,
        transport: server,
        envConfig: const TursoEnvConfig(
          databaseUrl: defaultTursoDatabaseUrl,
          authToken: 'other-env-tok',
        ),
      );
      expect(sync4.config.tokenSource, 'manual');
      expect(sync4.config.authToken, 'env-tok-2');
      sync4.dispose();
      store4.dispose();
    });

    test('URL 校验与 Token 脱敏边界：大小写协议、去查询串、禁明文 HTTP、短 Token 脱敏', () {
      expect(
        normalizeTursoBaseUrl('LIBSQL://my-db.turso.io/path?foo=bar#frag'),
        'https://my-db.turso.io/path',
      );
      expect(
        normalizeTursoBaseUrl('TURSO://user:pass@my-db.turso.io'),
        'https://my-db.turso.io',
      );
      expect(
        normalizeTursoBaseUrl('http://127.0.0.1:8080/'),
        'http://127.0.0.1:8080',
      );
      expect(
        () => normalizeTursoBaseUrl('http://example.com'),
        throwsFormatException,
      );

      expect(
        const TursoEnvConfig(databaseUrl: '', authToken: 'a').maskedToken,
        '***',
      );
      expect(
        const TursoEnvConfig(databaseUrl: '', authToken: 'abcd').maskedToken,
        '***',
      );
      expect(
        const TursoEnvConfig(databaseUrl: '', authToken: 'abcdef').maskedToken,
        'ab***',
      );
      expect(
        const TursoEnvConfig(
          databaseUrl: '',
          authToken: 'abcd1234wxyz',
        ).maskedToken,
        'abcd12...wxyz',
      );
    });

    test('mergeAppData 支持墓碑删除传递、非空账本识别及同日自动周期单去重', () {
      final base = seedData();
      final deletedTx = LedgerTransaction(
        id: 'tx-del',
        type: TxType.expense,
        amount: 500,
        categoryId: 'c-food',
        accountId: 'a-cash',
        note: '将被删除',
        date: '2026-03-01',
        createdAt: 100,
        updatedAt: 100,
      );
      final autoLocal = LedgerTransaction(
        id: 't-local-auto',
        type: TxType.expense,
        amount: 300000,
        categoryId: 'c-home',
        accountId: 'a-bank',
        note: '房租',
        date: '2026-03-01',
        sourceRuleId: 'r-rent',
        createdAt: 100,
        updatedAt: 110,
      );
      final autoRemote = LedgerTransaction(
        id: 't-remote-auto',
        type: TxType.expense,
        amount: 300000,
        categoryId: 'c-home',
        accountId: 'a-bank',
        note: '房租',
        date: '2026-03-01',
        sourceRuleId: 'r-rent',
        createdAt: 100,
        updatedAt: 105,
      );

      final local = base.copyWith(
        transactions: [autoLocal],
        tombstones: const {'tx:tx-del': 200},
        updatedAt: 300,
      );
      final remote = base.copyWith(
        transactions: [deletedTx, autoRemote],
        updatedAt: 250,
      );

      expect(isInitialEmptyLedger(local), isFalse);
      final merged = mergeAppData(local, remote);
      expect(merged.transactions.any((t) => t.id == 'tx-del'), isFalse);
      expect(
        merged.transactions.where((t) => t.sourceRuleId == 'r-rent'),
        hasLength(1),
      );
      expect(merged.transactions.first.id, 't-local-auto');
    });

    test('smartMerge 在双端冲突时合并本地与云端新改动而非丢失本地编辑', () async {
      final server = _FakeTursoServer(expectedToken: 'tok');
      final remoteBase = seedData().copyWith(
        transactions: [
          LedgerTransaction(
            id: 'tx-v1',
            type: TxType.expense,
            amount: 1000,
            categoryId: 'c-food',
            accountId: 'a-cash',
            note: '公共基础',
            date: '2026-03-01',
            createdAt: 1,
            updatedAt: 1,
          ),
        ],
        updatedAt: 10,
      );
      server.schemaCreated = true;
      server.row = TursoRemoteSnapshot(
        rev: 1,
        updatedAt: 10,
        deviceId: 'dev-b',
        payloadRaw: jsonEncode(remoteBase.toJson()),
      );

      final adapter = InMemoryStorageAdapter();
      final store = AppStore(adapter: adapter);
      final sync = TursoSyncService(
        store: store,
        adapter: adapter,
        transport: server,
      );
      addTearDown(() {
        sync.dispose();
        store.dispose();
      });

      await sync.saveAndVerifyConfig(
        databaseUrl: defaultTursoDatabaseUrl,
        authToken: 'tok',
        autoSync: false,
      );
      expect((await sync.syncNow()).kind, SyncOutcomeKind.pulled);

      // 本地新增一笔（dirty=true）
      store.addTransaction(
        type: TxType.expense,
        amount: 2500,
        categoryId: 'c-food',
        accountId: 'a-cash',
        note: '本地新增',
        date: '2026-03-02',
      );
      // 同时远端也推进到 rev=2
      final remoteV2 = remoteBase.copyWith(
        transactions: [
          ...remoteBase.transactions,
          LedgerTransaction(
            id: 'tx-v2',
            type: TxType.expense,
            amount: 3500,
            categoryId: 'c-food',
            accountId: 'a-cash',
            note: '远端新增',
            date: '2026-03-03',
            createdAt: 20,
            updatedAt: 20,
          ),
        ],
        updatedAt: 20,
      );
      server.row = TursoRemoteSnapshot(
        rev: 2,
        updatedAt: 20,
        deviceId: 'dev-b',
        payloadRaw: jsonEncode(remoteV2.toJson()),
      );

      final conflict = await sync.syncNow();
      expect(conflict.kind, SyncOutcomeKind.conflict);

      final mergedOutcome = await sync.syncNow(
        conflictResolution: SyncConflictResolution.smartMerge,
      );
      expect(mergedOutcome.kind, SyncOutcomeKind.merged);
      expect(server.row!.rev, 3);
      final notes = store.data.transactions.map((t) => t.note).toSet();
      expect(notes, containsAll(<String>['公共基础', '本地新增', '远端新增']));
    });

    test('clearConfig 会递增 epoch 并安全取消进行中的同步，不覆盖本地状态', () async {
      final server = _FakeTursoServer(expectedToken: 'tok');
      final remoteData = seedData().copyWith(
        transactions: [
          LedgerTransaction(
            id: 'tx-remote',
            type: TxType.expense,
            amount: 9999,
            categoryId: 'c-food',
            accountId: 'a-cash',
            note: '远端记录',
            date: '2026-03-05',
            createdAt: 100,
            updatedAt: 100,
          ),
        ],
        updatedAt: 100,
      );
      server.schemaCreated = true;
      server.row = TursoRemoteSnapshot(
        rev: 1,
        updatedAt: 100,
        deviceId: 'dev-other',
        payloadRaw: jsonEncode(remoteData.toJson()),
      );

      final selectGate = Completer<void>();
      final slowTransport = _PausedSelectTransport(server, selectGate);

      final adapter = InMemoryStorageAdapter();
      final store = AppStore(adapter: adapter);
      final sync = TursoSyncService(
        store: store,
        adapter: adapter,
        transport: slowTransport,
      );
      addTearDown(() {
        sync.dispose();
        store.dispose();
      });

      await sync.saveAndVerifyConfig(
        databaseUrl: defaultTursoDatabaseUrl,
        authToken: 'tok',
        autoSync: false,
      );

      slowTransport.pauseNextSelect = true;
      final inFlight = sync.syncNow();
      await slowTransport.enteredSelect.future;

      // 在网络响应回来之前清除同步配置
      sync.clearConfig();
      selectGate.complete();

      final outcome = await inFlight;
      expect(outcome.kind, SyncOutcomeKind.notConfigured);
      expect(sync.config.isConfigured, isFalse);
      expect(store.data.transactions, isEmpty);
    });

    test('有后台同步进行中时，带 conflictResolution 的 syncNow 会等待其完成再执行决议', () async {
      final server = _FakeTursoServer(expectedToken: 'tok');
      final remoteData = seedData().copyWith(
        transactions: [
          LedgerTransaction(
            id: 'tx-remote',
            type: TxType.expense,
            amount: 5500,
            categoryId: 'c-food',
            accountId: 'a-cash',
            note: '云端最终版',
            date: '2026-03-06',
            createdAt: 200,
            updatedAt: 200,
          ),
        ],
        updatedAt: 200,
      );
      server.schemaCreated = true;
      server.row = TursoRemoteSnapshot(
        rev: 1,
        updatedAt: 200,
        deviceId: 'dev-other',
        payloadRaw: jsonEncode(remoteData.toJson()),
      );

      final gate = Completer<void>();
      final slowTransport = _PausedSelectTransport(server, gate);
      final adapter = InMemoryStorageAdapter();
      final store = AppStore(adapter: adapter);
      final sync = TursoSyncService(
        store: store,
        adapter: adapter,
        transport: slowTransport,
      );
      addTearDown(() {
        sync.dispose();
        store.dispose();
      });

      await sync.saveAndVerifyConfig(
        databaseUrl: defaultTursoDatabaseUrl,
        authToken: 'tok',
        autoSync: false,
      );
      store.addTransaction(
        type: TxType.expense,
        amount: 1200,
        categoryId: 'c-food',
        accountId: 'a-cash',
        note: '本地冲突版',
        date: '2026-03-06',
      );

      slowTransport.pauseNextSelect = true;
      final firstRun = sync.syncNow();
      await slowTransport.enteredSelect.future;

      // 在第一次同步尚未返回期间发起带明确冲突策略的 syncNow
      final secondRun = sync.syncNow(
        conflictResolution: SyncConflictResolution.keepRemote,
      );
      gate.complete();

      expect((await firstRun).kind, SyncOutcomeKind.conflict);
      final resolved = await secondRun;
      expect(resolved.kind, SyncOutcomeKind.pulled);
      expect(store.data.transactions.single.note, '云端最终版');
    });

    test('gzip 压缩快照编码兼容旧版明文 JSON，且推送/拉取闭环可正确还原', () async {
      final base = seedData();
      final richData = base.copyWith(
        transactions: List.generate(
          30,
          (i) => LedgerTransaction(
            id: 'tx-gz-$i',
            type: TxType.expense,
            amount: 1000 + i * 50,
            categoryId: 'c-food',
            accountId: 'a-cash',
            note: '工作餐记录 #$i',
            date: '2026-03-${(i % 28 + 1).toString().padLeft(2, '0')}',
            createdAt: 1000 + i,
            updatedAt: 1000 + i,
          ),
        ),
      );
      final plainJson = jsonEncode(richData.toJson());
      final encoded = encodeSyncPayload(richData);
      expect(encoded.startsWith(syncPayloadGzipPrefix), isTrue);
      expect(encoded.length, lessThan(plainJson.length));

      // 新版压缩格式与旧版明文格式均应正确还原
      final decodedGz = decodeSyncPayload(encoded);
      final decodedPlain = decodeSyncPayload(plainJson);
      expect(decodedGz.transactions, hasLength(30));
      expect(decodedPlain.transactions, hasLength(30));
      expect(decodedGz.transactions.last.note, '工作餐记录 #29');

      // 端到端推送压缩载荷，并由新设备拉取还原
      final server = _FakeTursoServer();
      final adapterA = InMemoryStorageAdapter();
      saveData(adapterA, richData);
      final storeA = AppStore(adapter: adapterA);
      final syncA = TursoSyncService(
        store: storeA,
        adapter: adapterA,
        transport: server,
      );
      addTearDown(() {
        syncA.dispose();
        storeA.dispose();
      });

      await syncA.saveAndVerifyConfig(
        databaseUrl: defaultTursoDatabaseUrl,
        authToken: 'valid-token',
        autoSync: false,
      );
      final pushRes = await syncA.syncNow();
      expect(pushRes.kind, SyncOutcomeKind.pushed);
      expect(server.row?.payloadRaw.startsWith(syncPayloadGzipPrefix), isTrue);

      final adapterB = InMemoryStorageAdapter();
      final storeB = AppStore(adapter: adapterB);
      final syncB = TursoSyncService(
        store: storeB,
        adapter: adapterB,
        transport: server,
      );
      addTearDown(() {
        syncB.dispose();
        storeB.dispose();
      });

      await syncB.saveAndVerifyConfig(
        databaseUrl: defaultTursoDatabaseUrl,
        authToken: 'valid-token',
        autoSync: false,
      );
      final pullRes = await syncB.syncNow();
      expect(pullRes.kind, SyncOutcomeKind.pulled);
      expect(storeB.data.transactions, hasLength(30));

      // 损坏的压缩前缀应被安全拒绝
      server.row = TursoRemoteSnapshot(
        rev: 2,
        updatedAt: 999,
        deviceId: 'bad-dev',
        payloadRaw: '${syncPayloadGzipPrefix}not-valid-base64!!!',
      );
      final corruptRes = await syncB.syncNow();
      expect(corruptRes.kind, SyncOutcomeKind.error);
      expect(storeB.data.transactions, hasLength(30));
    });
  });
}

class _PausedSelectTransport implements TursoHttpTransport {
  _PausedSelectTransport(this.inner, this.gate);

  final TursoHttpTransport inner;
  final Completer<void> gate;
  final Completer<void> enteredSelect = Completer<void>();
  bool pauseNextSelect = false;

  @override
  Future<TursoHttpResponse> postJson({
    required Uri url,
    required Map<String, String> headers,
    required String body,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (pauseNextSelect && body.contains('SELECT rev, updated_at')) {
      pauseNextSelect = false;
      if (!enteredSelect.isCompleted) enteredSelect.complete();
      await gate.future;
    }
    return inner.postJson(
      url: url,
      headers: headers,
      body: body,
      timeout: timeout,
    );
  }
}
