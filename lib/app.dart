import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/file_io.dart';
import 'core/insights.dart';
import 'core/models.dart';
import 'core/storage.dart';
import 'core/store.dart';
import 'core/turso_sync.dart';
import 'core/utils.dart';
import 'pages/achievements_sheets.dart';
import 'pages/budget_page.dart';
import 'pages/home_page.dart';
import 'pages/quick_add_sheet.dart';
import 'pages/settings_page.dart';
import 'pages/stats_page.dart';
import 'pages/sync_sheet.dart';
import 'pages/templates_sheets.dart';
import 'theme/app_theme.dart';
import 'widgets/common_ui.dart';
import 'widgets/tab_bar.dart';

class JizhangApp extends StatefulWidget {
  const JizhangApp({
    super.key,
    required this.store,
    this.syncService,
    this.fileIo = const NativeFileIo(),
  });

  final AppStore store;
  final TursoSyncService? syncService;
  final FileIo fileIo;

  @override
  State<JizhangApp> createState() => _JizhangAppState();
}

class _JizhangAppState extends State<JizhangApp> with WidgetsBindingObserver {
  static final ThemeData _lightTheme = AppTheme.light();
  static final ThemeData _darkTheme = AppTheme.dark();

  late ThemeModeSetting _themeSetting;
  TursoSyncService? _ownedSync;

  TursoSyncService get _syncService =>
      widget.syncService ??
      (_ownedSync ??= TursoSyncService(
        store: widget.store,
        adapter: InMemoryStorageAdapter(),
      ));

  @override
  void initState() {
    super.initState();
    _themeSetting = widget.store.data.settings.theme;
    widget.store.addListener(_onStoreChanged);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_syncService.syncIfAuto());
      }
    });
  }

  @override
  void didUpdateWidget(covariant JizhangApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.syncService != widget.syncService) {
      oldWidget.store.removeListener(_onStoreChanged);
      _ownedSync?.dispose();
      _ownedSync = null;
      _themeSetting = widget.store.data.settings.theme;
      widget.store.addListener(_onStoreChanged);
    }
  }

  void _onStoreChanged() {
    final next = widget.store.data.settings.theme;
    if (next != _themeSetting && mounted) {
      setState(() => _themeSetting = next);
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreChanged);
    _ownedSync?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.store.processDueRecurringIfNeeded();
      unawaited(_syncService.syncIfAuto());
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      widget.store.flushSave();
      if (_syncService.isConfigured &&
          _syncService.config.autoSync &&
          _syncService.config.dirty) {
        unawaited(_syncService.syncNow());
      }
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    // Windows/桌面端点击关闭按钮时同步刷出 400ms 防抖内的未落盘数据
    widget.store.flushSave();
    return AppExitResponse.exit;
  }

  ThemeMode _toThemeMode(ThemeModeSetting setting) {
    return switch (setting) {
      ThemeModeSetting.light => ThemeMode.light,
      ThemeModeSetting.dark => ThemeMode.dark,
      ThemeModeSetting.auto => ThemeMode.system,
    };
  }

  @override
  Widget build(BuildContext context) {
    return StoreScope(
      store: widget.store,
      child: SyncScope(
        syncService: _syncService,
        child: MaterialApp(
        title: '记账本',
        debugShowCheckedModeBanner: false,
        theme: _lightTheme,
        darkTheme: _darkTheme,
        themeMode: _toThemeMode(_themeSetting),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final overlay = SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: isDark
                ? Brightness.light
                : Brightness.dark,
            statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarDividerColor: Colors.transparent,
            systemNavigationBarIconBrightness: isDark
                ? Brightness.light
                : Brightness.dark,
            systemNavigationBarContrastEnforced: false,
          );
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlay,
            child: child ?? const SizedBox.shrink(),
          );
        },
        home: _AppShell(fileIo: widget.fileIo),
        ),
      ),
    );
  }
}

class _AppShell extends StatefulWidget {
  const _AppShell({required this.fileIo});

