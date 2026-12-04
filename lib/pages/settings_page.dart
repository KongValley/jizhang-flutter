/// 「我的」页（移植自 PWA `src/components/Settings.tsx`）。
///
/// 包含：净资产概览、账户 / 分类 / 成就 / 快捷记账 / 提醒 / 外观 / 数据 / 关于各分区，
/// 以及「账户编辑」「分类管理」「分类编辑」弹层。
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/file_io.dart';
import '../core/icon_set.dart';
import '../core/insights.dart';
import '../core/models.dart';
import '../core/stats.dart';
import '../core/storage.dart';
import '../core/store.dart';
import '../core/turso_sync.dart';
import '../core/utils.dart';
import '../core/version.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common_ui.dart';
import 'about_page.dart';
import 'sync_sheet.dart';
import 'templates_sheets.dart';

const List<FontFeature> _tabular = <FontFeature>[FontFeature.tabularFigures()];

const List<int> _dueDayQuickPicks = <int>[1, 5, 10, 15, 20, 25, 31];

TextStyle _ts(
  AppColors colors, {
  double size = 12.5,
  FontWeight? weight,
  Color? color,
  double? height,
  bool tabular = false,
  double letterSpacing = 0,
}) {
  return TextStyle(
    color: color ?? colors.text,
    fontSize: size,
    fontWeight: weight,
    letterSpacing: letterSpacing,
    height: height,
    fontFeatures: tabular ? _tabular : null,
  );
}

