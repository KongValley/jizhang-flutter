import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';

import 'models.dart';
import 'storage.dart';
import 'store.dart';
import 'turso_client.dart';
import 'turso_env.dart';
import 'utils.dart';

export 'turso_env.dart' show defaultTursoDatabaseUrl;

const String tursoSyncStorageKey = 'jizhang.turso.sync.v1';
const String syncPayloadGzipPrefix = 'gz1:';

/// 把账本快照编码为 `ledger_sync.payload` 存储文本。
/// 当 gzip + base64 体积小于原始 JSON 时写入 `gz1:<base64>`，否则直接写入明文 JSON。
String encodeSyncPayload(AppData data) {
  final jsonStr = jsonEncode(data.toJson());
  final gzBytes = gzip.encode(utf8.encode(jsonStr));
  final encoded = '$syncPayloadGzipPrefix${base64Encode(gzBytes)}';
  return encoded.length < jsonStr.length ? encoded : jsonStr;
}

/// 解码云端 `ledger_sync.payload`，同时兼容 `gz1:` 压缩快照与旧版明文 JSON。
AppData decodeSyncPayload(String payloadRaw) {
  final String jsonStr;
  if (payloadRaw.startsWith(syncPayloadGzipPrefix)) {
    final compressed = base64Decode(
      payloadRaw.substring(syncPayloadGzipPrefix.length),
    );
    jsonStr = utf8.decode(gzip.decode(compressed));
  } else {
    jsonStr = payloadRaw;
  }
  return normalizeData(jsonDecode(jsonStr));
}

enum SyncStatus {
  unconfigured,
  idle,
  syncing,
  synced,
  conflict,
  error,
}

enum SyncConflictResolution {
  smartMerge,
  keepRemote,
  keepLocal,
}

enum SyncOutcomeKind {
  notConfigured,
  corrupted,
  upToDate,
  pushed,
  pulled,
  merged,
  conflict,
  error,
}

class SyncConflictInfo {
  const SyncConflictInfo({
    required this.remoteSnapshot,
    required this.remoteData,
    required this.localTxCount,
    required this.remoteTxCount,
  });

  final TursoRemoteSnapshot remoteSnapshot;
  final AppData remoteData;
  final int localTxCount;
  final int remoteTxCount;
}

class SyncOutcome {
  const SyncOutcome({
    required this.kind,
    required this.message,
    this.conflict,
  });

  final SyncOutcomeKind kind;
  final String message;
  final SyncConflictInfo? conflict;
}

class TursoSyncConfig {
  const TursoSyncConfig({
    required this.databaseUrl,
    required this.authToken,
    required this.autoSync,
    required this.deviceId,
    required this.lastSyncRev,
    required this.lastSyncAt,
    required this.dirty,
    this.tokenSource = '',
    this.manuallyCleared = false,
  });

  factory TursoSyncConfig.initial() {
    return TursoSyncConfig(
      databaseUrl: defaultTursoDatabaseUrl,
      authToken: '',
      autoSync: true,
      deviceId: _generateDeviceId(),
      lastSyncRev: 0,
      lastSyncAt: 0,
      dirty: false,
      tokenSource: '',
      manuallyCleared: false,
    );
  }

  final String databaseUrl;
  final String authToken;
  final bool autoSync;
  final String deviceId;
  final int lastSyncRev;
  final int lastSyncAt;
  final bool dirty;
  final String tokenSource;
  final bool manuallyCleared;

  bool get isConfigured =>
      databaseUrl.trim().isNotEmpty && authToken.trim().isNotEmpty;

  TursoSyncConfig copyWith({
    String? databaseUrl,
    String? authToken,
    bool? autoSync,
    String? deviceId,
    int? lastSyncRev,
    int? lastSyncAt,
    bool? dirty,
    String? tokenSource,
    bool? manuallyCleared,
  }) {
    return TursoSyncConfig(
      databaseUrl: databaseUrl ?? this.databaseUrl,
      authToken: authToken ?? this.authToken,
      autoSync: autoSync ?? this.autoSync,
      deviceId: deviceId ?? this.deviceId,
      lastSyncRev: lastSyncRev ?? this.lastSyncRev,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      dirty: dirty ?? this.dirty,
      tokenSource: tokenSource ?? this.tokenSource,
      manuallyCleared: manuallyCleared ?? this.manuallyCleared,
    );
  }

