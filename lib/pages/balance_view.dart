/// 统计页的「资产负债」视图（对齐 PWA `src/components/Balance.tsx`）：
/// 净资产主卡、资产 / 负债列表、近 6 个月资产负债趋势。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/stats.dart';
import '../core/storage.dart';
import '../core/store.dart';
import '../core/utils.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/charts.dart';
import '../widgets/common_ui.dart';

const int _months = 6;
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

/// 百分比（保留一位小数）
String _pct1(int part, int whole) {
  if (whole == 0) return '0.0';
  return ((part.abs() * 100) / whole.abs()).toStringAsFixed(1);
}

class BalanceView extends StatelessWidget {
  const BalanceView({super.key, required this.month, this.onOpenDebt});

  final String month;
  final VoidCallback? onOpenDebt;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final AppData data = StoreScope.of(context).data;
    final String today = todayKey();
    final String nowMonth = today.substring(0, 7);

    // 本月按今天截算，历史月份按月末截算
    final String cutoff = month == nowMonth ? today : monthEndKey(month);
    final NetWorthSnapshot snapshot = netWorthAt(data, cutoff);
    final List<WorthTrendPoint> points = balanceTrend(
      data,
      month,
      _months,
      today: today,
    );
    final WorthTrendPoint base = points.first;
    final int prevNet = points.length >= 2 ? points[points.length - 2].net : 0;

    final int diff = snapshot.net - prevNet;
    final int diffLong = snapshot.net - base.net;
    final int rate = _roundPct(snapshot.liabilities, snapshot.assets);
    final int mm = int.parse(cutoff.substring(5, 7));
    final int dd = int.parse(cutoff.substring(8, 10));

    // 只要有任何一个资产账户余额非零，就只展示非零的；全是零才全列出来
    final List<WorthItem> allAssets = snapshot.assetItems;
    final List<WorthItem> assetItems = allAssets.any(
      (WorthItem i) => i.balance != 0,
    )
        ? allAssets.where((WorthItem i) => i.balance != 0).toList()
        : allAssets;
    final List<WorthItem> liabilityItems = snapshot.liabilityItems;

    final TextStyle faint = TextStyle(
      color: Colors.white.withValues(alpha: 0.55),
      fontSize: 11,
      height: 1.45,
      fontFeatures: _tabular,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // 净资产主卡
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: GradientHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '净资产',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.62),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.24,
                          height: 1.45,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '截至 $mm月$dd日',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 11.5,
                        height: 1.45,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        TextSpan(
                          text: snapshot.net < 0 ? '-¥' : '¥',
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        TextSpan(
                          text: formatMoney(snapshot.net.abs()),
                          style: const TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1.2,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      height: 1.12,
                      fontFeatures: _tabular,
                    ),
                  ),
                ),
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: _WorthSplit(
                          dotColor: colors.chartAsset,
                          label: '总资产',
                          value: yuan(snapshot.assets, decimals: 0),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _WorthSplit(
                          dotColor: colors.chartLiability,
                          label: '总负债',
                          value: yuan(snapshot.liabilities, decimals: 0),
                          valueColor: snapshot.liabilities > 0
                              ? const Color(0xFFFDA4AF)
                              : Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: <Widget>[
                      Text.rich(
                        TextSpan(
                          style: faint,
                          children: <InlineSpan>[
                            const TextSpan(text: '较上月 '),
                            TextSpan(
                              text:
                                  '${diff >= 0 ? '+' : '−'}${smartYuan(diff.abs())}',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: diff < 0
                                    ? const Color(0xFFFDA4AF)
                                    : const Color(0xFF6EE7B7),
                              ),
                            ),
                            if (prevNet != 0)
                              TextSpan(
                                text: '（${_pct1(diff, prevNet)}%）',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.42),
                                ),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '资产负债率 $rate%',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: faint,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        // 资产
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
                        const _CardTitle('资产'),
                        const SizedBox(width: 6),
                        _CardCount('${assetItems.length}'),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      yuan(snapshot.assets, decimals: 0),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.45,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (assetItems.isEmpty)
                const _WorthEmpty(
                  icon: 'bank',
                  text: '还没有资产账户，到「我的 → 账户」添加现金或银行卡',
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (var i = 0; i < assetItems.length; i++) ...<Widget>[
                        if (i > 0) const SizedBox(height: 14),
                        _WorthRow(item: assetItems[i], liability: false),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),

        // 负债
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
                        const _CardTitle('负债'),
                        const SizedBox(width: 6),
                        _CardCount('${liabilityItems.length}'),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      yuan(snapshot.liabilities, decimals: 0),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: colors.expense,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.45,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (liabilityItems.isEmpty)
                const _WorthEmpty(
                  icon: 'credit-card',
                  text: '还没有负债账户。信用卡、房贷、借款可以在「我的 → 账户」中添加，性质选「负债」',
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (var i = 0; i < liabilityItems.length; i++) ...<
                        Widget
                      >[
                        if (i > 0) const SizedBox(height: 14),
                        _WorthRow(item: liabilityItems[i], liability: true),
                      ],
                    ],
                  ),
                ),
              if (liabilityItems.isNotEmpty && onOpenDebt != null)
                _WorthLink(label: '查看还款进度与预测', onTap: onOpenDebt!),
            ],
          ),
        ),

        // 近 6 个月资产负债
        AppCard(
          margin: const EdgeInsets.only(top: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Expanded(child: _CardTitle('近 $_months 个月资产负债')),
                  const SizedBox(width: 10),
                  _InlineLegend(
                    entries: <_LegendEntry>[
                      _LegendEntry(colors.chartAsset, '资产'),
                      _LegendEntry(colors.chartLiability, '负债'),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              BalanceTrendChart(data: points),
              const SizedBox(height: 10),
              Text(
                '净资产 ${yuan(snapshot.net, decimals: 0)}，较 ${_months - 1} 个月前${diffLong >= 0 ? '增加' : '减少'} ${yuan(diffLong.abs(), decimals: 0)}'
                '${base.net != 0 ? '（${_pct1(diffLong, base.net)}%）' : ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.text3,
                  fontSize: 11.5,
                  height: 1.6,
                  fontFeatures: _tabular,
                ),
              ),
            ],
          ),
        ),

        const _Footnote('按账户流水计算：净资产 = 总资产 − 总负债。负债账户的欠款计入负债，溢缴部分计入资产。'),
      ],
    );
  }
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

