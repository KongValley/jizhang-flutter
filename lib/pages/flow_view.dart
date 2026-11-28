/// 统计页的「收支」视图（对齐 PWA `src/components/FlowView.tsx`）。
///
/// 这个视图涉及十余次全表扫描（分类占比、时段对比、热力图、固定支出、年度总结），
/// 因此单独成组件，只在用户真正切到「收支」时才计算，
/// 不会在打开「资产负债」或「还款」时白算一遍。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/stats.dart';
import '../core/store.dart';
import '../core/utils.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/charts.dart';
import '../widgets/common_ui.dart';

const List<String> _weekHead = <String>['一', '二', '三', '四', '五', '六', '日'];
const List<FontFeature> _tabular = <FontFeature>[
  FontFeature.tabularFigures(),
];

/// 四舍五入的整数除法（金额都是非负整数「分」）
int _roundDiv(int value, int divisor) {
  if (divisor <= 0) return 0;
  return (2 * value + divisor) ~/ (2 * divisor);
}

/// 百分比（四舍五入到整数）
int _roundPct(int part, int whole) =>
    whole <= 0 ? 0 : _roundDiv(part * 100, whole);

class FlowView extends StatefulWidget {
  const FlowView({super.key, required this.month, required this.onOpenRecap});

  final String month;

  /// 打开这个月的月度小结
  final VoidCallback onOpenRecap;

  @override
  State<FlowView> createState() => _FlowViewState();
}

class _FlowViewState extends State<FlowView> {
  MoneyType _type = MoneyType.expense;
  String? _selectedCategory;

