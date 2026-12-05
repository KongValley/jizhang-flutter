/// 自绘图表组件（与 PWA `src/components/charts.tsx` / `CategoryTrendBars.tsx` / `Debt.tsx` 对齐）。
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/stats.dart';
import '../core/utils.dart';
import '../theme/app_theme.dart';

double _niceCeil(num value) {
  if (value <= 0) return 1;
  final exp = (math.log(value) / math.ln10).floor();
  final base = math.pow(10, exp).toDouble();
  for (final step in const [1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0]) {
    if (step * base >= value) return step * base;
  }
  return 10 * base;
}

/* ------------------------------------------------------------------ */
/* 分类环形图                                                            */
/* ------------------------------------------------------------------ */

class DonutChart extends StatelessWidget {
  const DonutChart({
    super.key,
    required this.items,
    required this.total,
    this.size = 172,
    this.thickness = 20,
    this.center,
  });

  final List<BreakdownItem> items;
  final int total;
  final double size;
  final double thickness;
  final Widget? center;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final active = [for (final item in items) if (item.amount > 0) item];
    final summaryText = active.isEmpty
        ? '分类占比图：暂无数据'
        : '分类占比图，合计 ${yuan(total)}，含 ${active.take(3).map((e) => '${e.name} ${yuan(e.amount)}').join('、')}';
    return Semantics(
      label: summaryText,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size(size, size),
              painter: _DonutPainter(
                items: items,
                total: total,
                thickness: thickness,
                trackColor: colors.surface2,
              ),
            ),
            ?center,
          ],
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.items,
    required this.total,
    required this.thickness,
    required this.trackColor,
  });

  final List<BreakdownItem> items;
  final int total;
  final double thickness;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - thickness) / 2;
    if (radius <= 0) return;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness;
    canvas.drawCircle(center, radius, trackPaint);

    final active = [for (final item in items) if (item.amount > 0) item];
    if (total <= 0 || active.isEmpty) return;

    final rect = Rect.fromCircle(center: center, radius: radius);
    final single = active.length == 1;
    // 只有各段均足够宽时才用 round 端点并预留笔帽半径间隙，否则改用 butt 避免细小分类被吞或叠盖
    final roundMinSweep = (thickness + 4.0) / radius;
    final useRoundCap =
        !single &&
        active.every(
          (i) => (i.amount / total) * math.pi * 2 > roundMinSweep + 0.02,
        );
    final gapAngle = single
        ? 0.0
        : (useRoundCap ? (thickness + 3.0) / radius : 2.5 / radius);
    var startAngle = -math.pi / 2;

    for (final item in active) {
      final fullSweep = (item.amount / total) * math.pi * 2;
      final sweep = math.max(fullSweep - gapAngle, single ? fullSweep : 0.02);
      final paint = Paint()
        ..color = parseHexColor(item.color)
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..strokeCap = useRoundCap ? StrokeCap.round : StrokeCap.butt;
      canvas.drawArc(
        rect,
        startAngle + math.min(gapAngle / 2, fullSweep * 0.2),
        math.min(sweep, fullSweep),
        false,
        paint,
      );
      startAngle += fullSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) {
    return !listEquals(oldDelegate.items, items) ||
        oldDelegate.total != total ||
        oldDelegate.thickness != thickness ||
        oldDelegate.trackColor != trackColor;
  }
}

/* ------------------------------------------------------------------ */
/* 近 6 个月收支柱状趋势图                                                */
/* ------------------------------------------------------------------ */

class TrendBarsChart extends StatelessWidget {
  const TrendBarsChart({
    super.key,
    required this.data,
    required this.series,
    this.height = 172,
  });

