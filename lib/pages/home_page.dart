import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/insights.dart';
import '../core/models.dart';
import '../core/stats.dart';
import '../core/storage.dart';
import '../core/store.dart';
import '../core/utils.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common_ui.dart';
import '../widgets/tab_bar.dart';

class QuickAddInput {
  const QuickAddInput({
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.accountId,
    required this.note,
  });

  final MoneyType type;
  final int amount;
  final String categoryId;
  final String accountId;
  final String note;
}

class _QuickChipItem {
  const _QuickChipItem({required this.template, required this.suggest});

  final QuickTemplate template;
  final bool suggest;
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.month,
    required this.onMonthChange,
    required this.onEdit,
    required this.onAdd,
    required this.onQuickAdd,
    required this.onManageTemplates,
    required this.onOpenAchievements,
    this.onOpenRepaymentCalendar,
  });

  final String month;
  final ValueChanged<String> onMonthChange;
  final ValueChanged<LedgerTransaction> onEdit;
  final void Function([QuickMode mode]) onAdd;
  final ValueChanged<QuickAddInput> onQuickAdd;
  final VoidCallback onManageTemplates;
  final VoidCallback onOpenAchievements;
  final VoidCallback? onOpenRepaymentCalendar;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomeSnapshot {
  const _HomeSnapshot({
    required this.data,
    required this.month,
    required this.today,
    required this.catMap,
    required this.accMap,
    required this.balances,
    required this.monthTx,
    required this.summary,
    required this.quickItems,
    required this.todaySummary,
    required this.allowance,
    required this.overStreak,
    required this.record,
    required this.upcoming,
  });

  final AppData data;
  final String month;
  final String today;
  final Map<String, LedgerCategory> catMap;
  final Map<String, Account> accMap;
  final Map<String, int> balances;
  final List<LedgerTransaction> monthTx;
  final Summary summary;
  final List<_QuickChipItem> quickItems;
  final Summary todaySummary;
  final DailyAllowance? allowance;
  final OverspendSignal? overStreak;
  final StreakInfo record;
  final List<RepaymentItem> upcoming;
}

class _HomePageState extends State<HomePage> {
  bool _searchOpen = false;
  bool _searchAllMonths = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String _search = '';
  String _accountFilter = 'all';
  _HomeSnapshot? _snapshot;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  static String _templateKey(QuickTemplate t) =>
      '${t.type.name}|${t.categoryId}|${t.note.trim()}|${t.amount}';

  _HomeSnapshot _resolveSnapshot(AppData data, String month, String today) {
    final prev = _snapshot;
    if (prev != null &&
        identical(prev.data, data) &&
        prev.month == month &&
        prev.today == today) {
      return prev;
    }
    final catMap = {for (final c in data.categories) c.id: c};
    final accMap = {for (final a in data.accounts) a.id: a};
    final balances = balanceMap(data.transactions, data.accounts);
    final monthTx = txInMonth(data.transactions, month);
    final summary = summarize(monthTx);
    final savedKeys = {for (final t in data.templates) _templateKey(t)};
    final quickItems = <_QuickChipItem>[
      for (final t in data.templates) _QuickChipItem(template: t, suggest: false),
      for (final s in suggestTemplates(data.transactions))
        if (!savedKeys.contains(_templateKey(s)))
          _QuickChipItem(template: s, suggest: true),
    ];
    final todaySummary = summarize(
      data.transactions.where((t) => t.date == today).toList(),
    );
    final budget = findBudget(data.budgets, month, 'all');
    final isThisMonth = month == currentMonth();
    final allowance = isThisMonth && budget != null
        ? dailyAllowance(data.transactions, month, budget.amount)
        : null;
    final overStreak = data.settings.overspendAlert && allowance != null
        ? overspendStreak(data.transactions, allowance.todayAllow)
        : null;
    final record = recordStreak(data.transactions);
    final upcoming = upcomingRepayments(data, withinDays: 7, today: today);
    final next = _HomeSnapshot(
      data: data,
      month: month,
      today: today,
      catMap: catMap,
      accMap: accMap,
      balances: balances,
      monthTx: monthTx,
      summary: summary,
      quickItems: quickItems,
      todaySummary: todaySummary,
      allowance: allowance,
      overStreak: overStreak,
      record: record,
      upcoming: upcoming,
    );
    _snapshot = next;
    return next;
  }