  @override
  void didUpdateWidget(covariant FlowView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.month != widget.month && _selectedCategory != null) {
      _selectedCategory = null;
    }
  }

  void _setType(MoneyType next) {
    if (next == _type) return;
    setState(() {
      _type = next;
      _selectedCategory = null;
    });
  }

  void _toggleTrend(String id) {
    setState(() {
      _selectedCategory = _selectedCategory == id ? null : id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final AppData data = StoreScope.of(context).data;
    final String month = widget.month;
    final MoneyType type = _type;
    final String typeLabel = type == MoneyType.expense ? '支出' : '收入';

    final List<LedgerTransaction> monthTx = txInMonth(
      data.transactions,
      month,
    );
    final Summary summary = summarize(monthTx);
    final List<BreakdownItem> items = breakdown(
      monthTx,
      data.categories,
      type,
    );
    final List<BreakdownItem> displayItems = topWithRest(items, 6);
    final List<TrendPoint> trendData = trend(data.transactions, month, 6);
    final List<PeriodCompare> comparisons = periodComparison(
      data.transactions,
    );
    final HeatmapData heatmap = expenseHeatmap(data.transactions, month);
    final FixedExpenseResult fixed = fixedExpenses(
      data.transactions,
      data.categories,
      month,
      months: 6,
    );
    final AnnualSummary annual = annualSummary(
      data.transactions,
      data.categories,
      month,
    );

    final int total = type == MoneyType.expense
        ? summary.expense
        : summary.income;
    final int count = items.fold(0, (int s, BreakdownItem i) => s + i.count);
    final int avg = _roundDiv(total, count);
    final ({int elapsed, int total, int left}) progress = monthProgress(month);
    final int elapsedDays = progress.elapsed > 0
        ? progress.elapsed
        : progress.total;
    final int daily = _roundDiv(total, math.max(1, elapsedDays));

    final String prevMonth = addMonths(month, -1);
    final Summary prev = summarize(txInMonth(data.transactions, prevMonth));
    final int prevValue = type == MoneyType.expense
        ? prev.expense
        : prev.income;
    final int diff = total - prevValue;

    LedgerTransaction? biggest;
    for (final LedgerTransaction t in monthTx) {
      if (t.type != type.toTxType) continue;
      if (biggest == null || t.amount > biggest.amount) biggest = t;
    }
    final Map<String, LedgerCategory> catMap = {
      for (final LedgerCategory c in data.categories) c.id: c,
    };
    final LedgerCategory? biggestCat = biggest == null
        ? null
        : catMap[biggest.categoryId];
    final String biggestName = biggest == null
        ? ''
        : (biggestCat?.name ?? '未分类');

    final String? selectedId = _selectedCategory;
    final LedgerCategory? selected = selectedId != null &&
            selectedId != '__rest__'
        ? catMap[selectedId]
        : null;
    final List<CategoryTrendPoint> selectedTrend = selected == null
        ? const <CategoryTrendPoint>[]
        : categoryTrend(data.transactions, selected.id, month, 6, type: type);

    final String today = todayKey();
    final List<FixedItem> fixedItems = fixed.items.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // 月度小结入口
        if (summary.count > 0)
          _RecapBanner(
            title: '${monthLabel(month)}小结',
            subtitle:
                '${summary.count} 笔记录 · ${summary.net >= 0 ? '结余 ${yuan(summary.net, decimals: 0)}' : '超支 ${yuan(-summary.net, decimals: 0)}'}',
            onTap: widget.onOpenRecap,
          ),

        // 分类占比
        AppCard(
          margin: const EdgeInsets.only(top: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Expanded(child: _CardTitle('分类占比')),
                  const SizedBox(width: 10),
                  SegmentedControl<MoneyType>(
                    dense: true,
                    value: type,
                    onChange: _setType,
                    options: const <SegmentOption<MoneyType>>[
                      SegmentOption(value: MoneyType.expense, label: '支出'),
                      SegmentOption(value: MoneyType.income, label: '收入'),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (total == 0)
                EmptyState(
                  icon: 'chart',
                  title: '${monthLabel(month)}还没有$typeLabel记录',
                  hint: '记几笔账，这里就会出现分类占比',
                )
              else ...<Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 2),
                  child: Center(
                    child: DonutChart(
                      items: displayItems,
                      total: total,
                      center: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 118),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              type == MoneyType.expense ? '总支出' : '总收入',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.text3,
                                fontSize: 11.5,
                                height: 1.45,
                              ),
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                yuan(total, decimals: 0),
                                maxLines: 1,
                                style: TextStyle(
                                  color: colors.text,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.44,
                                  height: 1.3,
                                  fontFeatures: _tabular,
                                ),
                              ),
                            ),
                            Text(
                              '$count 笔',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.text3,
                                fontSize: 11,
                                height: 1.45,
                                fontFeatures: _tabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < displayItems.length; i++)
                  _LegendRow(
                    item: displayItems[i],
                    isLast: i == displayItems.length - 1,
                    isOn: _selectedCategory == displayItems[i].id,
                    trend: _selectedCategory == displayItems[i].id
                        ? selectedTrend
                        : const <CategoryTrendPoint>[],
                    onToggle: () => _toggleTrend(displayItems[i].id),
                  ),
              ],
            ],
          ),
        ),

        // 时段对比
        _CompareCard(comparisons: comparisons),

        // 三个小统计块 + 最大一笔提示
        _StatGrid(
          dailyLabel: '日均$typeLabel',
          daily: smartYuan(daily),
          dailyHint: '$elapsedDays 天',
          avg: smartYuan(avg),
          avgHint: '$count 笔',
          biggest: biggest != null ? smartYuan(biggest.amount) : '—',
          biggestHint: biggest != null ? biggestName : '暂无',
        ),
        if (biggest != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Row(
              children: <Widget>[
                AppIcon('calendar', size: 15, color: colors.text3),
                const SizedBox(width: 6),
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          '${formatDayLabel(biggest.date)} · ',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _faintStyle(colors),
                        ),
                      ),
                      AppIcon(
                        biggestCat?.icon ?? 'box',
                        size: 14,
                        color: biggestCat == null
                            ? colors.text3
                            : parseHexColor(biggestCat.color),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '$biggestName${biggest.note.isNotEmpty ? ' · ${biggest.note}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _faintStyle(colors),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

        // 近 6 个月趋势
        AppCard(
          margin: const EdgeInsets.only(top: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: _CardTitle('近 6 个月$typeLabel趋势')),
                  const SizedBox(width: 10),
                  _InlineLegend(
                    entries: <_LegendEntry>[
                      _LegendEntry(
                        type == MoneyType.expense
                            ? colors.chartExpense
                            : colors.chartIncome,
                        typeLabel,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TrendBarsChart(data: trendData, series: type),
              const SizedBox(height: 10),
              Text(
                '${monthLabel(month)}$typeLabel ${yuan(total, decimals: 0)}，'
                '${prevValue == 0 ? '上月无记录' : '比上月${diff >= 0 ? '多' : '少'} ${yuan(diff.abs(), decimals: 0)}（${_roundPct(diff.abs(), prevValue)}%）'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _faintStyle(colors, fontSize: 11.5, height: 1.6),
              ),
            ],
          ),
        ),

        // 选中的分类趋势
        if (selected != null)
          AppCard(
            margin: const EdgeInsets.only(top: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Row(
                        children: <Widget>[
                          AppIcon(
                            selected.icon,
                            size: 16,
                            color: parseHexColor(selected.color),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _CardTitle('${selected.name}趋势'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    _SmallIconButton(
                      icon: 'close',
                      tooltip: '收起趋势',
                      onTap: () => setState(() => _selectedCategory = null),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                CategoryTrendBars(
                  data: selectedTrend,
                  color: parseHexColor(selected.color),
                  large: true,
                ),
                const SizedBox(height: 10),
                Text(
                  _categoryTrendFoot(selectedTrend),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _faintStyle(colors, fontSize: 11.5, height: 1.6),
                ),
              ],
            ),
          ),

        // 每日支出热力
        _HeatmapCard(heatmap: heatmap, month: month, today: today),

        // 固定支出
        _FixedCard(fixed: fixed, items: fixedItems),

        // 年度总结
        _AnnualCard(annual: annual),
      ],
    );
  }
}

/// `.card__foot` 风格的分类趋势说明：本月 / 上月 / 近 6 个月月均
String _categoryTrendFoot(List<CategoryTrendPoint> trend) {
  final int cur = trend.isNotEmpty ? trend.last.amount : 0;
  final int last = trend.length > 1 ? trend[trend.length - 2].amount : 0;
  final String base = '本月 ${smartYuan(cur)} · 上月 ${smartYuan(last)}';
  if (cur == 0) return base;
  final int sum = trend.fold(0, (int s, CategoryTrendPoint p) => s + p.amount);
  return '$base · 近 6 个月月均 ${smartYuan(_roundDiv(sum, trend.length))}';
}

TextStyle _faintStyle(
  AppColors colors, {
  double fontSize = 11.5,
  double height = 1.45,
}) {
  return TextStyle(
    color: colors.text3,
    fontSize: fontSize,
    height: height,
    fontFeatures: _tabular,
  );
}

/* ------------------------------------------------------------------ */
/* 卡片零件                                                             */
/* ------------------------------------------------------------------ */

/// `.card__title`
class _CardTitle extends StatelessWidget {
  const _CardTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.colors.text,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        height: 1.35,
      ),
    );
  }
}