  final List<TrendPoint> data;
  final MoneyType series;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final barColor = series == MoneyType.expense
        ? colors.chartExpense
        : colors.chartIncome;
    final textScaler = MediaQuery.textScalerOf(context);
    final seriesName = series == MoneyType.expense ? '支出' : '收入';
    final latest = data.isNotEmpty ? data.last : null;
    final semLabel = latest != null
        ? '近 ${data.length} 个月$seriesName趋势，最近月份 ${shortMonthLabel(latest.month)} ${yuan(latest.valueFor(series))}'
        : '近 6 个月$seriesName趋势';
    return Semantics(
      label: semLabel,
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: CustomPaint(
          painter: _TrendBarsPainter(
            data: data,
            series: series,
            barColor: barColor,
            gridColor: colors.line,
            axisColor: colors.lineStrong,
            labelColor: colors.text3,
            textScaler: textScaler,
          ),
        ),
      ),
    );
  }
}

@visibleForTesting
({double maxVal, String maxLabel}) computeChartScale(int maxRaw) {
  if (maxRaw <= 0) {
    return (maxVal: 1.0, maxLabel: '¥0');
  }
  final maxVal = _niceCeil(maxRaw);
  final maxLabel = maxVal < 100 ? yuan(maxVal) : compactYuan(maxVal);
  return (maxVal: maxVal, maxLabel: maxLabel);
}

class _TrendBarsPainter extends CustomPainter {
  _TrendBarsPainter({
    required this.data,
    required this.series,
    required this.barColor,
    required this.gridColor,
    required this.axisColor,
    required this.labelColor,
    required this.textScaler,
  });

  final List<TrendPoint> data;
  final MoneyType series;
  final Color barColor;
  final Color gridColor;
  final Color axisColor;
  final Color labelColor;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    const padTop = 20.0;
    const padBottom = 26.0;
    const padX = 10.0;
    final chartH = size.height - padTop - padBottom;
    if (chartH <= 0 || size.width <= padX * 2) return;

    final maxRaw = data.fold<int>(0, (m, d) => math.max(m, d.valueFor(series)));
    final scale = computeChartScale(maxRaw);
    final maxVal = scale.maxVal;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final ratio in const [0.25, 0.5, 0.75, 1.0]) {
      final y = padTop + chartH * (1 - ratio);
      canvas.drawLine(Offset(padX, y), Offset(size.width - padX, y), gridPaint);
    }

    final axisPaint = Paint()
      ..color = axisColor
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(padX, padTop + chartH),
      Offset(size.width - padX, padTop + chartH),
      axisPaint,
    );

    _paintText(
      canvas,
      scale.maxLabel,
      Offset(size.width - padX, padTop - 16),
      TextStyle(color: labelColor, fontSize: 10.5, fontWeight: FontWeight.w500),
      alignRight: true,
      textScaler: textScaler,
      maxWidth: size.width - padX * 2,
    );

    final count = math.max(data.length, 1);
    final groupW = (size.width - padX * 2) / count;
    final barW = math.min(26.0, groupW * 0.46);
    final barPaint = Paint()..color = barColor;

    for (var i = 0; i < data.length; i++) {
      final point = data[i];
      final cx = padX + groupW * i + groupW / 2;
      final value = point.valueFor(series);
      final barH = value > 0 ? math.max(3.0, (value / maxVal) * chartH) : 0.0;
      if (barH > 0) {
        final top = padTop + chartH - barH;
        final r = math.min(6.0, barW / 2);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(cx - barW / 2, top, barW, barH),
            topLeft: Radius.circular(r),
            topRight: Radius.circular(r),
          ),
          barPaint,
        );
      }
      _paintText(
        canvas,
        shortMonthLabel(point.month),
        Offset(cx, size.height - 18),
        TextStyle(color: labelColor, fontSize: 11, fontWeight: FontWeight.w500),
        alignCenter: true,
        textScaler: textScaler,
        maxWidth: groupW,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrendBarsPainter oldDelegate) {
    return !listEquals(oldDelegate.data, data) ||
        oldDelegate.series != series ||
        oldDelegate.barColor != barColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.axisColor != axisColor ||
        oldDelegate.labelColor != labelColor ||
        oldDelegate.textScaler != textScaler;
  }
}