  final FileIo fileIo;

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> {
  TabKey _tab = TabKey.home;
  StatsView _statsView = StatsView.flow;
  String _month = currentMonth();
  String _lastCelebratedKey = '';
  bool _celebrationShowing = false;
  AppData? _lastCheckedData;

  void _checkUnseenBadges(AppStore store) {
    if (_celebrationShowing || store.corrupted) return;
    if (identical(_lastCheckedData, store.data)) return;
    _lastCheckedData = store.data;

    final badges = buildBadges(store.data);
    final seen = store.data.settings.seenBadges.toSet();
    final unseen = badges
        .where((b) => b.unlocked && !seen.contains(b.id))
        .toList();
    if (unseen.isEmpty) {
      _lastCelebratedKey = '';
      return;
    }
    final key = unseen.map((b) => b.id).join(',');
    if (key == _lastCelebratedKey) return;
    _lastCelebratedKey = key;
    _celebrationShowing = true;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _celebrationShowing = false;
        return;
      }
      HapticFeedback.mediumImpact();
      await showBadgeCelebrationDialog(context, unseen);
      if (mounted) {
        store.markBadgesSeen(unseen.map((b) => b.id).toList());
      }
      _celebrationShowing = false;
    });
  }

  void _openAdd([QuickMode mode = QuickMode.expense]) {
    showQuickAddSheet(context, mode: mode);
  }

  void _openEdit(LedgerTransaction tx) {
    showQuickAddSheet(context, draft: tx);
  }

  void _openTemplates() {
    setState(() => _tab = TabKey.settings);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showTemplatesSheet(context);
    });
  }

  void _handleQuickAdd(QuickAddInput input) {
    final store = StoreScope.of(context);
    if (store.corrupted) {
      showAppToast(
        context,
        '当前处于只读保护模式，请先恢复备份或重置数据',
        tone: ToastTone.warn,
      );
      return;
    }
    store.addTransaction(
      type: input.type.toTxType,
      amount: input.amount,
      categoryId: input.categoryId,
      accountId: input.accountId,
      note: input.note,
      date: todayKey(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final syncService = SyncScope.maybeOf(context);
    final colors = context.colors;
    final isWide = MediaQuery.sizeOf(context).width >= 640;
    final dueCount = store.dueCount();

    _checkUnseenBadges(store);

    final Widget page = switch (_tab) {
      TabKey.home => HomePage(
        key: const ValueKey('tab-home'),
        month: _month,
        onMonthChange: (m) => setState(() => _month = m),
        onEdit: _openEdit,
        onAdd: _openAdd,
        onQuickAdd: _handleQuickAdd,
        onManageTemplates: _openTemplates,
        onOpenAchievements: () => showAchievementsSheet(context),
        onOpenRepaymentCalendar: () => setState(() {
          _statsView = StatsView.debt;
          _tab = TabKey.stats;
        }),
      ),
      TabKey.stats => StatsPage(
        key: const ValueKey('tab-stats'),
        month: _month,
        onMonthChange: (m) => setState(() => _month = m),
        onOpenSettings: () => setState(() => _tab = TabKey.settings),
        view: _statsView,
        onViewChange: (v) => setState(() => _statsView = v),
      ),
      TabKey.budget => BudgetPage(
        key: const ValueKey('tab-budget'),
        month: _month,
        onMonthChange: (m) => setState(() => _month = m),
      ),
      TabKey.settings => SettingsPage(
        key: const ValueKey('tab-settings'),
        onOpenAchievements: () => showAchievementsSheet(context),
        fileIo: widget.fileIo,
      ),
    };

    return PopScope(
      canPop: _tab == TabKey.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tab != TabKey.home) {
          setState(() => _tab = TabKey.home);
        }
      },
      child: ColoredBox(
        color: isWide ? colors.bgOuter : colors.bg,
        child: Center(
          child: Container(
            constraints: const BoxConstraints(
              maxWidth: AppTheme.contentMaxWidth,
            ),
            decoration: BoxDecoration(
              color: colors.bg,
              boxShadow: isWide
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: colors.isDark ? 0.45 : 0.14,
                        ),
                        blurRadius: 48,
                        spreadRadius: -16,
                      ),
                    ]
                  : null,
            ),
            child: Scaffold(
              backgroundColor: colors.bg,
              body: SafeArea(
                bottom: false,
                child: Stack(
                  children: [
                    Column(
                      children: [
                        if (store.corrupted)
                          const _DataAlertBanner(
                            danger: true,
                            text:
                                '本地数据无法读取，已进入只读保护（不会覆盖原始数据）。原始内容已备份到 jizhang.data.v1.corrupt，请从「我的 → 从备份恢复」导入最近的 JSON 备份。',
                          )
                        else if (store.saveFailed)
                          const _DataAlertBanner(
                            danger: false,
                            text:
                                '本地存储写入失败（可能空间已满），新的改动可能不会被保存。请先到「我的 → 备份为 JSON」导出备份。',
                          ),
                        if (syncService != null &&
                            syncService.status == SyncStatus.conflict &&
                            syncService.pendingConflict != null)
                          SyncConflictNotice(
                            onResolve: () =>
                                runInteractiveTursoSync(context, syncService),
                          ),
                        Expanded(child: page),
                      ],
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: AppTabBar(
                        tab: _tab,
                        dueCount: dueCount,
                        onChange: (next) => setState(() => _tab = next),
                        onAdd: _openAdd,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DataAlertBanner extends StatelessWidget {
  const _DataAlertBanner({required this.danger, required this.text});

  final bool danger;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tone = danger ? colors.danger : colors.warn;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        color: tone.withValues(alpha: 0.14),
        child: Text(
          text,
          style: TextStyle(
            color: tone,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            height: 1.5,
          ),
        ),
      ),
    );
  }
}
