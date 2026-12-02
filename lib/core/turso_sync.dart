import 'dart:async';
import 'dart:convert';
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
      data.debts.isNotEmpty) {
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

/// 对双端并发修改执行确定性合并：按实体 id 合并，流水取 updatedAt 较新者，设置保留本机外观偏好
AppData mergeAppData(AppData local, AppData remote) {
  final txMap = <String, LedgerTransaction>{
    for (final t in remote.transactions) t.id: t,
  };
  for (final t in local.transactions) {
    final other = txMap[t.id];
    if (other == null || t.updatedAt >= other.updatedAt) {
      txMap[t.id] = t;
    }
  }
  final mergedTx = txMap.values.toList()
    ..sort((a, b) {
      final d = b.date.compareTo(a.date);
      return d != 0 ? d : b.createdAt.compareTo(a.createdAt);
    });

  final catMap = <String, LedgerCategory>{
    for (final c in remote.categories) c.id: c,
  };
  for (final c in local.categories) {
    catMap[c.id] = c;
  }

  final accMap = <String, Account>{
    for (final a in remote.accounts) a.id: a,
  };
  for (final a in local.accounts) {
    accMap[a.id] = a;
  }

  final budgetKeyMap = <String, Budget>{
    for (final b in remote.budgets) '${b.month}|${b.categoryId}': b,
  };
  for (final b in local.budgets) {
    budgetKeyMap['${b.month}|${b.categoryId}'] = b;
  }

  final recMap = <String, RecurringRule>{
    for (final r in remote.recurring) r.id: r,
  };
  for (final r in local.recurring) {
    recMap[r.id] = r;
  }

  final dueKeyMap = <String, RecurringDue>{
    for (final d in remote.recurringDues) '${d.ruleId}|${d.date}': d,
  };
  for (final d in local.recurringDues) {
    dueKeyMap['${d.ruleId}|${d.date}'] = d;
  }

  final tplMap = <String, QuickTemplate>{
    for (final t in remote.templates) t.id: t,
  };
  for (final t in local.templates) {
    tplMap[t.id] = t;
  }

  final debtMap = <String, DebtPlan>{
    for (final d in remote.debts) d.accountId: d,
  };
  for (final d in local.debts) {
    debtMap[d.accountId] = d;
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
  }) {
    final running = _inFlight;
    if (running != null) return running;
    final future = _runSync(conflictResolution: conflictResolution).whenComplete(
      () {
        _inFlight = null;
      },
    );
    _inFlight = future;
    return future;
  }

  Future<SyncOutcome> _runSync({
    SyncConflictResolution? conflictResolution,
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
      final client = TursoClient(
        databaseUrl: _config.databaseUrl,
        authToken: _config.authToken,
        transport: _transport,
      );
      await client.ensureSchema();
      var remote = await client.fetchSnapshot();

      // 情况 1：云端尚无数据，首次上传本机快照
      if (remote == null) {
        final pushRev = store.localRevision;
        final now = DateTime.now().millisecondsSinceEpoch;
        final payloadRaw = jsonEncode(store.data.toJson());
        final inserted = await client.insertInitialSnapshot(
          updatedAt: now,
          deviceId: _config.deviceId,
          payloadRaw: payloadRaw,
        );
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
        if (remote == null) {
          throw const TursoException('云端状态读取异常，请稍后重试');
        }
      }

      // 解析远端快照（若远端 JSON 损坏，直接报错阻断，防止破坏本机数据）
      final AppData remoteData;
      try {
        remoteData = normalizeData(jsonDecode(remote.payloadRaw));
      } catch (_) {
        throw const TursoException('云端账本数据格式异常，已保护本地数据不被覆盖');
      }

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
        return await _pushWithCas(client, remote.rev, store.data);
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
          store.applySyncedData(remoteData);
          store.flushSave();
          _seenLocalRevision = store.localRevision;
          final now = DateTime.now().millisecondsSinceEpoch;
          _pendingConflict = null;
          _config = _config.copyWith(
            lastSyncRev: remote.rev,
            lastSyncAt: now,
            dirty: false,
          );
          _status = SyncStatus.synced;
          _persistConfig();
          _notify();
          return const SyncOutcome(
            kind: SyncOutcomeKind.pulled,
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
          store.applySyncedData(remoteData);
          store.flushSave();
          _seenLocalRevision = store.localRevision;
          _pendingConflict = null;
          _config = _config.copyWith(
            lastSyncRev: remote.rev,
            lastSyncAt: DateTime.now().millisecondsSinceEpoch,
            dirty: false,
          );
          _status = SyncStatus.synced;
          _persistConfig();
          _notify();
          return const SyncOutcome(
            kind: SyncOutcomeKind.pulled,
            message: '已使用云端数据覆盖本机',
          );

        case SyncConflictResolution.keepLocal:
          return await _pushWithCas(client, remote.rev, store.data);

        case SyncConflictResolution.smartMerge:
          final mergeStartRev = store.localRevision;
          final merged = mergeAppData(store.data, remoteData);
          final outcome = await _pushWithCas(
            client,
            remote.rev,
            merged,
            successKind: SyncOutcomeKind.merged,
            successMessage: '已智能合并本地与云端数据',
          );
          if (outcome.kind == SyncOutcomeKind.merged) {
            if (store.localRevision == mergeStartRev) {
              store.applySyncedData(merged);
              store.flushSave();
              _seenLocalRevision = store.localRevision;
            } else {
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
      _lastError = e.message;
      _status = SyncStatus.error;
      _notify();
      return SyncOutcome(kind: SyncOutcomeKind.error, message: e.message);
    } on TursoException catch (e) {
      _lastError = e.message;
      _status = SyncStatus.error;
      _notify();
      return SyncOutcome(kind: SyncOutcomeKind.error, message: e.message);
    } catch (_) {
      const msg = '云同步失败，本地数据已安全保留';
      _lastError = msg;
      _status = SyncStatus.error;
      _notify();
      return const SyncOutcome(kind: SyncOutcomeKind.error, message: msg);
    }
  }

  Future<SyncOutcome> _pushWithCas(
    TursoClient client,
    int expectedRemoteRev,
    AppData payloadData, {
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
      payloadRaw: jsonEncode(payloadData.toJson()),
    );
    if (!ok) {
      final latest = await client.fetchSnapshot();
      if (latest != null) {
        final latestData = normalizeData(jsonDecode(latest.payloadRaw));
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