  Map<String, dynamic> toJson() => {
    'databaseUrl': databaseUrl,
    'authToken': authToken,
    'autoSync': autoSync,
    'deviceId': deviceId,
    'lastSyncRev': lastSyncRev,
    'lastSyncAt': lastSyncAt,
    'dirty': dirty,
    if (tokenSource.isNotEmpty) 'tokenSource': tokenSource,
    if (manuallyCleared) 'manuallyCleared': true,
  };

  static TursoSyncConfig fromJson(Object? raw) {
    if (raw is! Map) return TursoSyncConfig.initial();
    final url = raw['databaseUrl'];
    final token = raw['authToken'];
    final deviceId = raw['deviceId'];
    final rev = raw['lastSyncRev'];
    final at = raw['lastSyncAt'];
    final source = raw['tokenSource'];
    return TursoSyncConfig(
      databaseUrl: url is String && url.trim().isNotEmpty
          ? url
          : defaultTursoDatabaseUrl,
      authToken: token is String ? token : '',
      autoSync: raw['autoSync'] != false,
      deviceId: deviceId is String && deviceId.trim().isNotEmpty
          ? deviceId
          : _generateDeviceId(),
      lastSyncRev: rev is num ? max(0, rev.toInt()) : 0,
      lastSyncAt: at is num ? max(0, at.toInt()) : 0,
      dirty: raw['dirty'] == true,
      tokenSource: source is String ? source : '',
      manuallyCleared: raw['manuallyCleared'] == true,
    );
  }

  static String _generateDeviceId() => uid('dev-');
}

/// 判断本地账本是否仍处于首次安装空态（无任何流水、预算、周期规则、模板、还款计划且保留默认分类账户）
bool isInitialEmptyLedger(AppData data) {
  if (data.transactions.isNotEmpty ||
      data.budgets.isNotEmpty ||
      data.recurring.isNotEmpty ||
      data.recurringDues.isNotEmpty ||
      data.templates.isNotEmpty ||
      data.debts.isNotEmpty ||
      data.tombstones.isNotEmpty) {
    return false;
  }
  final seed = seedData();
  final seedCatIds = seed.categories.map((c) => c.id).toSet();
  final seedAccIds = seed.accounts.map((a) => a.id).toSet();
  final sameCats =
      data.categories.length == seed.categories.length &&
      data.categories.every((c) => seedCatIds.contains(c.id));
  final sameAccs =
      data.accounts.length == seed.accounts.length &&
      data.accounts.every(
        (a) => seedAccIds.contains(a.id) && a.initialBalance == 0 && !a.archived,
      );
  return sameCats && sameAccs;
}

