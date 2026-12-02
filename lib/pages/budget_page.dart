/// 预算页（移植自 PWA `src/components/Budget.tsx`）。
///
/// 包含：待入账的周期账单、总预算主卡、周期账单规则、复制上月预算、分类预算，
/// 以及「预算编辑」「周期账单编辑」两个底部弹层。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import '../core/stats.dart';
import '../core/storage.dart';
import '../core/store.dart';
import '../core/utils.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common_ui.dart';

const List<int> _quickAmounts = <int>[500, 1000, 2000, 3000, 5000];

const List<FontFeature> _tabular = <FontFeature>[FontFeature.tabularFigures()];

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

/// 规则描述，例如「每月」「每 2 周」
String _recurrenceLabel(RecurrenceRule rule, int interval) {
  RecurrenceOption? opt;
  for (final o in recurrenceOptions) {
    if (o.value == rule) {
      opt = o;
      break;
    }
  }
  final n = math.max(1, interval);
  return n > 1 ? '每 $n ${opt?.unit ?? '月'}' : (opt?.label ?? '每月');
}

/* ------------------------------------------------------------------ */
/* 页面                                                                 */
/* ------------------------------------------------------------------ */

class BudgetPage extends StatefulWidget {
  const BudgetPage({
    super.key,
    required this.month,
    required this.onMonthChange,
  });

  final String month;
  final ValueChanged<String> onMonthChange;

  @override
  State<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends State<BudgetPage> {
  /* ---------------- 弹层 ---------------- */

  void _openBudgetSheet(String categoryId) {
    final data = StoreScope.of(context).data;
    final month = widget.month;
    final existing = findBudget(data.budgets, month, categoryId);
    String title = '本月总预算';
    if (categoryId != 'all') {
      LedgerCategory? cat;
      for (final c in data.categories) {
        if (c.id == categoryId) {
          cat = c;
          break;
        }
      }
      title = '${cat?.name ?? '分类'}预算';
    }
    showAppSheet<void>(
      context: context,
      title: title,
      subtitle: monthLabel(month),
      builder: (BuildContext _) => _BudgetSheet(
        month: month,
        categoryId: categoryId,
        existing: existing,
      ),
    );
  }

  /// [ruleId] 为 null 表示新建
  void _openRecurringSheet(String? ruleId) {
    RecurringRule? rule;
    if (ruleId != null) {
      for (final r in StoreScope.of(context).data.recurring) {
        if (r.id == ruleId) {
          rule = r;
          break;
        }
      }
    }
    showAppSheet<void>(
      context: context,
      isTall: true,
      title: rule != null ? '编辑周期账单' : '新建周期账单',
      subtitle: rule != null
          ? _recurrenceLabel(rule.rule, rule.interval)
          : '到点自动记账或提醒你确认',
      builder: (BuildContext _) => _RecurringSheet(rule: rule),
    );
  }

  void _copyLastMonth(List<Budget> lastBudgets) {
    final store = StoreScope.of(context);
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    for (final b in lastBudgets) {
      store.setBudget(widget.month, b.categoryId, b.amount);
    }
    showAppToast(context, '已复制上月预算');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final store = StoreScope.of(context);
    final data = store.data;
    final month = widget.month;

    final monthTx = txInMonth(data.transactions, month);
    final summary = summarize(monthTx);

    final overall = findBudget(data.budgets, month, 'all');
    // 一次算出本月各分类支出，供总预算与每个分类预算复用
    final spends = spentByCategory(data.transactions, month);
    final status = overall != null
        ? budgetStatus(data.transactions, month, overall, spends: spends)
        : null;
    final allowance = overall != null
        ? dailyAllowance(data.transactions, month, overall.amount)
        : null;

    final catBudgets = data.budgets
        .where((b) => b.month == month && b.categoryId != 'all')
        .toList();
    final catMap = <String, LedgerCategory>{
      for (final c in data.categories) c.id: c,
    };
    final expenseCats = data.categories
        .where((c) => c.type == MoneyType.expense && !c.archived)
        .toList();
    final budgetedIds = <String>{for (final b in catBudgets) b.categoryId};
    final unbudgeted = expenseCats
        .where((c) => !budgetedIds.contains(c.id))
        .toList();

    final lastMonth = addMonths(month, -1);
    final lastBudgets = data.budgets
        .where((b) => b.month == lastMonth)
        .toList();
    final hasAnyBudget = data.budgets.any((b) => b.month == month);
    final canCopy = !hasAnyBudget && lastBudgets.isNotEmpty;

    final ruleMap = <String, RecurringRule>{
      for (final r in data.recurring) r.id: r,
    };
    // 到期日新的在前，同一天按生成时间新的在前
    final dues = List<RecurringDue>.from(data.recurringDues)
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        if (byDate != 0) return byDate;
        return b.createdAt.compareTo(a.createdAt);
      });