/// `.inline-legend`
class _LegendEntry {
  const _LegendEntry(this.color, this.label);

  final Color color;
  final String label;
}

class _InlineLegend extends StatelessWidget {
  const _InlineLegend({required this.entries});

  final List<_LegendEntry> entries;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var i = 0; i < entries.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: entries[i].color,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                entries[i].label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.text3, fontSize: 11),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// 一条虚线分隔线（CSS `border-bottom: 1px dashed`）。
class _DashedLine extends StatelessWidget {
  const _DashedLine();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 1,
      width: double.infinity,
      child: CustomPaint(
        painter: _DashedLinePainter(color: context.colors.line),
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  _DashedLinePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const double dash = 4;
    const double gap = 3;
    final double y = size.height / 2;
    double x = 0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dash, size.width), y),
        paint,
      );
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// `.icon-btn.icon-btn--sm`：卡片标题右侧的小图标按钮。
class _SmallIconButton extends StatelessWidget {
  const _SmallIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final String icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            hoverColor: colors.text.withValues(alpha: 0.04),
            highlightColor: colors.text.withValues(alpha: 0.08),
            child: SizedBox(
              width: 30,
              height: 30,
              child: Center(
                child: AppIcon(icon, size: 16, color: colors.text2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 月度小结入口                                                          */
/* ------------------------------------------------------------------ */

/// `.recap-banner`：淡蓝渐变的横幅，点开看这个月的月度小结。
class _RecapBanner extends StatelessWidget {
  const _RecapBanner({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final BorderRadius radius = BorderRadius.circular(16);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: CssLinearGradient(
            angle: 135,
            colors: <Color>[
              Color.lerp(colors.surface, colors.primary, 0.1)!,
              colors.surface,
            ],
          ),
          borderRadius: radius,
          border: Border.all(color: colors.line),
          boxShadow: colors.shadowSm,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            hoverColor: colors.text.withValues(alpha: 0.03),
            highlightColor: colors.text.withValues(alpha: 0.05),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.primarySoft,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Center(
                      child: AppIcon('sparkle', size: 18, color: colors.primary),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.text,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            height: 1.45,
                          ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.text3,
                            fontSize: 11,
                            height: 1.45,
                            fontFeatures: _tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '查看',
                        maxLines: 1,
                        style: TextStyle(
                          color: colors.primary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          height: 1.45,
                        ),
                      ),
                      AppIcon('chevron-right', size: 14, color: colors.primary),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 分类图例                                                             */
/* ------------------------------------------------------------------ */

/// `.legend__row`：圆点、名称、占比、金额、趋势按钮；选中时在下方展开近 6 个月小柱图。
class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.item,
    required this.isLast,
    required this.isOn,
    required this.trend,
    required this.onToggle,
  });

  final BreakdownItem item;
  final bool isLast;
  final bool isOn;
  final List<CategoryTrendPoint> trend;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Color color = parseHexColor(item.color);
    final bool isRest = item.id == '__rest__';

    final Widget row = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 7),
          child: Row(
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  children: <Widget>[
                    AppIcon(item.icon, size: 15, color: color),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.text, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 30, maxWidth: 48),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${(item.share * 100).round()}%',
                    maxLines: 1,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: colors.text3,
                      fontSize: 12,
                      height: 1.45,
                      fontFeatures: _tabular,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 64, maxWidth: 96),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    yuan(item.amount),
                    maxLines: 1,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                      fontFeatures: _tabular,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (isRest)
                const SizedBox(width: 26, height: 24)
              else
                _TrendButton(
                  active: isOn,
                  label: '查看${item.name}近 6 个月趋势',
                  onTap: onToggle,
                ),
            ],
          ),
        ),
        if (isOn) _InlineTrend(name: item.name, trend: trend, color: color),
        if (!isLast) const _DashedLine(),
      ],
    );

    return isRest ? Opacity(opacity: 0.7, child: row) : row;
  }
}