/// 对双端并发修改执行确定性合并：尊重墓碑软删除、按 updatedAt 保留较新实体，外观保留本机偏好
AppData mergeAppData(AppData local, AppData remote) {
  final tombstones = <String, int>{...remote.tombstones};
  for (final e in local.tombstones.entries) {
    final prev = tombstones[e.key] ?? 0;
    if (e.value > prev) {
      tombstones[e.key] = e.value;
    }
  }

  T pickNewer<T>(
    T? existing,
    int existingUpdatedAt,
    T candidate,
    int candidateUpdatedAt,
  ) {
    if (existing == null) return candidate;
    if (candidateUpdatedAt > existingUpdatedAt) return candidate;
    if (candidateUpdatedAt < existingUpdatedAt) return existing;
    return local.updatedAt >= remote.updatedAt ? candidate : existing;
  }

  // 交易流水：按 id 合并并同时对同 sourceRuleId|date 去重，阻止被删除记录复活
  final txMap = <String, LedgerTransaction>{};
  void insertTx(LedgerTransaction t, {required bool isLocal}) {
    final deletedAt = tombstones['tx:${t.id}'] ?? 0;
    if (deletedAt >= t.updatedAt) return;
    if (deletedAt > 0 && t.updatedAt > deletedAt) {
      tombstones.remove('tx:${t.id}');
    }
    final prev = txMap[t.id];
    if (prev == null) {
      txMap[t.id] = t;
    } else if (t.updatedAt > prev.updatedAt ||
        (t.updatedAt == prev.updatedAt && isLocal)) {
      txMap[t.id] = t;
    }
  }

  for (final t in remote.transactions) {
    insertTx(t, isLocal: false);
  }
  for (final t in local.transactions) {
    insertTx(t, isLocal: true);
  }

  // 对来自同一自动周期规则的同日流水再去重一次，避免离线双端重复生成不同 id
  final ruleDaySeen = <String, LedgerTransaction>{};
  for (final t in txMap.values) {
    final ruleId = t.sourceRuleId;
    if (ruleId == null || ruleId.isEmpty) continue;
    final key = '$ruleId|${t.date}';
    final prev = ruleDaySeen[key];
    if (prev == null || t.updatedAt > prev.updatedAt) {
      ruleDaySeen[key] = t;
    }
  }
  final mergedTx = txMap.values
      .where((t) {
        final ruleId = t.sourceRuleId;
        if (ruleId == null || ruleId.isEmpty) return true;
        return identical(ruleDaySeen['$ruleId|${t.date}'], t);
      })
      .toList()
    ..sort((a, b) {
      final d = b.date.compareTo(a.date);
      return d != 0 ? d : b.createdAt.compareTo(a.createdAt);
    });

  bool aliveByTombstone(String key, int entityUpdatedAt) {
    final deletedAt = tombstones[key] ?? 0;
    if (deletedAt == 0) return true;
    if (entityUpdatedAt > deletedAt) {
      tombstones.remove(key);
      return true;
    }
    return false;
  }

  final catMap = <String, LedgerCategory>{};
  for (final c in remote.categories) {
    if (aliveByTombstone('cat:${c.id}', c.updatedAt)) catMap[c.id] = c;
  }
  for (final c in local.categories) {
    if (!aliveByTombstone('cat:${c.id}', c.updatedAt)) continue;
    final prev = catMap[c.id];
    catMap[c.id] = pickNewer(prev, prev?.updatedAt ?? -1, c, c.updatedAt);
  }

  final accMap = <String, Account>{};
  for (final a in remote.accounts) {
    if (aliveByTombstone('acc:${a.id}', a.updatedAt)) accMap[a.id] = a;
  }
  for (final a in local.accounts) {
    if (!aliveByTombstone('acc:${a.id}', a.updatedAt)) continue;
    final prev = accMap[a.id];
    accMap[a.id] = pickNewer(prev, prev?.updatedAt ?? -1, a, a.updatedAt);
  }

  final budgetKeyMap = <String, Budget>{};
  for (final b in remote.budgets) {
    final key = '${b.month}|${b.categoryId}';
    if (aliveByTombstone('bud:$key', b.updatedAt)) budgetKeyMap[key] = b;
  }
  for (final b in local.budgets) {
    final key = '${b.month}|${b.categoryId}';
    if (!aliveByTombstone('bud:$key', b.updatedAt)) continue;
    final prev = budgetKeyMap[key];
    budgetKeyMap[key] = pickNewer(prev, prev?.updatedAt ?? -1, b, b.updatedAt);
  }

  final recMap = <String, RecurringRule>{};
  for (final r in remote.recurring) {
    if (aliveByTombstone('rec:${r.id}', r.updatedAt)) recMap[r.id] = r;
  }
  for (final r in local.recurring) {
    if (!aliveByTombstone('rec:${r.id}', r.updatedAt)) continue;
    final prev = recMap[r.id];
    recMap[r.id] = pickNewer(prev, prev?.updatedAt ?? -1, r, r.updatedAt);
  }

  final dueKeyMap = <String, RecurringDue>{};
  for (final d in remote.recurringDues) {
    final key = '${d.ruleId}|${d.date}';
    final deletedAt = tombstones['due:$key'] ?? 0;
    if (deletedAt >= d.createdAt) continue;
    dueKeyMap[key] = d;
  }
  for (final d in local.recurringDues) {
    final key = '${d.ruleId}|${d.date}';
    final deletedAt = tombstones['due:$key'] ?? 0;
    if (deletedAt >= d.createdAt) continue;
    final prev = dueKeyMap[key];
    dueKeyMap[key] = prev == null
        ? d
        : (d.createdAt >= prev.createdAt ? d : prev);
  }

  final tplMap = <String, QuickTemplate>{};
  for (final t in remote.templates) {
    if (aliveByTombstone('tpl:${t.id}', t.updatedAt)) tplMap[t.id] = t;
  }
  for (final t in local.templates) {
    if (!aliveByTombstone('tpl:${t.id}', t.updatedAt)) continue;
    final prev = tplMap[t.id];
    tplMap[t.id] = pickNewer(prev, prev?.updatedAt ?? -1, t, t.updatedAt);
  }

  final debtMap = <String, DebtPlan>{};
  for (final d in remote.debts) {
    if (aliveByTombstone('debt:${d.accountId}', d.updatedAt)) {
      debtMap[d.accountId] = d;
    }
  }
  for (final d in local.debts) {
    if (!aliveByTombstone('debt:${d.accountId}', d.updatedAt)) continue;
    final prev = debtMap[d.accountId];
    debtMap[d.accountId] =
        pickNewer(prev, prev?.updatedAt ?? -1, d, d.updatedAt);
  }

  final mergedBadges = <String>{
    ...remote.settings.seenBadges,
    ...local.settings.seenBadges,
  }.toList();

  final candidate = AppData(
    version: dataVersion,
    transactions: mergedTx,
    categories: catMap.values.toList(),
    accounts: accMap.values.toList(),
    budgets: budgetKeyMap.values.toList(),
    recurring: recMap.values.toList(),
    recurringDues: dueKeyMap.values.toList(),
    templates: tplMap.values.toList(),
    debts: debtMap.values.toList(),
    settings: local.settings.copyWith(seenBadges: mergedBadges),
    updatedAt: max(
      DateTime.now().millisecondsSinceEpoch,
      max(local.updatedAt, remote.updatedAt),
    ),
    tombstones: tombstones,
  );
  return normalizeData(candidate.toJson());
}