    final recurringSorted =
        <(RecurringRule, LedgerCategory?)>[
          for (final r in data.recurring) (r, catMap[r.categoryId]),
        ]..sort((a, b) {
          if (a.$1.enabled != b.$1.enabled) return a.$1.enabled ? -1 : 1;
          return a.$1.nextDate.compareTo(b.$1.nextDate);
        });

    final pct = status != null ? (status.ratio * 100).round() : 0;

    final footnote = StringBuffer()
      ..write('${monthLabel(month)}共支出 ${yuan(summary.expense, decimals: 0)}');
    if (status != null) {
      footnote.write(
        ' · 剩余预算 ${yuan(math.max(status.remaining, 0), decimals: 0)}',
      );
    }
    if (summary.count == 0) footnote.write(' · 还没有记账');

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
                  '预算',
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
              MonthSwitcher(month: month, onChange: widget.onMonthChange),
            ],
          ),
        ),

        // 待入账的周期账单
        if (dues.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _CardHead(title: '待入账的周期账单', count: dues.length),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '已到期的周期账单，确认后计入账本',
                    style: _ts(
                      colors,
                      size: 11.5,
                      color: colors.text3,
                      height: 1.5,
                    ),
                  ),
                ),
                for (var i = 0; i < dues.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: colors.line),
                  _DueRow(
                    due: dues[i],
                    rule: ruleMap[dues[i].ruleId],
                    cat: catMap[ruleMap[dues[i].ruleId]?.categoryId],
                    onSkip: () {
                      if (store.corrupted) {
                        showAppToast(
                          context,
                          '数据文件损坏，当前为只读保护模式',
                          tone: ToastTone.warn,
                        );
                        return;
                      }
                      store.resolveRecurringDue(dues[i].id, post: false);
                      showAppToast(context, '已跳过这次');
                    },
                    onPost: () {
                      if (store.corrupted) {
                        showAppToast(
                          context,
                          '数据文件损坏，当前为只读保护模式',
                          tone: ToastTone.warn,
                        );
                        return;
                      }
                      final rule = ruleMap[dues[i].ruleId];
                      store.resolveRecurringDue(dues[i].id, post: true);
                      showAppToast(
                        context,
                        rule != null ? '已入账' : '关联周期规则已删除，已移除待处理项',
                        tone: rule != null ? ToastTone.ok : ToastTone.warn,
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],

        // 总预算
        const SizedBox(height: 14),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _CardHead(
                title: '总预算',
                action: _TextBtn(
                  label: overall != null ? '编辑' : '设置',
                  onTap: () => _openBudgetSheet('all'),
                ),
              ),
              const SizedBox(height: 10),
              if (overall != null && status != null) ...<Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '已支出',
                            style: _ts(colors, size: 11.5, color: colors.text3),
                          ),
                          const SizedBox(height: 3),
                          _NumText(
                            text: yuan(status.spent),
                            alignment: Alignment.centerLeft,
                            style: _ts(
                              colors,
                              size: 26,
                              weight: FontWeight.w700,
                              letterSpacing: -0.52,
                              tabular: true,
                              color: status.over ? colors.danger : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            status.over ? '已超支' : '剩余可用',
                            style: _ts(colors, size: 11.5, color: colors.text3),
                          ),
                          const SizedBox(height: 3),
                          _NumText(
                            text: yuan(status.remaining.abs()),
                            style: _ts(
                              colors,
                              size: 26,
                              weight: FontWeight.w700,
                              letterSpacing: -0.52,
                              tabular: true,
                              color: status.over ? colors.danger : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AppProgressBar(value: status.ratio * 100, danger: status.over),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 6,
                  runSpacing: 4,
                  children: <Widget>[
                    Text(
                      '预算 ${yuan(status.budget, decimals: 0)} · 已用 $pct%',
                      style: _ts(
                        colors,
                        size: 11.5,
                        color: colors.text3,
                        tabular: true,
                      ),
                    ),
                    Text(
                      status.daysLeft > 0
                          ? (allowance != null
                                ? '剩 ${status.daysLeft} 天 · 日均可用 ${smartYuan(allowance.todayAllow)}'
                                : '剩 ${status.daysLeft} 天')
                          : '本月已结束',
                      style: _ts(
                        colors,
                        size: 11.5,
                        color: colors.text3,
                        tabular: true,
                      ),
                    ),
                  ],
                ),
                if (status.over)
                  _Banner(
                    icon: 'alert',
                    color: colors.danger,
                    background: colors.danger.withValues(alpha: 0.12),
                    text: '本月已超支 ${yuan(-status.remaining)}，接下来的开销记得悠着点',
                  )
                else if (status.ratio >= 0.9)
                  _Banner(
                    icon: 'alert',
                    color: colors.warn,
                    background: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                    text: '预算快用完了，只剩 ${yuan(status.remaining)} 可用',
                  ),
              ] else
                EmptyState(
                  icon: 'target',
                  title: '还没有设置本月预算',
                  hint: '定个目标，花钱更有数',
                  action: '设置总预算',
                  onAction: () => _openBudgetSheet('all'),
                ),
            ],
          ),
        ),

        // 周期账单
        const SizedBox(height: 14),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _CardHead(
                title: '周期账单',
                count: data.recurring.length,
                action: _TextBtn(
                  icon: 'plus',
                  label: '添加',
                  onTap: () => _openRecurringSheet(null),
                ),
              ),
              const SizedBox(height: 8),
              if (recurringSorted.isEmpty)
                EmptyState(
                  icon: 'repeat',
                  title: '还没有周期账单，房租、订阅、工资都可以自动记',
                  action: '添加周期账单',
                  onAction: () => _openRecurringSheet(null),
                )
              else
                for (var i = 0; i < recurringSorted.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: colors.line),
                  _RecurringRow(
                    rule: recurringSorted[i].$1,
                    cat: recurringSorted[i].$2,
                    onTap: () => _openRecurringSheet(recurringSorted[i].$1.id),
                  ),
                ],
            ],
          ),
        ),

        // 复制上月预算
        if (canCopy) ...<Widget>[
          const SizedBox(height: 14),
          AppButton(
            icon: 'restore',
            label: '复制上月预算（${lastBudgets.length} 项）',
            variant: AppButtonVariant.soft,
            block: true,
            onPressed: () => _copyLastMonth(lastBudgets),
          ),
        ],

        // 分类预算
        _SectionHead(title: '分类预算', hint: '${catBudgets.length} 项'),
        if (catBudgets.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
            child: Text(
              '给容易超支的分类单独设个额度，比如餐饮、购物。',
              style: _ts(colors, size: 12.5, color: colors.text3, height: 1.6),
            ),
          )
        else
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < catBudgets.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: colors.line),
                  _BudgetRow(
                    budget: catBudgets[i],
                    status: budgetStatus(
                      data.transactions,
                      month,
                      catBudgets[i],
                      spends: spends,
                    ),
                    cat: catMap[catBudgets[i].categoryId],
                    onTap: () => _openBudgetSheet(catBudgets[i].categoryId),
                  ),
                ],
              ],
            ),
          ),

        // 添加分类预算
        if (unbudgeted.isNotEmpty) ...<Widget>[
          _SectionHead(title: '添加分类预算'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final c in unbudgeted)
                AppChip(
                  label: c.name,
                  icon: c.icon,
                  dashed: true,
                  onTap: () => _openBudgetSheet(c.id),
                ),
            ],
          ),
        ],

        Padding(
          padding: const EdgeInsets.fromLTRB(12, 22, 12, 0),
          child: Text(
            footnote.toString(),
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

class _CardHead extends StatelessWidget {
  const _CardHead({required this.title, this.count, this.action});

  final String title;
  final int? count;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: <Widget>[
        Expanded(
          child: Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ts(
                    colors,
                    size: 15,
                    weight: FontWeight.w600,
                    letterSpacing: -0.15,
                    height: 1.35,
                  ),
                ),
              ),
              if (count != null) ...<Widget>[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '$count',
                    maxLines: 1,
                    style: _ts(
                      colors,
                      size: 11,
                      color: colors.text3,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (action != null) ...<Widget>[const SizedBox(width: 10), action!],
      ],
    );
  }
}

/// `.text-btn`：主色小字按钮
class _TextBtn extends StatelessWidget {
  const _TextBtn({required this.label, required this.onTap, this.icon});

  final String label;
  final String? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              AppIcon(icon!, size: 14, color: colors.primary),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _ts(
                  colors,
                  size: 12.5,
                  weight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `.section-head`
class _SectionHead extends StatelessWidget {
  const _SectionHead({required this.title, this.hint});

  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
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
    );
  }
}

/// 分类色底的圆角图标块（`.due-row__icon` / `.recurring-row__icon` …）
class _IconBox extends StatelessWidget {
  const _IconBox({required this.icon, required this.color, this.size = 38});

  final String icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(child: AppIcon(icon, size: 18, color: color)),
    );
  }
}