/* ------------------------------------------------------------------ */
/* 页面                                                                 */
/* ------------------------------------------------------------------ */

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.onOpenAchievements,
    this.fileIo = const NativeFileIo(),
  });

  final VoidCallback onOpenAchievements;
  final FileIo fileIo;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  // 只为展示存储占用，没必要每次渲染都序列化整个账本
  int _sizeStamp = -1;
  int _sizeKb = 1;
  bool _ioBusy = false;

  int _dataSizeKb(AppData data) {
    if (_sizeStamp != data.updatedAt) {
      _sizeStamp = data.updatedAt;
      _sizeKb = math.max(1, (jsonEncode(data.toJson()).length / 1024).round());
    }
    return _sizeKb;
  }

  /* ---------------- 数据导出 / 恢复 ---------------- */

  Future<bool> _saveFile({
    required String fileName,
    required String content,
    required String mimeType,
  }) async {
    if (_ioBusy) return false;
    _ioBusy = true;
    try {
      return await widget.fileIo.saveTextFile(
        fileName: fileName,
        content: content,
        mimeType: mimeType,
      );
    } on PlatformException catch (e) {
      if (e.code != 'already_active' && mounted) {
        showAppToast(context, '导出失败，请重试', tone: ToastTone.warn);
      }
      return false;
    } catch (_) {
      if (mounted) {
        showAppToast(context, '导出失败，请重试', tone: ToastTone.warn);
      }
      return false;
    } finally {
      _ioBusy = false;
    }
  }

  Future<void> _exportCsv({String? month}) async {
    final data = StoreScope.of(context).data;
    if (data.transactions.isEmpty) {
      showAppToast(context, '还没有账单可以导出');
      return;
    }
    final fileName = month != null ? '记账本-$month.csv' : '记账本-全部-${stamp()}.csv';
    final ok = await _saveFile(
      fileName: fileName,
      content: toCsv(data, month: month),
      mimeType: 'text/csv',
    );
    if (!ok || !mounted) return;
    showAppToast(context, 'CSV 已导出');
  }

  Future<void> _backupJson() async {
    final data = StoreScope.of(context).data;
    final ok = await _saveFile(
      fileName: '记账本备份-${stamp()}.json',
      content: toBackup(data),
      mimeType: 'application/json',
    );
    if (!ok || !mounted) return;
    showAppToast(context, '备份文件已生成');
  }

  Future<void> _restoreFromBackup() async {
    if (_ioBusy) return;
    _ioBusy = true;
    final String? text;
    try {
      text = await widget.fileIo.pickJsonText();
    } on PlatformException catch (e) {
      if (e.code != 'already_active' && mounted) {
        showAppToast(context, '读取文件失败，请重试', tone: ToastTone.warn);
      }
      return;
    } catch (_) {
      if (!mounted) return;
      showAppToast(context, '文件解析失败，请选择正确的备份文件');
      return;
    } finally {
      _ioBusy = false;
    }
    if (text == null || !mounted) return;
    final AppData next;
    try {
      next = normalizeData(jsonDecode(text));
    } catch (_) {
      if (!mounted) return;
      showAppToast(context, '文件解析失败，请选择正确的备份文件');
      return;
    }
    final ok = await showAppConfirm(
      context,
      title: '用备份覆盖当前数据？',
      message:
          '备份包含 ${next.transactions.length} 笔账单、${next.accounts.length} 个账户、${next.categories.length} 个分类。当前数据将被替换。',
      confirmText: '恢复',
    );
    if (!ok || !mounted) return;
    StoreScope.of(context).replaceData(next);
    showAppToast(context, '备份已恢复');
  }

  Future<void> _clearAllTransactions() async {
    final store = StoreScope.of(context);
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final count = store.data.transactions.length;
    final ok = await showAppConfirm(
      context,
      title: '清空所有账单？',
      message: '将删除全部 $count 笔账单和预算，账户与分类保留。建议先备份。',
      confirmText: '清空',
      danger: true,
    );
    if (!ok || !mounted) return;
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    store.clearTransactions();
    showAppToast(context, '账单已清空');
  }

  Future<void> _resetEverything() async {
    final ok = await showAppConfirm(
      context,
      title: '恢复默认数据？',
      message: '所有账单、账户、分类和预算都会被重置为初始状态，且无法恢复。',
      confirmText: '恢复默认',
      danger: true,
    );
    if (!ok || !mounted) return;
    StoreScope.of(context).resetAll();
    showAppToast(context, '已恢复默认数据');
  }

  /* ---------------- 弹层 ---------------- */

  void _openAccountEditor(Account? account) {
    showAppSheet<void>(
      context: context,
      title: account != null ? '编辑账户' : '添加账户',
      subtitle: '账户余额 = 期初余额 + 收入 − 支出',
      builder: (BuildContext _) => _AccountEditor(account: account),
    );
  }

  void _openCategoryManager(MoneyType tab) {
    showAppSheet<void>(
      context: context,
      isTall: true,
      title: '分类管理',
      subtitle: '修改图标名称、归档不常用的分类',
      builder: (BuildContext _) => _CategoryManager(initialTab: tab),
    );
  }

  void _openAbout() {
    Navigator.of(context).push(AboutPage.route());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final store = StoreScope.of(context);
    final syncService = SyncScope.maybeOf(context);
    final data = store.data;

    final badges = buildBadges(data);
    final streak = recordStreak(data.transactions);
    final unlockedCount = badges.where((b) => b.unlocked).length;
    final sizeKb = _dataSizeKb(data);
    final worth = netWorthAt(data, todayKey());
    // 一次遍历同时得到每个账户的余额与账单数，供账户列表复用
    final balances = balanceMap(data.transactions, data.accounts);
    final counts = <String, int>{};
    for (final t in data.transactions) {
      counts[t.accountId] = (counts[t.accountId] ?? 0) + 1;
      final to = t.toAccountId;
      if (to != null && to.isNotEmpty) {
        counts[to] = (counts[to] ?? 0) + 1;
      }
    }

    final accounts = data.accounts;
    Account? firstActive;
    for (final a in accounts) {
      if (!a.archived) {
        firstActive = a;
        break;
      }
    }
    final reconcileTarget = firstActive;
    final expenseCount = data.categories
        .where((c) => c.type == MoneyType.expense && !c.archived)
        .length;
    final incomeCount = data.categories
        .where((c) => c.type == MoneyType.income && !c.archived)
        .length;
    final activeCount = accounts.where((a) => !a.archived).length;
    final thisMonth = currentMonth();

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        108 + MediaQuery.paddingOf(context).bottom,
      ),
      children: <Widget>[
        // 顶部栏
        SizedBox(
          height: 50,
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '我的',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ts(
                    colors,
                    size: 24,
                    weight: FontWeight.w700,
                    letterSpacing: -0.72,
                    height: 1.25,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: colors.surface,
                  border: Border.all(color: colors.line),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    AppIcon('shield', size: 13, color: colors.text2),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '数据在本机',
                        maxLines: 1,
                        style: _ts(
                          colors,
                          size: 10.5,
                          weight: FontWeight.w600,
                          color: colors.text2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // 净资产概览
        AppCard(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.all(18),
          color: Color.lerp(colors.surface, colors.primary, 0.08),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('净资产', style: _ts(colors, size: 12, color: colors.text3)),
              const SizedBox(height: 2),
              Text(
                signedYuan(worth.net),
                maxLines: 1,
                style: _ts(
                  colors,
                  size: 32,
                  weight: FontWeight.w700,
                  letterSpacing: -0.96,
                  tabular: true,
                  color: worth.net < 0 ? colors.danger : null,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: <Widget>[
                  Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        TextSpan(
                          text: '总资产 ',
                          style: _ts(colors, size: 11.5, color: colors.text3),
                        ),
                        TextSpan(
                          text: yuan(worth.assets, decimals: 0),
                          style: _ts(
                            colors,
                            size: 11.5,
                            weight: FontWeight.w600,
                            color: colors.text2,
                            tabular: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        TextSpan(
                          text: '总负债 ',
                          style: _ts(colors, size: 11.5, color: colors.text3),
                        ),
                        TextSpan(
                          text: yuan(worth.liabilities, decimals: 0),
                          style: _ts(
                            colors,
                            size: 11.5,
                            weight: FontWeight.w600,
                            color: worth.liabilities > 0
                                ? colors.expense
                                : colors.text2,
                            tabular: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: <Widget>[
                  Text(
                    '$activeCount 个账户',
                    style: _ts(
                      colors,
                      size: 11,
                      color: colors.text3.withValues(alpha: 0.85),
                    ),
                  ),
                  Text(
                    '${data.transactions.length} 笔账单',
                    style: _ts(
                      colors,
                      size: 11,
                      color: colors.text3.withValues(alpha: 0.85),
                    ),
                  ),
                  Text(
                    '$sizeKb KB 本地数据',
                    style: _ts(
                      colors,
                      size: 11,
                      color: colors.text3.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // 账户
        _Section(
          title: '账户',
          action: _TextBtn(label: '添加', onTap: () => _openAccountEditor(null)),
          child: AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (accounts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                    child: Text(
                      '还没有账户',
                      style: _ts(
                        colors,
                        size: 12.5,
                        color: colors.text3,
                        height: 1.6,
                      ),
                    ),
                  )
                else
                  for (var i = 0; i < accounts.length; i++) ...<Widget>[
                    if (i > 0) Divider(height: 1, color: colors.line),
                    Builder(
                      builder: (BuildContext context) {
                        final account = accounts[i];
                        final count = counts[account.id] ?? 0;
                        final balance =
                            balances[account.id] ?? account.initialBalance;
                        final sub = StringBuffer(
                          '期初 ${signedYuan(account.initialBalance)} · $count 笔账单',
                        );
                        final dueDay = account.dueDay;
                        if (dueDay != null) sub.write(' · 每月 $dueDay 日还款');
                        return _Row(
                          icon: accountIcon(account.kind),
                          title: account.name,
                          sub: sub.toString(),
                          tags: <Widget>[
                            if (accountNature(account) ==
                                AccountNature.liability)
                              AppTag(text: '负债', color: colors.expense),
                            if (account.archived) const AppTag(text: '已归档'),
                          ],
                          value: signedYuan(balance),
                          valueColor: balance < 0 ? colors.danger : null,
                          muted: account.archived,
                          onTap: () => _openAccountEditor(account),
                        );
                      },
                    ),
                  ],
                if (reconcileTarget != null) ...<Widget>[
                  if (accounts.isNotEmpty)
                    Divider(height: 1, color: colors.line),
                  _Row(
                    icon: 'zap',
                    title: '余额校准',
                    sub: '按真实余额修正账户，自动生成调整记录',
                    chevron: true,
                    onTap: () => showReconcileSheet(
                      context,
                      initialAccountId: reconcileTarget.id,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        // 分类
        _Section(
          title: '分类',
          action: _TextBtn(
            label: '管理',
            onTap: () => _openCategoryManager(MoneyType.expense),
          ),
          child: AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                _Row(
                  icon: 'tag',
                  title: '支出分类',
                  sub: '$expenseCount 个可用',
                  chevron: true,
                  onTap: () => _openCategoryManager(MoneyType.expense),
                ),
                Divider(height: 1, color: colors.line),
                _Row(
                  icon: 'money',
                  title: '收入分类',
                  sub: '$incomeCount 个可用',
                  chevron: true,
                  onTap: () => _openCategoryManager(MoneyType.income),
                ),
              ],
            ),
          ),
        ),

        // 成就
        _Section(
          title: '成就',
          hint: '已解锁 $unlockedCount/${badges.length}',
          action: _TextBtn(label: '查看', onTap: widget.onOpenAchievements),
          child: AppCard(
            padding: EdgeInsets.zero,
            child: _Row(
              icon: 'award',
              iconColor: colors.warn,
              iconBackground: colors.warn.withValues(alpha: 0.14),
              title: '我的成就',
              sub: streak.current > 0
                  ? '连续记账 ${streak.current} 天 · 最长 ${streak.best} 天'
                  : '记下第一笔，开始收集徽章',
              value: '$unlockedCount/${badges.length}',
              onTap: widget.onOpenAchievements,
            ),
          ),
        ),

        // 快捷记账
        _Section(
          title: '快捷记账',
          action: _TextBtn(
            label: '管理',
            onTap: () => showTemplatesSheet(context),
          ),
          child: AppCard(
            padding: EdgeInsets.zero,
            child: _Row(
              icon: 'zap',
              title: '常用模板',
              sub: data.templates.isNotEmpty
                  ? '${data.templates.length} 个模板，首页一键记录'
                  : '把常买的组合存成模板，首页一键记账',
              chevron: true,
              onTap: () => showTemplatesSheet(context),
            ),
          ),
        ),

        // 提醒
        _Section(
          title: '提醒',
          hint: '只在本机提示',
          child: AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                _Row(
                  icon: 'target',
                  title: '今天还能花多少',
                  sub: '按本月预算剩余额度和天数计算',
                  trailing: AppToggle(
                    value: data.settings.budgetReminder,
                    semanticLabel: '今天还能花多少',
                    onChanged: (budgetReminder) {
                      if (store.corrupted) {
                        showAppToast(
                          context,
                          '数据文件损坏，当前为只读保护模式',
                          tone: ToastTone.warn,
                        );
                        return;
                      }
                      store.updateSettings(budgetReminder: budgetReminder);
                    },
                  ),
                ),
                Divider(height: 1, color: colors.line),
                _Row(
                  icon: 'flame',
                  title: '连续超支提醒',
                  sub: '连续 3 天超过日均时提示',
                  trailing: AppToggle(
                    value: data.settings.overspendAlert,
                    semanticLabel: '连续超支提醒',
                    onChanged: (overspendAlert) {
                      if (store.corrupted) {
                        showAppToast(
                          context,
                          '数据文件损坏，当前为只读保护模式',
                          tone: ToastTone.warn,
                        );
                        return;
                      }
                      store.updateSettings(overspendAlert: overspendAlert);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),

        // 外观
        _Section(
          title: '外观',
          child: AppCard(
            padding: const EdgeInsets.all(12),
            child: SegmentedControl<ThemeModeSetting>(
              value: data.settings.theme,
              options: const <SegmentOption<ThemeModeSetting>>[
                SegmentOption(value: ThemeModeSetting.auto, label: '跟随系统'),
                SegmentOption(value: ThemeModeSetting.light, label: '浅色'),
                SegmentOption(value: ThemeModeSetting.dark, label: '深色'),
              ],
              onChange: (theme) {
                if (store.corrupted) {
                  showAppToast(
                    context,
                    '数据文件损坏，当前为只读保护模式',
                    tone: ToastTone.warn,
                  );
                  return;
                }
                store.setTheme(theme);
              },
            ),
          ),
        ),

        // 云同步
        if (syncService != null)
          _Section(
            title: '云同步',
            hint: 'Turso 私有库 · 本地优先',
            child: AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: <Widget>[
                  Builder(
                    builder: (BuildContext _) {
                      final info = describeSyncState(syncService, colors);
                      return _Row(
                        icon: 'lock',
                        iconColor: info.accent ?? colors.primary,
                        iconBackground: (info.accent ?? colors.primary)
                            .withValues(alpha: 0.12),
                        title: info.title,
                        sub: info.subtitle,
                        trailing: buildSyncTrailingBadge(syncService, colors),
                        chevron: true,
                        onTap: () => showTursoSyncSheet(
                          context,
                          syncService: syncService,
                        ),
                      );
                    },
                  ),
                  if (syncService.isConfigured) ...<Widget>[
                    Divider(height: 1, color: colors.line),
                    _Row(
                      icon: 'restore',
                      title: syncService.isSyncing ? '正在同步...' : '立即同步',
                      sub: syncService.config.autoSync
                          ? '已开启自动同步，可随时手动拉取/推送'
                          : '手动将本地与云端保持同步',
                      chevron: !syncService.isSyncing,
                      onTap: syncService.isSyncing
                          ? null
                          : () => runInteractiveTursoSync(context, syncService),
                    ),
                  ],
                  if (syncService.status == SyncStatus.conflict &&
                      syncService.pendingConflict != null) ...<Widget>[
                    Divider(height: 1, color: colors.line),
                    SyncConflictNotice(
                      onResolve: () =>
                          runInteractiveTursoSync(context, syncService),
                    ),
                  ],
                ],
              ),
            ),
          ),

        // 数据
        _Section(
          title: '数据',
          hint: '备份文件可随时恢复',
          child: AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                _Row(
                  icon: 'download',
                  title: '导出 CSV（全部）',
                  sub: '可用 Excel、Numbers 打开',
                  chevron: true,
                  onTap: () => _exportCsv(),
                ),
                Divider(height: 1, color: colors.line),
                _Row(
                  icon: 'calendar',
                  title: '导出本月 CSV',
                  sub: monthLabel(thisMonth),
                  chevron: true,
                  onTap: () => _exportCsv(month: thisMonth),
                ),
                Divider(height: 1, color: colors.line),
                _Row(
                  icon: 'save',
                  title: '备份为 JSON',
                  sub: '完整备份，可原样恢复',
                  chevron: true,
                  onTap: _backupJson,
                ),
                Divider(height: 1, color: colors.line),
                _Row(
                  icon: 'upload',
                  title: '从备份恢复',
                  sub: '选择之前导出的 JSON 文件',
                  chevron: true,
                  onTap: _restoreFromBackup,
                ),
                Divider(height: 1, color: colors.line),
                _Row(
                  icon: 'trash',
                  title: '清空所有账单',
                  sub: '保留账户和分类',
                  chevron: true,
                  danger: true,
                  onTap: _clearAllTransactions,
                ),
                Divider(height: 1, color: colors.line),
                _Row(
                  icon: 'restore',
                  title: '恢复默认数据',
                  sub: '清除全部设置与记录',
                  chevron: true,
                  danger: true,
                  onTap: _resetEverything,
                ),
              ],
            ),
          ),
        ),

        // 关于
        _Section(
          title: '关于',
          hint: '作者与开源项目',
          child: AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                _Row(
                  key: const Key('btn_open_about'),
                  icon: 'info',
                  iconColor: colors.primary,
                  iconBackground: colors.primarySoft,
                  title: '关于与开源',
                  sub: '开发者 @KongValley · GitHub 主页与项目仓库',
                  chevron: true,
                  onTap: _openAbout,
                ),
                Divider(height: 1, color: colors.line),
                _Row(
                  icon: 'receipt',
                  title: '记账本',
                  sub: '版本 $appVersion · 无需登录，无广告',
                  chevron: true,
                  onTap: _openAbout,
                ),
                Divider(height: 1, color: colors.line),
                const _Row(
                  icon: 'shield',
                  title: '本地数据保护',
                  sub: '数据保存在本机应用目录，换设备或卸载前请先导出 JSON 备份',
                ),
              ],
            ),
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(12, 22, 12, 0),
          child: Text(
            '数据保存在本机应用目录，换设备或卸载前请先导出 JSON 备份。',
            textAlign: TextAlign.center,
            style: _ts(colors, size: 11, color: colors.text3, height: 1.7),
          ),
        ),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/* 页面内的小部件                                                        */
/* ------------------------------------------------------------------ */

/// `.settings-section` + `.section-head`
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    this.hint,
    this.action,
    required this.child,
  });

  final String title;
  final String? hint;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _ts(colors, size: 14, weight: FontWeight.w600),
                      ),
                    ),
                    if (hint != null) ...<Widget>[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          hint!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _ts(colors, size: 11.5, color: colors.text3),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (action != null) ...<Widget>[
                const SizedBox(width: 8),
                action!,
              ],
            ],
          ),
        ),
        child,
      ],
    );
  }
}

/// `.text-btn`
class _TextBtn extends StatelessWidget {
  const _TextBtn({
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = danger ? colors.danger : colors.primary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _ts(colors, size: 12.5, weight: FontWeight.w600, color: color),
        ),
      ),
    );
  }
}