/// Turso 云同步协调器：本地优先持久化，基于 CAS 版本号防静默覆盖，并支持离线排队与冲突处理
class TursoSyncService extends ChangeNotifier {
  TursoSyncService({
    required this.store,
    required this.adapter,
    TursoHttpTransport? transport,
    this.envConfig = const TursoEnvConfig.empty(),
    this.autoSyncDelay = const Duration(seconds: 2),
  }) : _transport = transport ?? const DartHttpTursoTransport() {
    _config = _loadConfig();
    _seenLocalRevision = store.localRevision;
    // 若启动时周期账单自动生成了待入账流水，则标记本机存在未同步改动
    if (store.localRevision > 0 && !_config.dirty) {
      _config = _config.copyWith(dirty: true);
      _persistConfig();
    }
    _status = _config.isConfigured ? SyncStatus.idle : SyncStatus.unconfigured;
    store.addListener(_onStoreChanged);
  }

  final AppStore store;
  final StorageAdapter adapter;
  final TursoHttpTransport _transport;
  final TursoEnvConfig envConfig;
  final Duration autoSyncDelay;

  late TursoSyncConfig _config;
  late SyncStatus _status;
  int _seenLocalRevision = 0;
  int _syncEpoch = 0;
  String? _lastError;
  SyncConflictInfo? _pendingConflict;
  Future<SyncOutcome>? _inFlight;
  Timer? _debounceTimer;
  bool _disposed = false;

  TursoSyncConfig get config => _config;
  SyncStatus get status => _status;
  String? get lastError => _lastError;
  SyncConflictInfo? get pendingConflict => _pendingConflict;
  bool get isConfigured => _config.isConfigured;
  bool get isSyncing => _status == SyncStatus.syncing;

  TursoSyncConfig _loadConfig() {
    late TursoSyncConfig loaded;
    var needsPersist = false;
    try {
      final raw = adapter.readRaw(tursoSyncStorageKey);
      if (raw == null || raw.isEmpty) {
        loaded = TursoSyncConfig.initial();
        needsPersist = true;
      } else {
        loaded = TursoSyncConfig.fromJson(jsonDecode(raw));
      }
    } catch (_) {
      loaded = TursoSyncConfig.initial();
      needsPersist = true;
    }

    final merged = _applyEnvToConfig(loaded, envConfig);
    loaded = merged.config;
    if (needsPersist || merged.changed) {
      try {
        adapter.writeRaw(tursoSyncStorageKey, jsonEncode(loaded.toJson()));
      } catch (_) {}
    }
    return loaded;
  }