/// `.card__count`
class _CardCount extends StatelessWidget {
  const _CardCount(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.colors.text3,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        height: 1.45,
      ),
    );
  }
}

/// `.inline-legend`：卡片标题右侧的小圆点图例。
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

/// 主卡里的「总资产 / 总负债」两列（`.worth-split > div`）。
class _WorthSplit extends StatelessWidget {
  const _WorthSplit({
    required this.dotColor,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final Color dotColor;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(shape: BoxShape.circle, color: dotColor),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: 11,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: valueColor ?? Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.16,
            height: 1.45,
            fontFeatures: _tabular,
          ),
        ),
      ],
    );
  }
}

/// `.worth-row`：单个账户 + 占比进度条。
class _WorthRow extends StatelessWidget {
  const _WorthRow({required this.item, required this.liability});

  final WorthItem item;
  final bool liability;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Account account = item.account;
    final int balance = item.balance;
    final Color tint = liability ? colors.expense : colors.text2;
    final double value = balance > 0 || liability
        ? math.max(item.share * 100, 2)
        : 0;
    final Color amountColor = liability || balance < 0
        ? colors.expense
        : colors.text;

    return Row(
      children: <Widget>[
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: liability
                ? colors.expense.withValues(alpha: 0.12)
                : colors.surface2,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(
            child: AppIcon(accountIcon(account.kind), size: 18, color: tint),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            account.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              height: 1.45,
                            ),
                          ),
                        ),
                        if (account.archived) ...<Widget>[
                          const SizedBox(width: 6),
                          const AppTag(text: '已归档'),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: Text(
                      smartYuan(balance),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: amountColor,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        height: 1.45,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              AppProgressBar(
                value: value,
                height: 5,
                danger: liability,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// `.worth-empty`：卡片里的空状态（图标 + 一句说明）。
class _WorthEmpty extends StatelessWidget {
  const _WorthEmpty({required this.icon, required this.text});

  final String icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: AppIcon(icon, size: 20, color: colors.text3),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: colors.text3, fontSize: 12, height: 1.6),
            ),
          ),
        ],
      ),
    );
  }
}

/// `.worth-link`：虚线分隔 + 「查看还款进度与预测」。
class _WorthLink extends StatelessWidget {
  const _WorthLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 10),
        const _DashedLine(),
        const SizedBox(height: 6),
        Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            hoverColor: colors.text.withValues(alpha: 0.03),
            highlightColor: colors.text.withValues(alpha: 0.06),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.primary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(width: 4),
                  AppIcon('chevron-right', size: 14, color: colors.primary),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// `.footnote`
class _Footnote extends StatelessWidget {
  const _Footnote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 22, 12, 0),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: colors.text3, fontSize: 11, height: 1.7),
      ),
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