  void _handleQuickTap(
    BuildContext context,
    AppStore store,
    _QuickChipItem item,
    List<Account> activeAccounts,
  ) {
    if (!guardWritableStore(context, store)) return;
    final tpl = item.template;
    // 新记账只能使用同类型且未归档的分类
    final activeCats = store.activeCategories(tpl.type);
    final tplCatOk =
        tpl.categoryId.isNotEmpty &&
        activeCats.any((c) => c.id == tpl.categoryId);
    final categoryId = tplCatOk
        ? tpl.categoryId
        : (activeCats.firstOrNull?.id ?? '');
    if (categoryId.isEmpty) {
      showAppToast(context, '请先添加一个可用分类', tone: ToastTone.warn);
      return;
    }
    final tplAccountOk =
        tpl.accountId.isNotEmpty &&
        activeAccounts.any((a) => a.id == tpl.accountId);
    final accountId = tplAccountOk
        ? tpl.accountId
        : (activeAccounts.firstOrNull?.id ?? '');
    if (accountId.isEmpty) {
      showAppToast(context, '请先添加一个账户', tone: ToastTone.warn);
      return;
    }

    widget.onQuickAdd(
      QuickAddInput(
        type: tpl.type,
        amount: tpl.amount,
        categoryId: categoryId,
        accountId: accountId,
        note: tpl.note,
      ),
    );

    if (item.suggest) {
      final exists = store.data.templates.any(
        (t) =>
            t.type == tpl.type &&
            t.categoryId == categoryId &&
            t.note.trim() == tpl.note.trim() &&
            t.amount == tpl.amount,
      );
      if (!exists) {
        store.addTemplate(
          label: tpl.label,
          type: tpl.type,
          amount: tpl.amount,
          categoryId: categoryId,
          accountId: accountId,
          note: tpl.note,
        );
      }
    }

    if (tpl.accountId.isNotEmpty && !tplAccountOk) {
      final fallbackName = activeAccounts.firstOrNull?.name ?? '默认账户';
      showAppToast(
        context,
        '已记入「$fallbackName」（模板原账户已归档）',
        tone: ToastTone.warn,
      );
    } else if (tpl.categoryId.isNotEmpty && !tplCatOk) {
      final fallbackCatName = activeCats.firstOrNull?.name ?? '默认分类';
      showAppToast(
        context,
        '已记入「$fallbackCatName」（模板原分类已归档）',
        tone: ToastTone.warn,
      );
    } else {
      showAppToast(context, '已记录 ${tpl.label}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final store = StoreScope.of(context);
    final data = store.data;
    final nowMonth = currentMonth();
    final today = todayKey();
    final isThisMonth = widget.month == nowMonth;

    final activeAccounts = store.activeAccounts;
    final snap = _resolveSnapshot(data, widget.month, today);
    final catMap = snap.catMap;
    final accMap = snap.accMap;
    final balances = snap.balances;
    final monthTx = snap.monthTx;
    final summary = snap.summary;
    final quickItems = snap.quickItems;
    final todaySummary = snap.todaySummary;
    final allowance = snap.allowance;
    final overStreak = snap.overStreak;
    final record = snap.record;
    final upcoming = snap.upcoming;

    final effectiveAccountFilter =
        _accountFilter == 'all' ||
            activeAccounts.any((a) => a.id == _accountFilter)
        ? _accountFilter
        : 'all';

    final List<LedgerTransaction> searchSource =
        _searchOpen && _searchAllMonths ? data.transactions : monthTx;
    final q = _search.trim().toLowerCase();
    final filtered = sortTx(
      searchSource.where((t) {
        if (effectiveAccountFilter != 'all' &&
            t.accountId != effectiveAccountFilter &&
            t.toAccountId != effectiveAccountFilter) {
          return false;
        }
        if (q.isEmpty) return true;
        final cat = catMap[t.categoryId]?.name ?? '';
        final acc = accMap[t.accountId]?.name ?? '';
        final toAcc = t.toAccountId != null
            ? (accMap[t.toAccountId!]?.name ?? '')
            : '';
        final haystack =
            '${t.note} $cat $acc $toAcc ${centsToInput(t.amount)} ${formatMoney(t.amount)}'
                .toLowerCase();
        return haystack.contains(q);
      }).toList(),
    );

    final groupMap = <String, List<LedgerTransaction>>{};
    for (final t in filtered) {
      groupMap.putIfAbsent(t.date, () => <LedgerTransaction>[]).add(t);
    }
    final groups = groupMap.entries
        .map((e) => (date: e.key, items: e.value, summary: summarize(e.value)))
        .toList();

    final budget = findBudget(data.budgets, widget.month, 'all');
    final usage = budget != null && budget.amount > 0
        ? (summary.expense / budget.amount) * 100
        : 0.0;
    final remaining = budget != null ? budget.amount - summary.expense : 0;
    final progress = monthProgress(widget.month);
    final elapsedDays = math.max(
      1,
      progress.elapsed > 0 ? progress.elapsed : daysInMonth(widget.month),
    );

    final showAllowance =
        isThisMonth && data.settings.budgetReminder && allowance != null;
    final overToday =
        allowance != null && allowance.todaySpent > allowance.todayAllow;
    final greeting = greetingFor();

    final double bottomPad = 108 + MediaQuery.paddingOf(context).bottom;

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverList.list(
            children: [
              // 顶部栏
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
          child: Row(
            children: [
              const BrandMark(size: 28),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      greeting,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 1),
                    InkWell(
                      onTap: widget.onOpenAchievements,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppIcon(
                              'flame',
                              size: 12,
                              color: record.current > 0
                                  ? const Color(0xFFF59E0B)
                                  : colors.text3,
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                record.current > 0
                                    ? '连续记账 ${record.current} 天'
                                    : '还没有开始记账',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.text3,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            AppIcon(
                              'chevron-right',
                              size: 11,
                              color: colors.text3,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Tooltip(
                message: '搜索',
                excludeFromSemantics: true,
                child: Semantics(
                  button: true,
                  label: '搜索',
                  child: Material(
                    color: _searchOpen
                        ? colors.primarySoft
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        setState(() {
                          _searchOpen = !_searchOpen;
                          if (!_searchOpen) {
                            _searchCtrl.clear();
                            _search = '';
                            _searchAllMonths = false;
                          }
                        });
                      },
                      child: SizedBox(
                        width: 36,
                        height: 36,
                        child: Center(
                          child: AppIcon(
                            'search',
                            size: 20,
                            color: _searchOpen ? colors.primary : colors.text2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        if (_searchOpen) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.line),
            ),
            child: Row(
              children: [
                AppIcon('search', size: 17, color: colors.text3),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    onChanged: (v) => setState(() => _search = v),
                    style: TextStyle(color: colors.text, fontSize: 14),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 6),
                      hintText: _searchAllMonths
                          ? '搜全部月份备注、分类、账户或金额'
                          : '搜索备注、分类、账户或金额',
                      hintStyle: TextStyle(color: colors.text3, fontSize: 13.5),
                    ),
                  ),
                ),
                if (_search.isNotEmpty)
                  Tooltip(
                    message: '清空',
                    excludeFromSemantics: true,
                    child: Semantics(
                      button: true,
                      label: '清空',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          _searchCtrl.clear();
                          setState(() => _search = '');
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: AppIcon('close', size: 15, color: colors.text3),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                Tooltip(
                  message: _searchAllMonths
                      ? '当前搜索全部月份，点击切回本月'
                      : '点击搜索全部月份记录',
                  excludeFromSemantics: true,
                  child: Semantics(
                    button: true,
                    toggled: _searchAllMonths,
                    label: _searchAllMonths ? '范围：全部月份' : '范围：仅本月',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () =>
                          setState(() => _searchAllMonths = !_searchAllMonths),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _searchAllMonths
                              ? colors.primarySoft
                              : colors.surface2,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _searchAllMonths
                                ? colors.primary.withValues(alpha: 0.35)
                                : colors.line,
                          ),
                        ),
                        child: Text(
                          _searchAllMonths ? '全部月份' : '仅本月',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _searchAllMonths
                                ? colors.primary
                                : colors.text2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 6),

        // 本月收支渐变主卡
        GradientHeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      isThisMonth
                          ? '本月支出'
                          : '${parseMonth(widget.month).m}月支出',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  MonthSwitcher(
                    month: widget.month,
                    onChange: widget.onMonthChange,
                    onCard: true,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '¥',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.68),
                        fontSize: 19,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      formatMoney(summary.expense),
                      maxLines: 1,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 38,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (budget != null) ...[
                const SizedBox(height: 10),
                AppProgressBar(
                  value: usage,
                  danger: remaining < 0,
                  height: 6,
                  trackColor: Colors.white.withValues(alpha: 0.14),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        '预算 ${yuan(budget.amount, decimals: 0)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.58),
                          fontSize: 11.5,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        remaining < 0
                            ? '已超支 ${yuan(-remaining, decimals: 0)}'
                            : '剩余 ${yuan(remaining, decimals: 0)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: remaining < 0
                              ? const Color(0xFFFDA4AF)
                              : Colors.white.withValues(alpha: 0.78),
                          fontSize: 11.5,
                          fontWeight: remaining < 0
                              ? FontWeight.w600
                              : FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                if (showAllowance) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: overToday
                          ? const Color(0xFFEF4B5F).withValues(alpha: 0.22)
                          : Colors.white.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: overToday
                            ? const Color(0xFFFDA4AF).withValues(alpha: 0.35)
                            : Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  overToday ? '今天已超出' : '今天还能花',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.72),
                                    fontSize: 11.5,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  smartYuan(
                                    overToday
                                        ? allowance.todaySpent -
                                              allowance.todayAllow
                                        : allowance.todayAllow,
                                  ),
                                  style: TextStyle(
                                    color: overToday
                                        ? const Color(0xFFFDA4AF)
                                        : Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '今天已花 ${smartYuan(allowance.todaySpent)}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.62),
                                fontSize: 11,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (overStreak != null && overStreak.streak >= 3) ...[
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              const AppIcon(
                                'flame',
                                size: 13,
                                color: Color(0xFFFCD34D),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  '已连续 ${overStreak.streak} 天超过日均，注意控制开销',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFFDE68A),
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ] else ...[
                const SizedBox(height: 6),
                Text(
                  '${monthLabel(widget.month)} · 共 ${summary.count} 笔记录',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 11.5,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.only(top: 12),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    _HeroMetric(
                      label: '收入',
                      value: '¥${formatMoney(summary.income)}',
                      valueColor: const Color(0xFF6EE7B7),
                    ),
                    _HeroMetric(
                      label: '结余',
                      value: signedYuan(summary.net),
                      valueColor: summary.net < 0
                          ? const Color(0xFFFDA4AF)
                          : Colors.white,
                    ),
                    _HeroMetric(
                      label: '日均支出',
                      value: smartYuan(summary.expense / elapsedDays),
                      valueColor: Colors.white,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // 快捷记账条
        if (quickItems.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < quickItems.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Builder(
                          builder: (context) {
                            final item = quickItems[i];
                            final cat = catMap[item.template.categoryId];
                            return AppChip(
                              label: item.template.label,
                              icon: cat?.icon ?? 'box',
                              dashed: item.suggest,
                              small: true,
                              trailing: Text(smartYuan(item.template.amount)),
                              onTap: () => _handleQuickTap(
                                context,
                                store,
                                item,
                                activeAccounts,
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: '管理快捷记账',
                excludeFromSemantics: true,
                child: Semantics(
                  button: true,
                  label: '管理快捷记账',
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: colors.shadowSm,
                    ),
                    child: Material(
                      color: colors.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: colors.line),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: widget.onManageTemplates,
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: Center(
                            child: AppIcon(
                              'plus-circle',
                              size: 19,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],

        // 今日概览
        if (isThisMonth) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                AppIcon('calendar', size: 13.5, color: colors.text3),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${formatCalendarDate(today)} · 支出 ¥${formatMoney(todaySummary.expense)} · 收入 ¥${formatMoney(todaySummary.income)} · 共 ${todaySummary.count} 笔',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text3,
                      fontSize: 11.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        // 近期还款提醒
        if (isThisMonth && upcoming.isNotEmpty) ...[
          const SizedBox(height: 10),
          _buildRepaymentReminder(context, upcoming),
        ],

        // 账户筛选条
        if (activeAccounts.isNotEmpty) ...[
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                AppChip(
                  label: '全部账户',
                  small: true,
                  active: effectiveAccountFilter == 'all',
                  onTap: () => setState(() => _accountFilter = 'all'),
                ),
                for (final a in activeAccounts) ...[
                  const SizedBox(width: 8),
                  AppChip(
                    label: a.name,
                    icon: accountIcon(a.kind),
                    small: true,
                    active: effectiveAccountFilter == a.id,
                    trailing: Text(
                      formatMoney(balances[a.id] ?? 0, decimals: 0),
                    ),
                    onTap: () => setState(
                      () => _accountFilter = effectiveAccountFilter == a.id
                          ? 'all'
                          : a.id,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),
            ],
          ),
        ),

        // 按日期分组流水
        if (groups.isEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
            sliver: SliverToBoxAdapter(
              child: EmptyState(
                icon: _search.isNotEmpty || effectiveAccountFilter != 'all'
                    ? 'search'
                    : 'receipt',
                title: _search.isNotEmpty || effectiveAccountFilter != 'all'
                    ? '没有找到匹配的记录'
                    : (_searchOpen && _searchAllMonths
                          ? '还没有记账记录'
                          : '这个月还没有账单'),
                hint: _search.isNotEmpty || effectiveAccountFilter != 'all'
                    ? (_searchAllMonths
                          ? '已搜索全部月份，换个关键词或账户试试'
                          : (_searchOpen
                                ? '当前仅搜本月，可点击“全部月份”或换个关键词'
                                : '换个关键词或账户试试'))
                    : '记下第一笔，给这个月留个开头',
                action: _search.isNotEmpty || effectiveAccountFilter != 'all'
                    ? '清除筛选'
                    : '记第一笔',
                onAction: () {
                  if (_search.isNotEmpty || effectiveAccountFilter != 'all') {
                    _searchCtrl.clear();
                    setState(() {
                      _search = '';
                      _accountFilter = 'all';
                      _searchAllMonths = false;
                    });
                  } else {
                    widget.onAdd();
                  }
                },
              ),
            ),
          )
        else ...[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.separated(
              itemCount: groups.length,
              separatorBuilder: (context, index) => const SizedBox(height: 14),
              itemBuilder: (context, gi) => _DayGroupSection(
                date: groups[gi].date,
                items: groups[gi].items,
                summary: groups[gi].summary,
                catMap: catMap,
                accMap: accMap,
                onEdit: widget.onEdit,
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 18, 16, bottomPad),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: Text(
                  '— 共 ${filtered.length} 笔 —',
                  style: TextStyle(color: colors.text3, fontSize: 11.5),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRepaymentReminder(
    BuildContext context,
    List<RepaymentItem> upcoming,
  ) {
    final colors = context.colors;
    final first = upcoming.first;
    final urgent =
        first.status == RepaymentStatus.overdue ||
        first.status == RepaymentStatus.today;
    final timing = switch (first.status) {
      RepaymentStatus.overdue => '已逾期 ${first.daysDiff.abs()} 天',
      RepaymentStatus.today => '今天到期',
      _ => first.daysDiff == 1 ? '明天还款' : '${first.daysDiff} 天后还款',
    };
    final accent = urgent ? colors.expense : colors.primary;

    return Material(
      color: accent.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: widget.onOpenRepaymentCalendar,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              AppIcon(urgent ? 'alert' : 'bell', size: 15, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${first.account.name} $timing · 待还 ${smartYuan(first.remainingAmount)}${upcoming.length > 1 ? ' 等 ${upcoming.length} 笔' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              AppIcon('chevron-right', size: 14, color: colors.text3),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.56),
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: valueColor,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _DayGroupSection extends StatelessWidget {
  const _DayGroupSection({
    required this.date,
    required this.items,
    required this.summary,
    required this.catMap,
    required this.accMap,
    required this.onEdit,
  });

  final String date;
  final List<LedgerTransaction> items;
  final Summary summary;
  final Map<String, LedgerCategory> catMap;
  final Map<String, Account> accMap;
  final ValueChanged<LedgerTransaction> onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  formatDayLabel(date),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.text3,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (summary.expense > 0) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '支 ${formatMoney(summary.expense)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text3,
                      fontSize: 11.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
              if (summary.income > 0) ...[
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    '收 ${formatMoney(summary.income)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.income,
                      fontSize: 11.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) Divider(height: 1, indent: 60, color: colors.line),
                _TxRow(
                  tx: items[i],
                  catMap: catMap,
                  accMap: accMap,
                  onTap: () => onEdit(items[i]),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TxRow extends StatelessWidget {
  const _TxRow({
    required this.tx,
    required this.catMap,
    required this.accMap,
    required this.onTap,
  });

  final LedgerTransaction tx;
  final Map<String, LedgerCategory> catMap;
  final Map<String, Account> accMap;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isTransfer = tx.type == TxType.transfer;
    final isAdjust = tx.type == TxType.adjust;
    final cat = catMap[tx.categoryId];
    final acc = accMap[tx.accountId];

    final iconName = isTransfer
        ? 'transfer'
        : isAdjust
        ? (tx.amount > 0 ? 'plus-circle' : 'minus-circle')
        : (cat?.icon ?? 'box');
    final iconColor = isTransfer || isAdjust
        ? colors.text3
        : parseHexColor(cat?.color ?? '#94a3b8');
    final title = isTransfer
        ? '${acc?.name ?? '未知账户'} → ${accMap[tx.toAccountId ?? '']?.name ?? '未知账户'}'
        : isAdjust
        ? '余额调整'
        : (cat?.name ?? '未分类');
    final accName = acc?.name ?? '未知账户';
    final archivedSuffix = acc?.archived == true ? '（已归档）' : '';
    final sub = isTransfer ? '转账' : '$accName$archivedSuffix';
    final showNote = tx.note.isNotEmpty && !isAdjust;

    final amountText = isTransfer
        ? formatMoney(tx.amount)
        : isAdjust
        ? '${tx.amount > 0 ? '+' : '-'}${formatMoney(tx.amount.abs())}'
        : '${tx.type == TxType.income ? '+' : '-'}${formatMoney(tx.amount)}';
    final amountColor = tx.type == TxType.income
        ? colors.income
        : (isTransfer || isAdjust)
        ? colors.text2
        : colors.text;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: AppIcon(iconName, size: 19, color: iconColor),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.text,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (showNote) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            tx.note,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.text3,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.text3, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 132),
              child: Text(
                amountText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: amountColor,
                  fontSize: tx.amount.abs() >= 100000000 ? 13 : 15,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