/* ------------------------------------------------------------------ */
/* 近 6 个月资产负债双柱图                                                */
/* ------------------------------------------------------------------ */

class BalanceTrendChart extends StatelessWidget {
  const BalanceTrendChart({
    super.key,
    required this.data,
    this.height = 172,
  });

  final List<WorthTrendPoint> data;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textScaler = MediaQuery.textScalerOf(context);
    final latest = data.isNotEmpty ? data.last : null;
    final semLabel = latest != null
        ? '近 ${data.length} 个月资产负债趋势，最新资产 ${signedYuan(latest.assets)}，负债 ${yuan(latest.liabilities)}'
        : '近几个月资产负债趋势';
    return Semantics(
      label: semLabel,
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: CustomPaint(
          painter: _BalanceTrendPainter(
            data: data,
            assetColor: colors.chartAsset,
            liabilityColor: colors.chartLiability,
            gridColor: colors.line,
            axisColor: colors.lineStrong,
            labelColor: colors.text3,
            textScaler: textScaler,
          ),
        ),
      ),
    );
  }
}

class _BalanceTrendPainter extends CustomPainter {
  _BalanceTrendPainter({
    required this.data,
    required this.assetColor,
    required this.liabilityColor,
    required this.gridColor,
    required this.axisColor,
    required this.labelColor,
    required this.textScaler,
  });

  final List<WorthTrendPoint> data;
  final Color assetColor;
  final Color liabilityColor;
  final Color gridColor;
  final Color axisColor;
  final Color labelColor;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    const padTop = 20.0;
    const padBottom = 26.0;
    const padX = 10.0;
    final chartH = size.height - padTop - padBottom;
    if (chartH <= 0 || size.width <= padX * 2) return;

    var maxRaw = 0;
    for (final d in data) {
      if (d.assets > maxRaw) maxRaw = d.assets;
      if (d.liabilities > maxRaw) maxRaw = d.liabilities;
    }
    final scale = computeChartScale(maxRaw);
    final maxVal = scale.maxVal;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final ratio in const [0.25, 0.5, 0.75, 1.0]) {
      final y = padTop + chartH * (1 - ratio);
      canvas.drawLine(Offset(padX, y), Offset(size.width - padX, y), gridPaint);
    }
    canvas.drawLine(
      Offset(padX, padTop + chartH),
      Offset(size.width - padX, padTop + chartH),
      Paint()
        ..color = axisColor
        ..strokeWidth = 1,
    );

    _paintText(
      canvas,
      scale.maxLabel,
      Offset(size.width - padX, padTop - 16),
      TextStyle(color: labelColor, fontSize: 10.5, fontWeight: FontWeight.w500),
      alignRight: true,
      textScaler: textScaler,
      maxWidth: size.width - padX * 2,
    );

    final count = math.max(data.length, 1);
    final groupW = (size.width - padX * 2) / count;
    final barW = math.min(12.0, groupW * 0.28);
    const gap = 3.0;
    final assetPaint = Paint()..color = assetColor;
    final liabPaint = Paint()..color = liabilityColor;

    for (var i = 0; i < data.length; i++) {
      final point = data[i];
      final cx = padX + groupW * i + groupW / 2;
      final r = math.min(5.0, barW / 2);

      if (point.assets > 0) {
        final h = math.max(3.0, (point.assets / maxVal) * chartH);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(cx - barW - gap / 2, padTop + chartH - h, barW, h),
            topLeft: Radius.circular(r),
            topRight: Radius.circular(r),
          ),
          assetPaint,
        );
      }
      if (point.liabilities > 0) {
        final h = math.max(3.0, (point.liabilities / maxVal) * chartH);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(cx + gap / 2, padTop + chartH - h, barW, h),
            topLeft: Radius.circular(r),
            topRight: Radius.circular(r),
          ),
          liabPaint,
        );
      }
      _paintText(
        canvas,
        shortMonthLabel(point.month),
        Offset(cx, size.height - 18),
        TextStyle(color: labelColor, fontSize: 11, fontWeight: FontWeight.w500),
        alignCenter: true,
        textScaler: textScaler,
        maxWidth: groupW,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BalanceTrendPainter oldDelegate) {
    return !listEquals(oldDelegate.data, data) ||
        oldDelegate.assetColor != assetColor ||
        oldDelegate.liabilityColor != liabilityColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.axisColor != axisColor ||
        oldDelegate.labelColor != labelColor ||
        oldDelegate.textScaler != textScaler;
  }
}