  ({TursoSyncConfig config, bool changed}) _applyEnvToConfig(
    TursoSyncConfig current,
    TursoEnvConfig env,
  ) {
    if (current.manuallyCleared || !env.hasToken) {
      return (config: current, changed: false);
    }
    final nextToken = env.authToken.trim();
    final nextUrl = env.hasDatabaseUrl
        ? env.databaseUrl.trim()
        : current.databaseUrl;

    if (current.authToken.trim().isEmpty) {
      return (
        config: current.copyWith(
          databaseUrl: nextUrl,
          authToken: nextToken,
          autoSync: env.autoSync ?? current.autoSync,
          tokenSource: 'env',
          manuallyCleared: false,
        ),
        changed: true,
      );
    }

    if (current.tokenSource == 'env') {
      final sameEndpoint = _sameTursoEndpoint(current.databaseUrl, nextUrl);
      final sameToken = current.authToken.trim() == nextToken;
      if (sameEndpoint && sameToken) {
        return (config: current, changed: false);
      }
      return (
        config: current.copyWith(
          databaseUrl: nextUrl,
          authToken: nextToken,
          lastSyncRev: sameEndpoint ? current.lastSyncRev : 0,
          lastSyncAt: sameEndpoint ? current.lastSyncAt : 0,
          dirty: sameEndpoint
              ? current.dirty
              : !isInitialEmptyLedger(store.data),
          tokenSource: 'env',
          manuallyCleared: false,
        ),
        changed: true,
      );
    }

    return (config: current, changed: false);
  }

  static bool _sameTursoEndpoint(String a, String b) {
    try {
      return normalizeTursoBaseUrl(a) == normalizeTursoBaseUrl(b);
    } catch (_) {
      return a.trim() == b.trim();
    }
  }