/// `.row`：设置项一行（图标 + 标题/副标题 + 右侧数值 / 控件 / 箭头）
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.icon,
    required this.title,
    this.sub,
    this.tags = const <Widget>[],
    this.value,
    this.valueColor,
    this.trailing,
    this.chevron = false,
    this.danger = false,
    this.muted = false,
    this.onTap,
    this.iconColor,
    this.iconBackground,
  });

  final String icon;
  final String title;
  final String? sub;
  final List<Widget> tags;
  final String? value;
  final Color? valueColor;
  final Widget? trailing;
  final bool chevron;
  final bool danger;
  final bool muted;
  final VoidCallback? onTap;
  final Color? iconColor;
  final Color? iconBackground;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final sub = this.sub;
    final Widget row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconBackground ?? colors.surface2,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Center(
              child: AppIcon(icon, size: 18, color: iconColor ?? colors.text2),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _ts(
                          colors,
                          size: 14,
                          weight: FontWeight.w500,
                          color: danger ? colors.danger : null,
                        ),
                      ),
                    ),
                    for (final tag in tags) ...<Widget>[
                      const SizedBox(width: 6),
                      tag,
                    ],
                  ],
                ),
                if (sub != null) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _ts(colors, size: 11.5, color: colors.text3),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 12),
            trailing!,
          ] else if (value != null) ...<Widget>[
            const SizedBox(width: 12),
            // 数值上限 112：320px 屏幕上扣除图标、间距后，标题区仍能放下「负债」「已归档」两个标签
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 112),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  value!,
                  maxLines: 1,
                  style: _ts(
                    colors,
                    size: 13.5,
                    weight: FontWeight.w600,
                    color: valueColor ?? colors.text2,
                    tabular: true,
                  ),
                ),
              ),
            ),
          ] else if (chevron) ...<Widget>[
            const SizedBox(width: 12),
            AppIcon('chevron-right', size: 16, color: colors.text3),
          ],
        ],
      ),
    );
    Widget result = onTap == null ? row : InkWell(onTap: onTap, child: row);
    if (muted) result = Opacity(opacity: 0.58, child: result);
    return result;
  }
}