/* ------------------------------------------------------------------ */
/* 还款预测面积折线图                                                    */
/* ------------------------------------------------------------------ */

class DebtForecastChart extends StatelessWidget {
  const DebtForecastChart({
    super.key,
    required this.data,
    this.height = 156,
  });

  final List<DebtProjectionPoint> data;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textScaler = MediaQuery.textScalerOf(context);
    final semLabel = data.isNotEmpty
        ? '未来欠款预测，共 ${data.length} 个点，起始 ${yuan(data.first.balance)}，预计至 ${monthLabel(data.last.month)}'
        : '未来欠款预测';
    return Semantics(
      label: semLabel,
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: CustomPaint(
          painter: _DebtForecastPainter(
            data: data,
            lineColor: colors.primary,
            endColor: colors.income,
            surfaceColor: colors.surface,
            gridColor: colors.line,
            axisColor: colors.lineStrong,
            labelColor: colors.text3,
            textScaler: textScaler,
          ),
        ),
      ),
    );
  }
}

class _DebtForecastPainter extends CustomPainter {
  _DebtForecastPainter({
    required this.data,
    required this.lineColor,
    required this.endColor,
    required this.surfaceColor,
    required this.gridColor,
    required this.axisColor,
    required this.labelColor,
    required this.textScaler,
  });

  final List<DebtProjectionPoint> data;
  final Color lineColor;
  final Color endColor;
  final Color surfaceColor;
  final Color gridColor;
  final Color axisColor;
  final Color labelColor;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    const padX = 10.0;
    const padTop = 18.0;
    const padBottom = 24.0;
    final chartH = size.height - padTop - padBottom;
    if (chartH <= 0 || size.width <= padX * 2) return;

    final maxVal = data.fold<int>(1, (m, d) => math.max(m, d.balance));
    final step = math.max(1, ((data.length - 1) / 8).ceil());
    final points = <({int index, DebtProjectionPoint point})>[];
    for (var i = 0; i < data.length; i++) {
      if (i % step == 0 || i == data.length - 1) {
        points.add((index: i, point: data[i]));
      }
    }