/// 数字文本：放不下时整体等比缩小而不是截断（金额在 360px 宽的屏幕上也不会溢出）
class _NumText extends StatelessWidget {
  const _NumText({
    required this.text,
    required this.style,
    this.maxWidth = 140,
    this.alignment = Alignment.centerRight,
  });

  final String text;
  final TextStyle style;
  final double maxWidth;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: Text(text, maxLines: 1, style: style),
      ),
    );
  }
}

/// `.banner`
class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.color,
    required this.background,
    required this.text,
  });

  final String icon;
  final Color color;
  final Color background;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          AppIcon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: _ts(context.colors, size: 12, color: color, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

/// `.link-danger`：弹层底部的红色文字链接
class _LinkDanger extends StatelessWidget {
  const _LinkDanger({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AppIcon('trash', size: 16, color: colors.danger),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ts(
                    colors,
                    size: 12.5,
                    weight: FontWeight.w500,
                    color: colors.danger,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 待入账的周期账单行（`.due-row`）
class _DueRow extends StatelessWidget {
  const _DueRow({
    required this.due,
    required this.rule,
    required this.cat,
    required this.onSkip,
    required this.onPost,
  });

  final RecurringDue due;
  final RecurringRule? rule;
  final LedgerCategory? cat;
  final VoidCallback onSkip;
  final VoidCallback onPost;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final catColor = parseHexColor(cat?.color ?? '#94a3b8');
    final r = rule;
    final String title = r == null
        ? (cat?.name ?? '周期账单')
        : (r.name.isNotEmpty
              ? r.name
              : (r.note.isNotEmpty ? r.note : (cat?.name ?? '周期账单')));
    final bool isIncome = r?.type == MoneyType.income;
    final catIcon = cat?.icon ?? 'repeat';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: <Widget>[
          _IconBox(icon: catIcon, color: catColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ts(colors, size: 14, weight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  formatDayLabel(due.date),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ts(colors, size: 11.5, color: colors.text3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _NumText(
                  text: r != null
                      ? signedYuan(isIncome ? r.amount : -r.amount)
                      : '--',
                  maxWidth: 110,
                  style: _ts(
                    colors,
                    size: 14.5,
                    weight: FontWeight.w600,
                    tabular: true,
                    color: isIncome ? colors.income : null,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    AppButton(
                      label: '跳过',
                      variant: AppButtonVariant.ghost,
                      small: true,
                      onPressed: onSkip,
                    ),
                    const SizedBox(width: 6),
                    AppButton(label: '入账', small: true, onPressed: onPost),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 周期账单规则行（`.recurring-row`），整行点击进入编辑
class _RecurringRow extends StatelessWidget {
  const _RecurringRow({
    required this.rule,
    required this.cat,
    required this.onTap,
  });

  final RecurringRule rule;
  final LedgerCategory? cat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final store = StoreScope.of(context);
    final cat = this.cat;
    final catColor = parseHexColor(cat?.color ?? '#94a3b8');
    final name = rule.name.isNotEmpty
        ? rule.name
        : (rule.note.isNotEmpty ? rule.note : (cat?.name ?? '周期账单'));
    final isIncome = rule.type == MoneyType.income;
    final sub = StringBuffer(_recurrenceLabel(rule.rule, rule.interval));
    if (rule.name.isNotEmpty && rule.note.isNotEmpty) {
      sub.write(' · ${rule.note}');
    }
    sub.write(' · 下次 ${formatDayLabel(rule.nextDate)}');
    if (cat != null) sub.write(' · ${cat.name}');
    final endDate = rule.endDate;
    if (endDate != null && endDate.isNotEmpty) sub.write(' · 至 $endDate');

    return Opacity(
      opacity: rule.enabled ? 1 : 0.55,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
          child: Row(
            children: <Widget>[
              _IconBox(icon: cat?.icon ?? 'repeat', color: catColor),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _ts(
                              colors,
                              size: 14,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _NumText(
                          text: signedYuan(
                            isIncome ? rule.amount : -rule.amount,
                          ),
                          maxWidth: 92,
                          style: _ts(
                            colors,
                            size: 13.5,
                            weight: FontWeight.w600,
                            tabular: true,
                            color: isIncome ? colors.income : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        AppTag(
                          text: rule.auto ? '自动' : '需确认',
                          color: rule.auto ? colors.primary : null,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            sub.toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _ts(colors, size: 11.5, color: colors.text3),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _SmallToggle(
                    value: rule.auto,
                    semanticLabel: '$name 到期自动记账',
                    onChanged: (auto) {
                      if (store.corrupted) {
                        showAppToast(
                          context,
                          '数据文件损坏，当前为只读保护模式',
                          tone: ToastTone.warn,
                        );
                        return;
                      }
                      store.updateRecurring(rule.id, auto: auto);
                    },
                  ),
                  const SizedBox(height: 8),
                  _SmallToggle(
                    value: rule.enabled,
                    semanticLabel: '$name 启用',
                    onChanged: (enabled) {
                      if (store.corrupted) {
                        showAppToast(
                          context,
                          '数据文件损坏，当前为只读保护模式',
                          tone: ToastTone.warn,
                        );
                        return;
                      }
                      store.updateRecurring(rule.id, enabled: enabled);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `.recurring-row__toggles .switch { transform: scale(0.84) }`
class _SmallToggle extends StatelessWidget {
  const _SmallToggle({
    required this.value,
    required this.semanticLabel,
    required this.onChanged,
  });

  final bool value;
  final String semanticLabel;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 36,
      height: 22,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: AppToggle(
          value: value,
          semanticLabel: semanticLabel,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// 分类预算行（`.budget-row`）
class _BudgetRow extends StatelessWidget {
  const _BudgetRow({
    required this.budget,
    required this.status,
    required this.cat,
    required this.onTap,
  });

  final Budget budget;
  final BudgetStatus status;
  final LedgerCategory? cat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final catColor = parseHexColor(cat?.color ?? '#94a3b8');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: <Widget>[
            _IconBox(icon: cat?.icon ?? 'box', color: catColor, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                cat?.name ?? '未知分类',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _ts(
                                  colors,
                                  size: 13.5,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (status.over) ...<Widget>[
                              const SizedBox(width: 6),
                              AppTag(text: '超支', color: colors.danger),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _NumText(
                        text:
                            '${yuan(status.spent, decimals: 0)} / ${yuan(status.budget, decimals: 0)}',
                        maxWidth: 130,
                        style: _ts(
                          colors,
                          size: 12,
                          color: status.over ? colors.danger : colors.text3,
                          tabular: true,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  AppProgressBar(
                    value: status.ratio * 100,
                    danger: status.over,
                    color: catColor,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 预算编辑弹层                                                         */
/* ------------------------------------------------------------------ */

class _BudgetSheet extends StatefulWidget {
  const _BudgetSheet({
    required this.month,
    required this.categoryId,
    required this.existing,
  });

  final String month;
  final String categoryId;
  final Budget? existing;

  @override
  State<_BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<_BudgetSheet> {
  final TextEditingController _amountCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) _amountCtrl.text = centsToInput(existing.amount);
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  void _save(AppStore store) {
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final cents = parseAmountText(_amountCtrl.text);
    if (cents <= 0) {
      showAppToast(context, '请输入预算金额');
      return;
    }
    store.setBudget(widget.month, widget.categoryId, cents);
    showAppToast(context, '预算已保存');
    Navigator.of(context).pop();
  }

  void _remove(AppStore store) {
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final existing = findBudget(
      store.data.budgets,
      widget.month,
      widget.categoryId,
    );
    if (existing == null) return;
    store.removeBudget(existing.id);
    showAppToast(context, '预算已删除');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final store = StoreScope.of(context);
    final data = store.data;
    final existing = findBudget(data.budgets, widget.month, widget.categoryId);
    final isCategory = widget.categoryId != 'all';
    final spent = isCategory
        ? spentFromMap(
            spentByCategory(data.transactions, widget.month),
            widget.categoryId,
          )
        : 0;

    return _sheetBody(
      context: context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AmountField(controller: _amountCtrl, autofocus: true),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final v in _quickAmounts)
                AppChip(
                  label: '¥$v',
                  small: true,
                  onTap: () {
                    final text = '$v';
                    _amountCtrl.value = TextEditingValue(
                      text: text,
                      selection: TextSelection.collapsed(offset: text.length),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppButton(
            label: '保存预算',
            block: true,
            tall: true,
            onPressed: () => _save(store),
          ),
          if (existing != null) ...<Widget>[
            const SizedBox(height: 14),
            _LinkDanger(label: '删除该预算', onTap: () => _remove(store)),
          ],
          if (isCategory) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              '该分类本月已支出 ${yuan(spent, decimals: 0)}',
              textAlign: TextAlign.center,
              style: _ts(
                colors,
                size: 11.5,
                color: colors.text3,
                height: 1.6,
              ),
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

/* ------------------------------------------------------------------ */
/* 周期账单编辑弹层                                                      */
/* ------------------------------------------------------------------ */

class _RecurringSheet extends StatefulWidget {
  const _RecurringSheet({this.rule});

  final RecurringRule? rule;

  @override
  State<_RecurringSheet> createState() => _RecurringSheetState();
}

class _RecurringSheetState extends State<_RecurringSheet> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _intervalCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();
  final FocusNode _intervalFocus = FocusNode();

  late MoneyType _type;
  late String _categoryId;
  late String _accountId;
  late RecurrenceRule _rule;
  late String _nextDate;
  String? _endDate;
  late bool _auto;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _intervalFocus.addListener(_onIntervalFocusChange);
  }

  void _onIntervalFocusChange() {
    if (!_intervalFocus.hasFocus) _normalizeInterval();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final store = StoreScope.of(context);
    final rule = widget.rule;
    if (rule != null) {
      _nameCtrl.text = rule.name;
      _amountCtrl.text = centsToInput(rule.amount);
      _intervalCtrl.text = '${math.max(1, rule.interval)}';
      _noteCtrl.text = rule.note;
      _type = rule.type;
      _categoryId = rule.categoryId;
      _accountId = rule.accountId;
      _rule = rule.rule;
      _nextDate = rule.nextDate;
      _endDate = rule.endDate;
      _auto = rule.auto;
    } else {
      final firstCat = store.data.categories
          .where((c) => c.type == MoneyType.expense && !c.archived)
          .firstOrNull;
      _type = MoneyType.expense;
      _categoryId = firstCat?.id ?? '';
      _accountId = store.activeAccounts.firstOrNull?.id ?? '';
      _rule = RecurrenceRule.monthly;
      _intervalCtrl.text = '1';
      _nextDate = todayKey();
      _auto = false;
    }
  }

  @override
  void dispose() {
    _intervalFocus.removeListener(_onIntervalFocusChange);
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _intervalCtrl.dispose();
    _noteCtrl.dispose();
    _intervalFocus.dispose();
    super.dispose();
  }

  void _setType(MoneyType type) {
    if (type == _type) return;
    final list = StoreScope.of(context).data.categories
        .where((c) => c.type == type && !c.archived)
        .toList();
    final editing = widget.rule;
    setState(() {
      _type = type;
      final matchesOrigin =
          editing != null &&
          editing.type == type &&
          _categoryId == editing.categoryId;
      final stillValid =
          matchesOrigin || list.any((c) => c.id == _categoryId);
      if (!stillValid) _categoryId = list.firstOrNull?.id ?? '';
    });
  }

  void _normalizeInterval() {
    final n = int.tryParse(_intervalCtrl.text.trim()) ?? 0;
    final normalized = math.max(1, n);
    if (_intervalCtrl.text != '$normalized') _intervalCtrl.text = '$normalized';
  }

  DateTime _parseDateOrNow(String raw) {
    final parts = raw.split('-');
    if (parts.length == 3) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final d = int.tryParse(parts[2]);
      if (y != null && m != null && d != null) {
        return DateTime(y, m, d);
      }
    }
    return DateTime.now();
  }

  Future<String?> _pickDate({
    required String initial,
    required DateTime first,
    required DateTime last,
  }) async {
    var start = _parseDateOrNow(initial);
    var minDate = first;
    var maxDate = last;
    if (maxDate.isBefore(minDate)) maxDate = minDate;
    if (start.isBefore(minDate)) start = minDate;
    if (start.isAfter(maxDate)) start = maxDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: minDate,
      lastDate: maxDate,
      locale: const Locale('zh', 'CN'),
    );
    if (picked == null || !mounted) return null;
    return todayKey(picked);
  }

  Future<void> _pickNextDate() async {
    final startYear = _parseDateOrNow(_nextDate).year;
    final picked = await _pickDate(
      initial: _nextDate,
      first: DateTime(math.min(2000, startYear - 1)),
      last: DateTime(math.max(2100, startYear + 1)),
    );
    if (picked == null || !mounted) return;
    setState(() => _nextDate = picked);
  }

  Future<void> _pickEndDate() async {
    final next = _nextDate;
    final first = _parseDateOrNow(next);
    final initial = _endDate ?? next;
    final initYear = _parseDateOrNow(initial).year;
    final maxYear = math.max(2100, math.max(first.year, initYear) + 1);
    final picked = await _pickDate(
      initial: initial,
      first: first,
      last: DateTime(maxYear, 12, 31),
    );
    if (picked == null || !mounted) return;
    setState(() => _endDate = picked);
  }

  void _save(AppStore store) {
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final cents = parseAmountText(_amountCtrl.text);
    if (cents <= 0) {
      showAppToast(context, '请输入金额');
      return;
    }
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      showAppToast(context, '给这条周期账单起个名字');
      return;
    }
    if (_categoryId.isEmpty) {
      showAppToast(context, '请选择分类');
      return;
    }
    if (_accountId.isEmpty) {
      showAppToast(context, '请选择账户');
      return;
    }
    if (_nextDate.isEmpty) {
      showAppToast(context, '请选择下次日期');
      return;
    }
    final endDate = (_endDate != null && _endDate!.isNotEmpty)
        ? _endDate
        : null;
    if (endDate != null && endDate.compareTo(_nextDate) < 0) {
      showAppToast(context, '结束日期不能早于下次日期');
      return;
    }
    final interval = math.max(1, int.tryParse(_intervalCtrl.text.trim()) ?? 1);
    final note = _noteCtrl.text.trim();
    final editing = widget.rule;
    // 记下用户选择的「每月几号」，避免 2 月被压到 28 号后永久偏移；
    // 编辑时如果未改动下次日期，保留原有的锚定日（如 31 号）。
    final anchorDay =
        (editing != null &&
            _nextDate == editing.nextDate &&
            editing.anchorDay != null)
        ? editing.anchorDay
        : int.tryParse(_nextDate.substring(8, 10));
    if (editing != null) {
      store.updateRecurring(
        editing.id,
        name: name,
        type: _type,
        amount: cents,
        categoryId: _categoryId,
        accountId: _accountId,
        note: note,
        rule: _rule,
        interval: interval,
        nextDate: _nextDate,
        anchorDay: anchorDay,
        endDate: endDate,
        auto: _auto,
      );
      showAppToast(context, '周期账单已更新');
    } else {
      store.addRecurring(
        name: name,
        type: _type,
        amount: cents,
        categoryId: _categoryId,
        accountId: _accountId,
        note: note,
        rule: _rule,
        interval: interval,
        nextDate: _nextDate,
        anchorDay: anchorDay,
        endDate: endDate,
        auto: _auto,
      );
      showAppToast(context, '周期账单已添加');
    }
    Navigator.of(context).pop();
  }

  Future<void> _remove(AppStore store) async {
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final rule = widget.rule;
    if (rule == null) return;
    final label = rule.name.isNotEmpty
        ? rule.name
        : (rule.note.isNotEmpty ? rule.note : '周期账单');
    final ok = await showAppConfirm(
      context,
      title: '删除这条周期账单？',
      message: '「$label」将不再自动生成账单，已入账的记录保留。',
      confirmText: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    store.deleteRecurring(rule.id);
    showAppToast(context, '周期账单已删除');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final store = StoreScope.of(context);
    final data = store.data;
    final editing = widget.rule;

    final catMap = <String, LedgerCategory>{
      for (final c in data.categories) c.id: c,
    };
    final accMap = <String, Account>{for (final a in data.accounts) a.id: a};
    final draftCats = data.categories
        .where((c) => c.type == _type && !c.archived)
        .toList();
    // 编辑时规则原本引用的已归档分类要保留在选项里，不能静默改写
    if (editing != null && !draftCats.any((c) => c.id == editing.categoryId)) {
      final origin = catMap[editing.categoryId];
      if (origin != null && origin.type == _type) draftCats.add(origin);
    }
    final accountChoices = <Account>[...store.activeAccounts];
    if (editing != null &&
        !accountChoices.any((a) => a.id == editing.accountId)) {
      final origin = accMap[editing.accountId];
      if (origin != null) accountChoices.add(origin);
    }

    RecurrenceOption? opt;
    for (final o in recurrenceOptions) {
      if (o.value == _rule) {
        opt = o;
        break;
      }
    }
    final unit = opt?.unit ?? '月';

    return AnimatedPadding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _Field(
                    label: '名称',
                    child: TextField(
                      controller: _nameCtrl,
                      maxLength: 30,
                      textInputAction: TextInputAction.next,
                      style: _ts(colors, size: 15),
                      decoration: const InputDecoration(
                        hintText: '例如：房租、视频会员、工资',
                      ),
                    ),
                  ),
                  _Field(
                    label: '类型',
                    child: SegmentedControl<MoneyType>(
                      value: _type,
                      options: const <SegmentOption<MoneyType>>[
                        SegmentOption(value: MoneyType.expense, label: '支出'),
                        SegmentOption(value: MoneyType.income, label: '收入'),
                      ],
                      onChange: _setType,
                    ),
                  ),
                  _Field(
                    label: '金额',
                    child: AmountField(
                      controller: _amountCtrl,
                      autofocus: editing == null,
                    ),
                  ),
                  _Field(
                    label: '分类',
                    child: draftCats.isEmpty
                        ? Text(
                            '这个类型下还没有可用分类',
                            style: _ts(
                              colors,
                              size: 11.5,
                              color: colors.text3,
                              height: 1.55,
                            ),
                          )
                        : Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: <Widget>[
                              for (final c in draftCats)
                                AppChip(
                                  label: c.archived ? '${c.name}（已归档）' : c.name,
                                  icon: c.icon,
                                  active: _categoryId == c.id,
                                  muted: c.archived,
                                  onTap: () =>
                                      setState(() => _categoryId = c.id),
                                ),
                            ],
                          ),
                  ),
                  _Field(
                    label: '账户',
                    child: accountChoices.isEmpty
                        ? Text(
                            '先去「我的」里添加一个账户',
                            style: _ts(
                              colors,
                              size: 11.5,
                              color: colors.text3,
                              height: 1.55,
                            ),
                          )
                        : Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: <Widget>[
                              for (final a in accountChoices)
                                AppChip(
                                  label: a.archived ? '${a.name}（已归档）' : a.name,
                                  active: _accountId == a.id,
                                  muted: a.archived,
                                  onTap: () =>
                                      setState(() => _accountId = a.id),
                                ),
                            ],
                          ),
                  ),
                  _Field(
                    label: '频率',
                    child: SegmentedControl<RecurrenceRule>(
                      value: _rule,
                      options: const <SegmentOption<RecurrenceRule>>[
                        SegmentOption(value: RecurrenceRule.daily, label: '每天'),
                        SegmentOption(
                          value: RecurrenceRule.weekly,
                          label: '每周',
                        ),
                        SegmentOption(
                          value: RecurrenceRule.monthly,
                          label: '每月',
                        ),
                        SegmentOption(
                          value: RecurrenceRule.yearly,
                          label: '每年',
                        ),
                      ],
                      onChange: (rule) => setState(() => _rule = rule),
                    ),
                  ),
                  _Field(
                    label: '每 N $unit',
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: 140,
                        child: Semantics(
                          textField: true,
                          label: '周期账单的间隔周期数',
                          child: TextField(
                            controller: _intervalCtrl,
                            focusNode: _intervalFocus,
                            keyboardType: TextInputType.number,
                            inputFormatters: <TextInputFormatter>[
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            maxLength: 2,
                            textAlign: TextAlign.center,
                            style: _ts(colors, size: 15, tabular: true),
                            decoration: const InputDecoration(hintText: '1'),
                          ),
                        ),
                      ),
                    ),
                  ),
                  _Field(
                    label: '下次日期',
                    child: _DateField(value: _nextDate, onTap: _pickNextDate),
                  ),
                  _Field(
                    label: '结束日期（可选）',
                    hint: '留空表示长期有效',
                    child: _DateField(
                      value: _endDate ?? '',
                      onTap: _pickEndDate,
                      onClear: _endDate == null
                          ? null
                          : () => setState(() => _endDate = null),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surface2,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '是否自动记账',
                                  style: _ts(
                                    colors,
                                    size: 12,
                                    weight: FontWeight.w600,
                                    color: colors.text3,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '关闭时到期会提醒你确认',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: _ts(
                                    colors,
                                    size: 11.5,
                                    color: colors.text3,
                                    height: 1.55,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          AppToggle(
                            value: _auto,
                            semanticLabel: '到期自动记账',
                            onChanged: (auto) => setState(() => _auto = auto),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _Field(
                    label: '备注',
                    child: TextField(
                      controller: _noteCtrl,
                      maxLength: 40,
                      textInputAction: TextInputAction.done,
                      style: _ts(colors, size: 15),
                      decoration: const InputDecoration(hintText: '选填，会写进账单备注'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(top: BorderSide(color: colors.line)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppButton(
                  label: editing != null ? '保存修改' : '添加周期账单',
                  block: true,
                  tall: true,
                  onPressed: () => _save(store),
                ),
                if (editing != null) ...<Widget>[
                  const SizedBox(height: 12),
                  _LinkDanger(label: '删除该周期账单', onTap: () => _remove(store)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// `.field`：标签 + 控件 + 可选提示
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

/// 日期选择行（`input[type=date]` 的等价物）
class _DateField extends StatelessWidget {
  const _DateField({required this.value, required this.onTap, this.onClear});

  final String value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final RoundedRectangleBorder shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: colors.line),
    );
    return Material(
      color: colors.surface2,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        focusColor: colors.primary.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.only(left: 12, top: 11, bottom: 11),
          child: Row(
            children: <Widget>[
              AppIcon('calendar', size: 16, color: colors.text3),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value.isEmpty ? '选择日期' : value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ts(
                    colors,
                    size: 15,
                    tabular: true,
                    color: value.isEmpty ? colors.text3 : null,
                  ),
                ),
              ),
              if (onClear != null)
                Tooltip(
                  message: '清除',
                  child: InkWell(
                    onTap: onClear,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: AppIcon('close', size: 16, color: colors.text3),
                    ),
                  ),
                ),
              const SizedBox(width: 10),
            ],
          ),
        ),
      ),
    );
  }
}