/// `.sheet-links`：弹层底部的左右两个文字按钮
class _SheetLinks extends StatelessWidget {
  const _SheetLinks({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Flexible(child: left),
          Flexible(child: right),
        ],
      ),
    );
  }
}

/// `.field`
class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child, this.hint});

  final String label;
  final Widget child;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            label,
            style: _ts(
              colors,
              size: 12,
              weight: FontWeight.w600,
              color: colors.text3,
            ),
          ),
          const SizedBox(height: 8),
          child,
          if (hint != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              hint!,
              style: _ts(colors, size: 11.5, color: colors.text3, height: 1.55),
            ),
          ],
        ],
      ),
    );
  }
}

/// 弹层内容外层的键盘避让：键盘弹起时整体上移。
///
/// [child] 是可滚动的表单主体；[footer]（主按钮等）固定在弹层底部、不随内容滚动，
/// 键盘弹起时仍然可见。两者之间画一条分隔线。
Widget _sheetBody({
  required BuildContext context,
  required Widget child,
  Widget? footer,
}) {
  final bool pinned = footer != null;
  return AnimatedPadding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    duration: const Duration(milliseconds: 200),
    curve: Curves.easeOut,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(18, 2, 18, pinned ? 10 : 22),
            child: child,
          ),
        ),
        if (footer != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            decoration: BoxDecoration(
              color: context.colors.surface,
              border: Border(top: BorderSide(color: context.colors.line)),
            ),
            child: footer,
          ),
      ],
    ),
  );
}