    double xOfOrig(int origIndex) =>
        padX +
        (data.length > 1
            ? (origIndex / (data.length - 1)) * (size.width - padX * 2)
            : 0);
    double yOf(int v) =>
        padTop + chartH - (math.max(0, v) / maxVal) * chartH;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final ratio in const [0.5, 1.0]) {
      final y = padTop + chartH * (1 - ratio);
      canvas.drawLine(Offset(padX, y), Offset(size.width - padX, y), gridPaint);
    }
    canvas.drawLine(
      Offset(padX, padTop + chartH),
      Offset(size.width - padX, padTop + chartH),
      Paint()
        ..color = axisColor
        ..strokeWidth = 1,
    );

    _paintText(
      canvas,
      data.any((d) => d.balance > 0) ? smartYuan(maxVal) : '¥0',
      Offset(size.width - padX, padTop - 16),
      TextStyle(color: labelColor, fontSize: 10.5, fontWeight: FontWeight.w500),
      alignRight: true,
      textScaler: textScaler,
      maxWidth: size.width - padX * 2,
    );

    final linePath = Path();
    final areaPath = Path();
    for (var i = 0; i < points.length; i++) {
      final px = xOfOrig(points[i].index);
      final py = yOf(points[i].point.balance);
      if (i == 0) {
        linePath.moveTo(px, py);
        areaPath.moveTo(px, py);
      } else {
        linePath.lineTo(px, py);
        areaPath.lineTo(px, py);
      }
    }
    areaPath
      ..lineTo(xOfOrig(points.last.index), padTop + chartH)
      ..lineTo(xOfOrig(points.first.index), padTop + chartH)
      ..close();

    final areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.28),
          lineColor.withValues(alpha: 0.02),
        ],
      ).createShader(Rect.fromLTWH(padX, padTop, size.width - padX * 2, chartH));
    canvas.drawPath(areaPath, areaPaint);

    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    for (var i = 0; i < points.length; i++) {
      final isEnd = i == points.length - 1;
      final c = Offset(xOfOrig(points[i].index), yOf(points[i].point.balance));
      final r = isEnd ? 3.8 : 2.5;
      canvas.drawCircle(
        c,
        r + 1,
        Paint()..color = surfaceColor,
      );
      canvas.drawCircle(
        c,
        r,
        Paint()..color = isEnd ? endColor : lineColor,
      );
    }

    _paintText(
      canvas,
      monthLabel(points.first.point.month),
      Offset(padX, size.height - 17),
      TextStyle(color: labelColor, fontSize: 10.5, fontWeight: FontWeight.w500),
      textScaler: textScaler,
      maxWidth: (size.width - padX * 2) * 0.5,
    );
    if (points.length > 1) {
      _paintText(
        canvas,
        monthLabel(points.last.point.month),
        Offset(size.width - padX, size.height - 17),
        TextStyle(color: labelColor, fontSize: 10.5, fontWeight: FontWeight.w500),
        alignRight: true,
        textScaler: textScaler,
        maxWidth: (size.width - padX * 2) * 0.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DebtForecastPainter oldDelegate) {
    return !listEquals(oldDelegate.data, data) ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.endColor != endColor ||
        oldDelegate.surfaceColor != surfaceColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.axisColor != axisColor ||
        oldDelegate.labelColor != labelColor ||
        oldDelegate.textScaler != textScaler;
  }
}

/* ------------------------------------------------------------------ */
/* 分类趋势迷你柱状图                                                    */
/* ------------------------------------------------------------------ */

class CategoryTrendBars extends StatelessWidget {
  const CategoryTrendBars({
    super.key,
    required this.data,
    required this.color,
    this.large = false,
  });

  final List<CategoryTrendPoint> data;
  final Color color;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final maxVal = data.fold<int>(1, (m, p) => math.max(m, p.amount));
    final barAreaHeight = large ? 84.0 : 48.0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < data.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Tooltip(
                message:
                    '${shortMonthLabel(data[i].month)} · ${yuan(data[i].amount)}',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    SizedBox(
                      height: barAreaHeight,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: FractionallySizedBox(
                          heightFactor: data[i].amount > 0
                              ? math.max(0.06, data[i].amount / maxVal)
                              : 0,
                          widthFactor: 0.65,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: i == data.length - 1
                                  ? color
                                  : color.withValues(alpha: 0.45),
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(5),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      shortMonthLabel(data[i].month),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: i == data.length - 1
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: i == data.length - 1
                            ? colors.text
                            : colors.text3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

void _paintText(
  Canvas canvas,
  String text,
  Offset offset,
  TextStyle style, {
  bool alignCenter = false,
  bool alignRight = false,
  TextScaler textScaler = TextScaler.noScaling,
  double? maxWidth,
}) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
    ellipsis: '…',
    maxLines: 1,
  )..layout(maxWidth: maxWidth ?? double.infinity);
  final dx = alignCenter
      ? offset.dx - tp.width / 2
      : alignRight
      ? offset.dx - tp.width
      : offset.dx;
  tp.paint(canvas, Offset(dx, offset.dy));
  tp.dispose();
}