/// `.legend__trend-btn`：图例行末尾的趋势小按钮。
class _TrendButton extends StatelessWidget {
  const _TrendButton({
    required this.active,
    required this.label,
    required this.onTap,
  });

  final bool active;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final BorderRadius radius = BorderRadius.circular(8);
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: '查看趋势',
        excludeFromSemantics: true,
        child: Material(
          color: active ? colors.primarySoft : Colors.transparent,
          borderRadius: radius,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            hoverColor: colors.text.withValues(alpha: 0.04),
            highlightColor: colors.text.withValues(alpha: 0.08),
            child: SizedBox(
              width: 26,
              height: 24,
              child: Center(
                child: AppIcon(
                  'trending-up',
                  size: 14,
                  color: active ? colors.primary : colors.text3,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.legend__trend`：图例行下展开的近 6 个月趋势。
class _InlineTrend extends StatelessWidget {
  const _InlineTrend({
    required this.name,
    required this.trend,
    required this.color,
  });

  final String name;
  final List<CategoryTrendPoint> trend;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final int cur = trend.isNotEmpty ? trend.last.amount : 0;
    final int last = trend.length > 1 ? trend[trend.length - 2].amount : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _DashedLine(),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    flex: 2,
                    child: Text(
                      '$name · 近 6 个月',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.text3,
                        fontSize: 11.5,
                        height: 1.45,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      '本月 ${smartYuan(cur)} · 上月 ${smartYuan(last)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: colors.text2,
                        fontSize: 11.5,
                        height: 1.45,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              CategoryTrendBars(data: trend, color: color),
            ],
          ),
        ),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/* 时段对比                                                             */
/* ------------------------------------------------------------------ */

class _CompareCard extends StatelessWidget {
  const _CompareCard({required this.comparisons});

  final List<PeriodCompare> comparisons;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return AppCard(
      margin: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(child: _CardTitle('时段对比')),
              const SizedBox(width: 8),
              Text(
                '支出',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.text3,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < comparisons.length; i++)
            _CompareRow(
              cmp: comparisons[i],
              isLast: i == comparisons.length - 1,
              colors: colors,
            ),
        ],
      ),
    );
  }
}

class _CompareRow extends StatelessWidget {
  const _CompareRow({
    required this.cmp,
    required this.isLast,
    required this.colors,
  });

  final PeriodCompare cmp;
  final bool isLast;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final bool up = cmp.diff > 0;
    final bool flat = cmp.diff == 0;
    final String prevLabel = cmp.label.startsWith('今天')
        ? '昨天'
        : cmp.label.startsWith('近 7 天')
        ? '前 7 天'
        : '上月同期';

    final Widget delta;
    if (cmp.rate == null) {
      delta = Text(
        '无对比数据',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.right,
        style: TextStyle(color: colors.text3, fontSize: 10.5, height: 1.45),
      );
    } else if (flat) {
      delta = Text(
        '持平',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.right,
        style: TextStyle(color: colors.text3, fontSize: 10.5, height: 1.45),
      );
    } else {
      final Color tint = up ? colors.danger : colors.income;
      delta = Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AppIcon(up ? 'trending-up' : 'trending-down', size: 14, color: tint),
          const SizedBox(width: 3),
          Text(
            '${up ? '+' : '-'}${cmp.rate!.abs().round()}%',
            maxLines: 1,
            style: TextStyle(
              color: tint,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.45,
              fontFeatures: _tabular,
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      cmp.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.text2,
                        fontSize: 12.5,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            smartYuan(cmp.current),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.text,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              height: 1.45,
                              fontFeatures: _tabular,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '$prevLabel ${smartYuan(cmp.previous)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.text3,
                              fontSize: 10.5,
                              height: 1.45,
                              fontFeatures: _tabular,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              delta,
            ],
          ),
        ),
        if (!isLast) const _DashedLine(),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/* 小统计块                                                             */
/* ------------------------------------------------------------------ */

class _StatGrid extends StatelessWidget {
  const _StatGrid({
    required this.dailyLabel,
    required this.daily,
    required this.dailyHint,
    required this.avg,
    required this.avgHint,
    required this.biggest,
    required this.biggestHint,
  });

  final String dailyLabel;
  final String daily;
  final String dailyHint;
  final String avg;
  final String avgHint;
  final String biggest;
  final String biggestHint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: _StatTile(
              label: dailyLabel,
              value: daily,
              hint: dailyHint,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _StatTile(label: '单笔平均', value: avg, hint: avgHint),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _StatTile(
              label: '最大一笔',
              value: biggest,
              hint: biggestHint,
            ),
          ),
        ],
      ),
    );
  }
}

/// `.stat-tile`
class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.hint,
  });

  final String label;
  final String value;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        boxShadow: colors.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.text3, fontSize: 11, height: 1.45),
          ),
          const SizedBox(height: 3),
          // 金额是大号数字，放不下时整体缩小而不是省略成「¥123,4…」
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.text,
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.34,
                height: 1.45,
                fontFeatures: _tabular,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.text3, fontSize: 10.5, height: 1.45),
          ),
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 每日支出热力                                                          */
/* ------------------------------------------------------------------ */

class _HeatmapCard extends StatelessWidget {
  const _HeatmapCard({
    required this.heatmap,
    required this.month,
    required this.today,
  });

  final HeatmapData heatmap;
  final String month;
  final String today;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final HeatDay? worst = heatmap.worst;
    final String worstText = worst == null
        ? '暂无'
        : '${int.parse(worst.date.substring(5, 7))}月${int.parse(worst.date.substring(8, 10))}日 ${smartYuan(worst.expense)}';
    HeatDay? todayHeat;
    for (final HeatDay d in heatmap.days) {
      if (d.date == today) todayHeat = d;
    }
    final bool isCurrentMonth = month == today.substring(0, 7);

    return AppCard(
      margin: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(child: _CardTitle('每日支出热力')),
              const SizedBox(width: 6),
              Text(
                monthLabel(month),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.text3,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                  fontFeatures: _tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '日均 ${smartYuan(_roundDiv(heatmap.total, heatmap.activeDays))} · 最忙的一天 $worstText · 记账 ${heatmap.activeDays} 天',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _faintStyle(colors),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              for (final String w in _weekHead)
                Expanded(
                  child: Text(
                    w,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.text3, fontSize: 10),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var wi = 0; wi < heatmap.weeks.length; wi++) ...<Widget>[
            if (wi > 0) const SizedBox(height: 6),
            Row(
              children: <Widget>[
                for (var di = 0; di < heatmap.weeks[wi].length; di++) ...<
                  Widget
                >[
                  if (di > 0) const SizedBox(width: 6),
                  Expanded(
                    child: heatmap.weeks[wi][di] == null
                        ? const SizedBox.shrink()
                        : _HeatCell(
                            day: heatmap.weeks[wi][di]!,
                            isToday: heatmap.weeks[wi][di]!.date == today,
                          ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              Text(
                '少',
                style: TextStyle(color: colors.text3, fontSize: 10),
              ),
              const SizedBox(width: 4),
              for (var lv = 0; lv <= 4; lv++) ...<Widget>[
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: _HeatCell.backgroundFor(colors, lv),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              Text(
                '多',
                style: TextStyle(color: colors.text3, fontSize: 10),
              ),
            ],
          ),
          if (isCurrentMonth)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '今天 ${todayHeat != null && todayHeat.expense > 0 ? '已支出 ${smartYuan(todayHeat.expense)}' : '还没有支出记录'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _faintStyle(colors, fontSize: 11.5, height: 1.6),
              ),
            ),
        ],
      ),
    );
  }
}

/// `.heat-cell`：正方形格子，颜色分 5 档，今天有一圈主色描边；点一下显示当天金额。
class _HeatCell extends StatelessWidget {
  const _HeatCell({required this.day, required this.isToday});

  final HeatDay day;
  final bool isToday;

  static Color backgroundFor(AppColors colors, int level) {
    return switch (level) {
      1 => Color.lerp(colors.surface2, colors.expense, 0.16)!,
      2 => Color.lerp(colors.surface2, colors.expense, 0.34)!,
      3 => Color.lerp(colors.surface2, colors.expense, 0.58)!,
      4 => Color.lerp(colors.surface2, colors.expense, 0.84)!,
      _ => colors.surface2,
    };
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final int m = int.parse(day.date.substring(5, 7));
    final int d = int.parse(day.date.substring(8, 10));
    final String info = '$m月$d日 · ${yuan(day.expense)}';
    return Semantics(
      label: info,
      child: Tooltip(
        message: info,
        triggerMode: TooltipTriggerMode.tap,
        showDuration: const Duration(seconds: 2),
        excludeFromSemantics: true,
        child: AspectRatio(
          aspectRatio: 1,
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: backgroundFor(colors, day.level),
              borderRadius: BorderRadius.circular(8),
            ),
            foregroundDecoration: isToday
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: colors.primary, width: 2),
                  )
                : null,
            child: Text(
              '$d',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: day.level >= 3 ? Colors.white : colors.text3,
                fontSize: 9.5,
                height: 1,
                fontFeatures: _tabular,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 固定支出                                                             */
/* ------------------------------------------------------------------ */

class _FixedCard extends StatelessWidget {
  const _FixedCard({required this.fixed, required this.items});

  final FixedExpenseResult fixed;
  final List<FixedItem> items;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return AppCard(
      margin: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(child: _CardTitle('固定支出')),
              const SizedBox(width: 6),
              Text(
                '近 ${fixed.monthsUsed} 个月',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.text3,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                  fontFeatures: _tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            const EmptyState(
              icon: 'repeat',
              title: '记账满 3 个月后，这里会识别房租、订阅这类固定支出',
            )
          else ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: <Widget>[
                      Text(
                        '固定支出约占总支出的 ',
                        style: TextStyle(color: colors.text2, fontSize: 12.5),
                      ),
                      Text(
                        '${(fixed.share * 100).round()}%',
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          fontFeatures: _tabular,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '每月平均 ${smartYuan(fixed.monthlyTotal.round())}',
                    style: _faintStyle(colors),
                  ),
                ],
              ),
            ),
            for (var i = 0; i < items.length; i++)
              _FixedRow(item: items[i], monthsUsed: fixed.monthsUsed, isLast: i == items.length - 1),
          ],
        ],
      ),
    );
  }
}

/// `.fixed-list__row`
class _FixedRow extends StatelessWidget {
  const _FixedRow({
    required this.item,
    required this.monthsUsed,
    required this.isLast,
  });

  final FixedItem item;
  final int monthsUsed;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Color tint = parseHexColor(item.color);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 32,
                height: 32,
                child: Center(child: AppIcon(item.icon, size: 16, color: tint)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: colors.text, fontSize: 13),
                          ),
                        ),
                        const SizedBox(width: 6),
                        AppTag(
                          text: item.months >= monthsUsed
                              ? '每月均有'
                              : '${item.months}/$monthsUsed 月',
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 96),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              smartYuan(item.monthlyAvg.round()),
                              maxLines: 1,
                              style: TextStyle(
                                color: colors.text,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                height: 1.45,
                                fontFeatures: _tabular,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    AppProgressBar(
                      value: (item.share * 100).roundToDouble(),
                      color: tint,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (!isLast) const _DashedLine(),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/* 年度总结                                                             */
/* ------------------------------------------------------------------ */

class _AnnualCard extends StatelessWidget {
  const _AnnualCard({required this.annual});

  final AnnualSummary annual;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final AnnualTopMonth? topMonth = annual.topMonth;
    final AnnualTopCategory? topCategory = annual.topCategory;
    return AppCard(
      margin: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: _CardTitle('${annual.year} 年度总结')),
              const SizedBox(width: 6),
              Text(
                '${annual.monthsRecorded} 个月有记账',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.text3,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                  fontFeatures: _tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: _AnnualTile(label: '全年支出', value: smartYuan(annual.expense)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _AnnualTile(
                  label: '全年收入',
                  value: smartYuan(annual.income),
                  valueColor: colors.income,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _AnnualTile(
                  label: '结余',
                  value: smartYuan(annual.net),
                  valueColor: annual.net >= 0 ? colors.income : colors.danger,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: _AnnualTile(label: '记账笔数', value: '${annual.count} 笔'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _AnnualTile(
                  label: '月均支出',
                  value: smartYuan(annual.monthlyAvg.round()),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _AnnualTile(
                  label: '支出最高月份',
                  value: topMonth != null
                      ? shortMonthLabel(topMonth.month)
                      : '—',
                  hint: topMonth != null ? smartYuan(topMonth.amount) : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 2,
                child: _AnnualWideTile(
                  label: '最常见分类',
                  category: topCategory,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(flex: 1, child: SizedBox.shrink()),
            ],
          ),
        ],
      ),
    );
  }
}

/// `.annual-tile`
class _AnnualTile extends StatelessWidget {
  const _AnnualTile({
    required this.label,
    required this.value,
    this.valueColor,
    this.hint,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.text3, fontSize: 10.5, height: 1.45),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                color: valueColor ?? colors.text,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.45,
                fontFeatures: _tabular,
              ),
            ),
          ),
          if (hint != null)
            Text(
              hint!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.text3,
                fontSize: 10.5,
                height: 1.45,
                fontFeatures: _tabular,
              ),
            ),
        ],
      ),
    );
  }
}

/// `.annual-tile--wide`：最常见分类。
class _AnnualWideTile extends StatelessWidget {
  const _AnnualWideTile({required this.label, required this.category});

  final String label;
  final AnnualTopCategory? category;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final AnnualTopCategory? cat = category;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.text3, fontSize: 10.5, height: 1.45),
          ),
          const SizedBox(height: 3),
          if (cat == null)
            Text(
              '—',
              maxLines: 1,
              style: TextStyle(
                color: colors.text,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                height: 1.45,
              ),
            )
          else
            Row(
              children: <Widget>[
                AppIcon(cat.icon, size: 15, color: parseHexColor(cat.color)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    cat.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  '${cat.count} 次',
                  maxLines: 1,
                  style: TextStyle(
                    color: colors.text3,
                    fontSize: 10.5,
                    height: 1.45,
                    fontFeatures: _tabular,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