final RegExp _decimalValid = RegExp(r'^\d{0,10}(?:\.\d{0,2})?$');

/// 只放行「纯数字 + 至多一个小数点 + 两位小数」的输入
class _DecimalFormatter extends TextInputFormatter {
  const _DecimalFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (_decimalValid.hasMatch(newValue.text)) return newValue;
    return oldValue;
  }
}

/// 还款日：只允许 1 到 31 之间的整数
class _DueDayFormatter extends TextInputFormatter {
  const _DueDayFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) return newValue;
    final digits = newValue.text.replaceAll(RegExp(r'[^\d]'), '');
    if (digits.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }
    final n = int.tryParse(digits);
    if (n == null || n < 1 || n > 31) return oldValue;
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 账户编辑弹层                                                         */
/* ------------------------------------------------------------------ */

class _AccountEditor extends StatefulWidget {
  const _AccountEditor({this.account});

  final Account? account;

  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _initialCtrl = TextEditingController();
  final TextEditingController _dueDayCtrl = TextEditingController();
  late AccountKind _kind;
  late AccountNature _nature;

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    _kind = account?.kind ?? AccountKind.cash;
    _nature = account != null ? accountNature(account) : AccountNature.asset;
    _nameCtrl.text = account?.name ?? '';
    if (account != null) {
      _initialCtrl.text = centsToInput(account.initialBalance.abs());
    }
    final dueDay = account?.dueDay;
    _dueDayCtrl.text = dueDay != null ? '$dueDay' : '';
    _dueDayCtrl.addListener(_onDueDayChanged);
  }

  void _onDueDayChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _dueDayCtrl.removeListener(_onDueDayChanged);
    _nameCtrl.dispose();
    _initialCtrl.dispose();
    _dueDayCtrl.dispose();
    super.dispose();
  }

  void _save(AppStore store) {
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      showAppToast(context, '请填写账户名称');
      return;
    }
    final isLiability = _nature == AccountNature.liability;
    int? parsedDueDay;
    if (isLiability && _dueDayCtrl.text.trim().isNotEmpty) {
      final n = int.tryParse(_dueDayCtrl.text.trim());
      if (n == null || n < 1 || n > 31) {
        showAppToast(context, '每月还款日请填写 1 到 31 之间的整数');
        return;
      }
      parsedDueDay = n;
    }
    final amount = parseAmountText(_initialCtrl.text);
    final initialBalance = isLiability ? -amount.abs() : amount;
    final dueDay = isLiability ? parsedDueDay : null;
    final account = widget.account;
    if (account != null) {
      store.updateAccount(
        account.id,
        name: name,
        kind: _kind,
        nature: _nature,
        initialBalance: initialBalance,
        dueDay: dueDay,
      );
      showAppToast(context, '账户已更新');
    } else {
      store.addAccount(
        name: name,
        kind: _kind,
        nature: _nature,
        initialBalance: initialBalance,
        dueDay: dueDay,
      );
      showAppToast(context, '账户已添加');
    }
    Navigator.of(context).pop();
  }

  Future<void> _archive(AppStore store) async {
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final account = widget.account;
    if (account == null) return;
    if (!account.archived) {
      var used = 0;
      for (final t in store.data.transactions) {
        if (t.accountId == account.id || t.toAccountId == account.id) {
          used += 1;
        }
      }
      final ok = await showAppConfirm(
        context,
        title: '归档「${account.name}」？',
        message: used > 0
            ? '该账户有 $used 笔历史账单，归档后不会出现在记账选择里，历史记录仍然保留。'
            : '归档后不会出现在记账选择里，可以随时恢复。',
        confirmText: '归档',
      );
      if (!ok || !mounted) return;
      if (store.corrupted) {
        showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
        return;
      }
      store.updateAccount(account.id, archived: true);
      showAppToast(context, '已归档');
    } else {
      store.updateAccount(account.id, archived: false);
      showAppToast(context, '已恢复');
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete(AppStore store) async {
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final account = widget.account;
    if (account == null) return;
    // 转入方（toAccountId）也算使用过，否则删除会留下悬空转账
    var used = 0;
    for (final t in store.data.transactions) {
      if (t.accountId == account.id || t.toAccountId == account.id) used += 1;
    }
    if (used > 0) {
      showAppToast(context, '该账户已有账单，只能归档');
      return;
    }
    final debtCount = store.data.debts
        .where((d) => d.accountId == account.id)
        .length;
    final recCount = store.data.recurring
        .where((r) => r.accountId == account.id)
        .length;
    final tplCount = store.data.templates
        .where((t) => t.accountId == account.id)
        .length;
    final extra = <String>[
      if (debtCount > 0) '$debtCount 个还款计划',
      if (recCount > 0) '$recCount 条周期账单',
      if (tplCount > 0) '$tplCount 个快捷模板',
    ];
    final ok = await showAppConfirm(
      context,
      title: '删除账户「${account.name}」？',
      message: extra.isEmpty
          ? '删除后无法恢复。'
          : '删除后无法恢复，同时会删除关联的 ${extra.join('、')}。',
      confirmText: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    store.deleteAccount(account.id);
    showAppToast(context, '账户已删除');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final store = StoreScope.of(context);
    final account = widget.account;
    AccountKindOption kindMeta = accountKinds[0];
    for (final k in accountKinds) {
      if (k.value == _kind) {
        kindMeta = k;
        break;
      }
    }
    final isLiability = _nature == AccountNature.liability;
    final dueDay = _dueDayCtrl.text.trim();

    return _sheetBody(
      context: context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Field(
            label: '账户名称',
            child: Semantics(
              label: '账户名称',
              child: TextField(
                controller: _nameCtrl,
                maxLength: 12,
                textInputAction: TextInputAction.next,
                style: _ts(colors, size: 15),
                decoration: InputDecoration(hintText: kindMeta.label),
              ),
            ),
          ),
          _Field(
            label: '类型',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final k in accountKinds)
                  AppChip(
                    label: k.label,
                    icon: k.icon,
                    active: _kind == k.value,
                    onTap: () => setState(() {
                      _kind = k.value;
                      _nature = k.value == AccountKind.credit
                          ? AccountNature.liability
                          : AccountNature.asset;
                    }),
                  ),
              ],
            ),
          ),
          _Field(
            label: '账户性质',
            hint: '信用卡、房贷、借款等计为负债，余额会从净资产中扣除',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                AppChip(
                  label: '资产',
                  active: _nature == AccountNature.asset,
                  onTap: () => setState(() => _nature = AccountNature.asset),
                ),
                AppChip(
                  label: '负债',
                  active: isLiability,
                  onTap: () =>
                      setState(() => _nature = AccountNature.liability),
                ),
              ],
            ),
          ),
          _Field(
            label: isLiability ? '期初欠款' : '期初余额',
            hint: isLiability ? '填入当前欠款金额，例如信用卡未还 ¥1,200 就填 1200' : null,
            child: _AmountInline(
              controller: _initialCtrl,
              semanticLabel: isLiability ? '期初欠款' : '期初余额',
            ),
          ),
          if (isLiability)
            _Field(
              label: '每月还款日（可选）',
              hint: '设置后会在「统计 → 还款」的还款日历中标出还款日期',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _DueDayInput(
                    controller: _dueDayCtrl,
                    onClear: dueDay.isEmpty ? null : () => _dueDayCtrl.clear(),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final d in _dueDayQuickPicks)
                        AppChip(
                          label: d == 31 ? '月末' : '$d日',
                          small: true,
                          active: dueDay == '$d',
                          onTap: () {
                            final text = '$d';
                            _dueDayCtrl.value = TextEditingValue(
                              text: text,
                              selection: TextSelection.collapsed(
                                offset: text.length,
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppButton(
            label: '保存',
            block: true,
            tall: true,
            onPressed: () => _save(store),
          ),
          if (account != null) ...<Widget>[
            const SizedBox(height: 12),
            _SheetLinks(
              left: _TextBtn(
                label: account.archived ? '恢复账户' : '归档账户',
                onTap: () => _archive(store),
              ),
              right: _TextBtn(
                label: '删除账户',
                danger: true,
                onTap: () => _delete(store),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// `.amount-inline`：带 ¥ 前缀的行内金额输入
class _AmountInline extends StatelessWidget {
  const _AmountInline({required this.controller, required this.semanticLabel});

  final TextEditingController controller;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: colors.surface2,
        border: Border.all(color: colors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Text('¥', style: _ts(colors, size: 15, color: colors.text3)),
          const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              label: semanticLabel,
              child: TextField(
                controller: controller,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                  const _DecimalFormatter(),
                ],
                style: _ts(colors, size: 16, tabular: true),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '0.00',
                  hintStyle: _ts(
                    colors,
                    size: 16,
                    color: colors.text3.withValues(alpha: 0.6),
                    tabular: true,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// `.due-day-input`：「每月 [  ] 日」
class _DueDayInput extends StatelessWidget {
  const _DueDayInput({required this.controller, this.onClear});

  final TextEditingController controller;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final labelStyle = _ts(colors, size: 13.5, color: colors.text2);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surface2,
        border: Border.all(color: colors.lineStrong),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Text('每月', style: labelStyle),
          const SizedBox(width: 8),
          SizedBox(
            width: 56,
            child: Semantics(
              label: '每月还款日',
              child: TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                  const _DueDayFormatter(),
                ],
                maxLength: 2,
                textAlign: TextAlign.center,
                style: _ts(
                  colors,
                  size: 15,
                  weight: FontWeight.w600,
                  tabular: true,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  counterText: '',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  hintText: '不设',
                  hintStyle: _ts(
                    colors,
                    size: 15,
                    color: colors.text3,
                    tabular: true,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text('日', style: labelStyle),
          if (onClear != null) ...<Widget>[
            const SizedBox(width: 8),
            _TextBtn(label: '清除', onTap: onClear!),
          ],
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 分类管理弹层                                                         */
/* ------------------------------------------------------------------ */

class _CategoryManager extends StatefulWidget {
  const _CategoryManager({required this.initialTab});

  final MoneyType initialTab;

  @override
  State<_CategoryManager> createState() => _CategoryManagerState();
}

class _CategoryManagerState extends State<_CategoryManager> {
  late MoneyType _tab = widget.initialTab;

  Future<void> _openEditor(LedgerCategory? category) {
    final key = GlobalKey<_CategoryEditorState>();
    return showAppDialog<void>(
      context: context,
      title: category == null ? '新建分类' : '编辑分类',
      builder: (BuildContext _) =>
          _CategoryEditor(key: key, category: category, type: _tab),
      actions: <Widget>[
        Builder(
          builder: (BuildContext dialogContext) => AppButton(
            label: '取消',
            variant: AppButtonVariant.ghost,
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
        ),
        AppButton(label: '保存', onPressed: () => key.currentState?.save()),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final data = StoreScope.of(context).data;
    // 未归档的排在前面，同类之间保持原有顺序
    final items =
        <(int, LedgerCategory)>[
          for (final (i, c) in data.categories.indexed)
            if (c.type == _tab) (i, c),
        ]..sort((a, b) {
          final r = (a.$2.archived ? 1 : 0).compareTo(b.$2.archived ? 1 : 0);
          return r != 0 ? r : a.$1.compareTo(b.$1);
        });

    return _sheetBody(
      context: context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SegmentedControl<MoneyType>(
            value: _tab,
            options: const <SegmentOption<MoneyType>>[
              SegmentOption(value: MoneyType.expense, label: '支出'),
              SegmentOption(value: MoneyType.income, label: '收入'),
            ],
            onChange: (tab) => setState(() => _tab = tab),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              const double gap = 8;
              final double tileWidth = (constraints.maxWidth - gap * 3) / 4;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: <Widget>[
                  for (final (_, c) in items)
                    SizedBox(
                      width: tileWidth,
                      child: _ManageTile(
                        category: c,
                        onTap: () => _openEditor(c),
                      ),
                    ),
                  SizedBox(
                    width: tileWidth,
                    child: _ManageTile(onTap: () => _openEditor(null)),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            '已被账单使用的分类不能删除，可以归档隐藏。',
            textAlign: TextAlign.center,
            style: _ts(colors, size: 11.5, color: colors.text3, height: 1.6),
          ),
        ],
      ),
    );
  }
}

/// `.manage-item`：分类管理里的 4 列网格项（`category` 为空时是「新建」）
class _ManageTile extends StatelessWidget {
  const _ManageTile({this.category, required this.onTap});

  final LedgerCategory? category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cat = category;
    final add = cat == null;
    final catColor = parseHexColor(cat?.color ?? '#94a3b8');
    final borderRadius = BorderRadius.circular(14);
    final ShapeBorder shape = add
        ? _DashedRRectBorder(
            side: BorderSide(color: colors.line),
            borderRadius: borderRadius,
          )
        : RoundedRectangleBorder(
            side: BorderSide(color: colors.line),
            borderRadius: borderRadius,
          );

    final Widget tile = InkWell(
      onTap: onTap,
      borderRadius: borderRadius,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        decoration: ShapeDecoration(
          color: add ? Colors.transparent : colors.surface,
          shape: shape,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: add ? colors.surface2 : catColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: AppIcon(
                  add ? 'plus' : cat.icon,
                  size: add ? 20 : 19,
                  color: add ? colors.text3 : catColor,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              add ? '新建' : cat.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: _ts(
                colors,
                size: 11.5,
                color: add ? colors.text3 : colors.text2,
              ),
            ),
          ],
        ),
      ),
    );
    if (cat != null && cat.archived) {
      return Opacity(opacity: 0.45, child: tile);
    }
    return tile;
  }
}

/// 虚线描边的圆角矩形（CSS `border-style: dashed`）
class _DashedRRectBorder extends RoundedRectangleBorder {
  const _DashedRRectBorder({
    required super.side,
    required super.borderRadius,
    this.dashLength = 4,
    this.gapLength = 3,
  });

  final double dashLength;
  final double gapLength;

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none ||
        side.width <= 0 ||
        dashLength <= 0 ||
        dashLength + gapLength <= 0) {
      return;
    }
    final Paint paint = Paint()
      ..color = side.color
      ..strokeWidth = side.width
      ..style = PaintingStyle.stroke;
    final Path outline = getOuterPath(rect, textDirection: textDirection);
    for (final PathMetric metric in outline.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final double end = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + gapLength;
      }
    }
  }

  @override
  _DashedRRectBorder scale(double t) => _DashedRRectBorder(
    side: side.scale(t),
    borderRadius: borderRadius * t,
    dashLength: dashLength * t,
    gapLength: gapLength * t,
  );

  @override
  _DashedRRectBorder copyWith({
    BorderSide? side,
    BorderRadiusGeometry? borderRadius,
  }) => _DashedRRectBorder(
    side: side ?? this.side,
    borderRadius: borderRadius ?? this.borderRadius,
    dashLength: dashLength,
    gapLength: gapLength,
  );
}

/* ------------------------------------------------------------------ */
/* 分类编辑对话框                                                       */
/* ------------------------------------------------------------------ */

class _CategoryEditor extends StatefulWidget {
  const _CategoryEditor({
    super.key,
    required this.category,
    required this.type,
  });

  final LedgerCategory? category;
  final MoneyType type;

  @override
  State<_CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<_CategoryEditor> {
  final TextEditingController _nameCtrl = TextEditingController();
  late String _icon;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = widget.category?.name ?? '';
    _icon = widget.category?.icon ?? 'tag';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  /// 由对话框底部的「保存」按钮调用
  void save() {
    final store = StoreScope.of(context);
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      showAppToast(context, '请填写分类名称');
      return;
    }
    final category = widget.category;
    if (category != null) {
      store.updateCategory(category.id, name: name, icon: _icon);
      showAppToast(context, '分类已更新');
    } else {
      store.addCategory(
        name: name,
        icon: _icon,
        color: categoryColor(store.data.categories.length),
        type: widget.type,
      );
      showAppToast(context, '分类已添加');
    }
    Navigator.of(context).pop();
  }

  LedgerCategory? _liveCategory(AppStore store) {
    final initial = widget.category;
    if (initial == null) return null;
    for (final c in store.data.categories) {
      if (c.id == initial.id) return c;
    }
    return initial;
  }

  Future<void> _archive(AppStore store) async {
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final category = _liveCategory(store);
    if (category == null) return;
    if (category.archived) {
      store.updateCategory(category.id, archived: false);
      showAppToast(context, '已恢复分类');
      return;
    }
    var remaining = 0;
    for (final c in store.data.categories) {
      if (c.type == category.type && !c.archived && c.id != category.id) {
        remaining += 1;
      }
    }
    if (remaining == 0) {
      showAppToast(context, '至少保留一个可用分类');
      return;
    }
    store.updateCategory(category.id, archived: true);
    showAppToast(context, '已归档分类');
  }

  Future<void> _delete(AppStore store) async {
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final category = _liveCategory(store);
    if (category == null) return;
    if (!category.archived) {
      var remaining = 0;
      for (final c in store.data.categories) {
        if (c.type == category.type && !c.archived && c.id != category.id) {
          remaining += 1;
        }
      }
      if (remaining == 0) {
        showAppToast(context, '至少保留一个可用分类');
        return;
      }
    }
    var used = 0;
    for (final t in store.data.transactions) {
      if (t.categoryId == category.id) used += 1;
    }
    if (used > 0) {
      showAppToast(context, '已有 $used 笔账单使用该分类，只能归档');
      return;
    }
    final budgetCount = store.data.budgets
        .where((b) => b.categoryId == category.id)
        .length;
    final recCount = store.data.recurring
        .where((r) => r.categoryId == category.id)
        .length;
    final tplCount = store.data.templates
        .where((t) => t.categoryId == category.id)
        .length;
    final extra = <String>[
      if (budgetCount > 0) '$budgetCount 项预算',
      if (recCount > 0) '$recCount 条周期账单',
      if (tplCount > 0) '$tplCount 个快捷模板',
    ];
    final ok = await showAppConfirm(
      context,
      title: '删除分类「${category.name}」？',
      message: extra.isEmpty
          ? '删除后无法恢复。'
          : '删除后无法恢复，同时会删除关联的 ${extra.join('、')}。',
      confirmText: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    store.deleteCategory(category.id);
    showAppToast(context, '分类已删除');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final store = StoreScope.of(context);
    final category = _liveCategory(store);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        GridView.count(
          crossAxisCount: 8,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 5,
          crossAxisSpacing: 5,
          children: <Widget>[
            for (final name in iconChoices)
              _IconOption(
                icon: name,
                selected: _icon == name,
                semanticLabel: iconLabels[name] ?? name,
                onTap: () => setState(() => _icon = name),
              ),
          ],
        ),
        const SizedBox(height: 14),
        _Field(
          label: '分类名称',
          child: Semantics(
            label: '分类名称',
            child: TextField(
              controller: _nameCtrl,
              maxLength: 8,
              textInputAction: TextInputAction.done,
              style: _ts(colors, size: 15),
              decoration: const InputDecoration(hintText: '例如：早餐'),
            ),
          ),
        ),
        if (category != null)
          _SheetLinks(
            left: _TextBtn(
              label: category.archived ? '恢复分类' : '归档分类',
              onTap: () => _archive(store),
            ),
            right: _TextBtn(
              label: '删除分类',
              danger: true,
              onTap: () => _delete(store),
            ),
          ),
      ],
    );
  }
}

/// `.icon-option`：图标选择网格里的一格
class _IconOption extends StatelessWidget {
  const _IconOption({
    required this.icon,
    required this.selected,
    required this.semanticLabel,
    required this.onTap,
  });

  final String icon;
  final bool selected;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(
        color: selected ? colors.primary.withValues(alpha: 0.55) : colors.line,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.primarySoft : colors.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: Center(
            child: AppIcon(
              icon,
              size: 20,
              color: selected ? colors.primary : colors.text2,
            ),
          ),
        ),
      ),
    );
  }
}