  void _persistConfig() {
    try {
      adapter.writeRaw(tursoSyncStorageKey, jsonEncode(_config.toJson()));
    } catch (_) {}
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _onStoreChanged() {
    if (_disposed) return;
    if (store.localRevision == _seenLocalRevision) return;
    _seenLocalRevision = store.localRevision;
    if (store.corrupted) return;

    if (!_config.dirty) {
      _config = _config.copyWith(dirty: true);
      _persistConfig();
    }
    if (_status == SyncStatus.synced || _status == SyncStatus.error) {
      _status = SyncStatus.idle;
    }
    _notify();

    if (_config.isConfigured && _config.autoSync) {
      scheduleAutoSync();
    }
  }

  void scheduleAutoSync() {
    _debounceTimer?.cancel();
    if (_disposed || !_config.isConfigured || !_config.autoSync) return;
    _debounceTimer = Timer(autoSyncDelay, () {
      if (_disposed) return;
      unawaited(syncNow());
    });
  }

  Future<void> syncIfAuto() async {
    if (_disposed || !_config.isConfigured || !_config.autoSync) return;
    await syncNow();
  }

  /// 验证 URL 与 Token 连通性、初始化远端表并保存配置（不破坏已有 lastSyncRev，除非换库）
  Future<void> saveAndVerifyConfig({
    required String databaseUrl,
    required String authToken,
    required bool autoSync,
    String tokenSource = 'manual',
  }) async {
    final normalizedUrl = normalizeTursoBaseUrl(databaseUrl);
    final trimmedToken = authToken.trim();
    if (trimmedToken.isEmpty) {
      throw const TursoException('请输入 Turso Auth Token');
    }

    final client = TursoClient(
      databaseUrl: normalizedUrl,
      authToken: trimmedToken,
      transport: _transport,
    );
    await client.ensureSchema();

    final changedEndpoint = !_sameTursoEndpoint(
      _config.databaseUrl,
      normalizedUrl,
    );

    _syncEpoch += 1;
    _inFlight = null;
    _debounceTimer?.cancel();
    _pendingConflict = null;
    _lastError = null;
    _config = _config.copyWith(
      databaseUrl: normalizedUrl,
      authToken: trimmedToken,
      autoSync: autoSync,
      lastSyncRev: changedEndpoint ? 0 : _config.lastSyncRev,
      lastSyncAt: changedEndpoint ? 0 : _config.lastSyncAt,
      dirty: changedEndpoint ? !isInitialEmptyLedger(store.data) : _config.dirty,
      tokenSource: tokenSource,
      manuallyCleared: false,
    );
    _status = SyncStatus.idle;
    _persistConfig();
    _notify();
  }

  void setAutoSync(bool enabled) {
    if (_config.autoSync == enabled) return;
    _config = _config.copyWith(autoSync: enabled);
    _persistConfig();
    _notify();
    if (enabled && _config.isConfigured) {
      scheduleAutoSync();
    } else if (!enabled) {
      _debounceTimer?.cancel();
    }
  }

  void clearConfig() {
    _syncEpoch += 1;
    _inFlight = null;
    _debounceTimer?.cancel();
    _pendingConflict = null;
    _lastError = null;
    _config = TursoSyncConfig.initial().copyWith(
      tokenSource: '',
      manuallyCleared: true,
    );
    _status = SyncStatus.unconfigured;
    _persistConfig();
    _notify();
  }

  /// 触发一次同步；若存在双端冲突且未传入 [conflictResolution]，返回 [SyncOutcomeKind.conflict]
  Future<SyncOutcome> syncNow({
    SyncConflictResolution? conflictResolution,
  }) async {
    while (_inFlight != null) {
      final running = _inFlight!;
      if (conflictResolution == null) return running;
      try {
        await running;
      } catch (_) {}
      if (_disposed) {
        return const SyncOutcome(
          kind: SyncOutcomeKind.notConfigured,
          message: '同步服务已关闭',
        );
      }
    }
    late final Future<SyncOutcome> future;
    future = _runSync(
      conflictResolution: conflictResolution,
      epoch: _syncEpoch,
    ).whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
    _inFlight = future;
    return future;
  }

  bool _isStale(int epoch) => _disposed || epoch != _syncEpoch;

  static const SyncOutcome _cancelledOutcome = SyncOutcome(
    kind: SyncOutcomeKind.notConfigured,
    message: '同步配置已更新，已取消过期请求',
  );

  Future<SyncOutcome> _runSync({
    SyncConflictResolution? conflictResolution,
    required int epoch,
  }) async {
    _debounceTimer?.cancel();
    if (store.corrupted) {
      return const SyncOutcome(
        kind: SyncOutcomeKind.corrupted,
        message: '当前处于本地数据只读保护模式，已暂停云同步',
      );
    }
    if (!_config.isConfigured) {
      _status = SyncStatus.unconfigured;
      _notify();
      return const SyncOutcome(
        kind: SyncOutcomeKind.notConfigured,
        message: '尚未配置 Turso 云同步',
      );
    }

    _status = SyncStatus.syncing;
    _lastError = null;
    _notify();

    try {
      final cfg = _config;
      final client = TursoClient(
        databaseUrl: cfg.databaseUrl,
        authToken: cfg.authToken,
        transport: _transport,
      );
      await client.ensureSchema();
      if (_isStale(epoch)) return _cancelledOutcome;
      var remote = await client.fetchSnapshot();
      if (_isStale(epoch)) return _cancelledOutcome;

      // 情况 1：云端尚无数据，首次上传本机快照
      if (remote == null) {
        final pushRev = store.localRevision;
        final now = DateTime.now().millisecondsSinceEpoch;
        final payloadRaw = encodeSyncPayload(store.data);
        final inserted = await client.insertInitialSnapshot(
          updatedAt: now,
          deviceId: cfg.deviceId,
          payloadRaw: payloadRaw,
        );
        if (_isStale(epoch)) return _cancelledOutcome;
        if (inserted) {
          final stillClean = store.localRevision == pushRev;
          _pendingConflict = null;
          _config = _config.copyWith(
            lastSyncRev: 1,
            lastSyncAt: now,
            dirty: !stillClean,
          );
          _status = stillClean ? SyncStatus.synced : SyncStatus.idle;
          _persistConfig();
          _notify();
          if (!stillClean && _config.autoSync) scheduleAutoSync();
          return const SyncOutcome(
            kind: SyncOutcomeKind.pushed,
            message: '已初始化云端账本并上传本地数据',
          );
        }
        // 极端并发：恰有另一台设备刚刚初始化了云端，重新读取走后续分支
        remote = await client.fetchSnapshot();
        if (_isStale(epoch)) return _cancelledOutcome;
        if (remote == null) {
          throw const TursoException('云端状态读取异常，请稍后重试');
        }
      }

      // 解析远端快照（若远端 JSON 损坏，直接报错阻断，防止破坏本机数据）
      final AppData remoteData = _decodeRemoteData(remote.payloadRaw);

      // 情况 2：云端版本未变（remote.rev == lastSyncRev）
      if (_config.lastSyncRev > 0 && remote.rev == _config.lastSyncRev) {
        if (!_config.dirty) {
          _pendingConflict = null;
          _config = _config.copyWith(
            lastSyncAt: DateTime.now().millisecondsSinceEpoch,
          );
          _status = SyncStatus.synced;
          _persistConfig();
          _notify();
          return const SyncOutcome(
            kind: SyncOutcomeKind.upToDate,
            message: '本地与云端已是最新',
          );
        }

        // 本机有改动，用 CAS 推送到云端
        return await _pushWithCas(client, remote.rev, store.data, epoch: epoch);
      }

      // 情况 3：本机尚未关联过远端但本机处于空态（新设备首装）→ 自动拉取云端
      final localIsFreshEmpty =
          _config.lastSyncRev == 0 &&
          !_config.dirty &&
          isInitialEmptyLedger(store.data);

      // 情况 4：云端有更新且本机干净（或新设备空态）→ 安全拉取云端替换本机
      if (localIsFreshEmpty || (_config.lastSyncRev > 0 && !_config.dirty)) {
        final applyRev = store.localRevision;
        // 仅在本机无并发新编辑时应用远端数据
        if (applyRev == _seenLocalRevision) {
          return _applyRemoteSnapshot(
            remoteData,
            remote.rev,
            message: '已从云端同步最新账本',
          );
        }
      }

      // 情况 5：双端均有改动或两台均有旧数据的设备首次绑定 → 冲突分支
      final conflict = SyncConflictInfo(
        remoteSnapshot: remote,
        remoteData: remoteData,
        localTxCount: store.data.transactions.length,
        remoteTxCount: remoteData.transactions.length,
      );

      if (conflictResolution == null) {
        _pendingConflict = conflict;
        _status = SyncStatus.conflict;
        _notify();
        return SyncOutcome(
          kind: SyncOutcomeKind.conflict,
          message: '检测到本地与云端均有修改，请选择同步方式',
          conflict: conflict,
        );
      }

      switch (conflictResolution) {
        case SyncConflictResolution.keepRemote:
          return _applyRemoteSnapshot(
            remoteData,
            remote.rev,
            message: '已使用云端数据覆盖本机',
          );

        case SyncConflictResolution.keepLocal:
          return await _pushWithCas(client, remote.rev, store.data, epoch: epoch);

        case SyncConflictResolution.smartMerge:
          final mergeStartRev = store.localRevision;
          final merged = mergeAppData(store.data, remoteData);
          final outcome = await _pushWithCas(
            client,
            remote.rev,
            merged,
            epoch: epoch,
            successKind: SyncOutcomeKind.merged,
            successMessage: '已智能合并本地与云端数据',
          );
          if (_isStale(epoch)) return _cancelledOutcome;
          if (outcome.kind == SyncOutcomeKind.merged) {
            if (store.localRevision == mergeStartRev) {
              store.applySyncedData(merged);
              store.flushSave();
              _seenLocalRevision = store.localRevision;
            } else {
              // 推送合并快照期间本机又有新编辑：立刻二次合并远端与当前最新本地数据后再排期上传，防止丢弃远端变更
              final nextMerged = mergeAppData(store.data, remoteData);
              store.applySyncedData(nextMerged);
              store.flushSave();
              _seenLocalRevision = store.localRevision;
              _config = _config.copyWith(dirty: true);
              _status = SyncStatus.idle;
              _persistConfig();
              _notify();
              if (_config.autoSync) scheduleAutoSync();
            }
          }
          return outcome;
      }
    } on FormatException catch (e) {
      if (_isStale(epoch)) return _cancelledOutcome;
      _lastError = e.message;
      _status = SyncStatus.error;
      _notify();
      return SyncOutcome(kind: SyncOutcomeKind.error, message: e.message);
    } on TursoException catch (e) {
      if (_isStale(epoch)) return _cancelledOutcome;
      _lastError = e.message;
      _status = SyncStatus.error;
      _notify();
      return SyncOutcome(kind: SyncOutcomeKind.error, message: e.message);
    } catch (_) {
      if (_isStale(epoch)) return _cancelledOutcome;
      const msg = '云同步失败，本地数据已安全保留';
      _lastError = msg;
      _status = SyncStatus.error;
      _notify();
      return const SyncOutcome(kind: SyncOutcomeKind.error, message: msg);
    }
  }

  AppData _decodeRemoteData(String payloadRaw) {
    try {
      return decodeSyncPayload(payloadRaw);
    } catch (_) {
      throw const TursoException('云端账本数据格式异常，已保护本地数据不被覆盖');
    }
  }

  SyncOutcome _applyRemoteSnapshot(
    AppData remoteData,
    int remoteRev, {
    required String message,
  }) {
    store.applySyncedData(remoteData);
    store.flushSave();
    _seenLocalRevision = store.localRevision;
    _pendingConflict = null;
    _config = _config.copyWith(
      lastSyncRev: remoteRev,
      lastSyncAt: DateTime.now().millisecondsSinceEpoch,
      dirty: false,
    );
    _status = SyncStatus.synced;
    _persistConfig();
    _notify();
    return SyncOutcome(kind: SyncOutcomeKind.pulled, message: message);
  }

  Future<SyncOutcome> _pushWithCas(
    TursoClient client,
    int expectedRemoteRev,
    AppData payloadData, {
    required int epoch,
    SyncOutcomeKind successKind = SyncOutcomeKind.pushed,
    String successMessage = '已同步到云端',
  }) async {
    final pushRev = store.localRevision;
    final nextRev = expectedRemoteRev + 1;
    final now = DateTime.now().millisecondsSinceEpoch;
    final ok = await client.compareAndSwapSnapshot(
      expectedRev: expectedRemoteRev,
      nextRev: nextRev,
      updatedAt: now,
      deviceId: _config.deviceId,
      payloadRaw: encodeSyncPayload(payloadData),
    );
    if (_isStale(epoch)) return _cancelledOutcome;
    if (!ok) {
      final latest = await client.fetchSnapshot();
      if (_isStale(epoch)) return _cancelledOutcome;
      if (latest != null) {
        final latestData = _decodeRemoteData(latest.payloadRaw);
        final conflict = SyncConflictInfo(
          remoteSnapshot: latest,
          remoteData: latestData,
          localTxCount: store.data.transactions.length,
          remoteTxCount: latestData.transactions.length,
        );
        _pendingConflict = conflict;
        _status = SyncStatus.conflict;
        _notify();
        return SyncOutcome(
          kind: SyncOutcomeKind.conflict,
          message: '云端刚刚有其他设备更新，请确认同步方式',
          conflict: conflict,
        );
      }
      throw const TursoException('云端版本发生变化，请重试同步');
    }

    final stillClean = store.localRevision == pushRev;
    _pendingConflict = null;
    _config = _config.copyWith(
      lastSyncRev: nextRev,
      lastSyncAt: now,
      dirty: !stillClean,
    );
    _status = stillClean ? SyncStatus.synced : SyncStatus.idle;
    _persistConfig();
    _notify();
    if (!stillClean && _config.autoSync) scheduleAutoSync();
    return SyncOutcome(kind: successKind, message: successMessage);
  }

  @override
  void dispose() {
    _disposed = true;
    _syncEpoch += 1;
    _inFlight = null;
    _debounceTimer?.cancel();
    store.removeListener(_onStoreChanged);
    super.dispose();
  }
}

class SyncScope extends InheritedNotifier<TursoSyncService> {
  const SyncScope({
    super.key,
    required TursoSyncService syncService,
    required super.child,
  }) : super(notifier: syncService);

  static TursoSyncService? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<SyncScope>()?.notifier;
  }

  static TursoSyncService of(BuildContext context) {
    final sync = maybeOf(context);
    assert(sync != null, 'SyncScope.of() 必须在 SyncScope 内使用');
    return sync!;
  }
}
