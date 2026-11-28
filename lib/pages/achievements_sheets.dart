/// 「我的成就」底部弹层与「成就解锁」庆祝对话框（移植自 PWA `src/components/Achievements.tsx`）。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/insights.dart';
import '../core/store.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common_ui.dart';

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

/* ------------------------------------------------------------------ */
/* 入口                                                                 */
/* ------------------------------------------------------------------ */

/// 「我的成就」：连续记账统计、总解锁进度、15 枚徽章的两列网格。
Future<void> showAchievementsSheet(BuildContext context) {
  return showAppSheet<void>(
    context: context,
    isTall: true,
    title: '我的成就',
    subtitle: '每一次记录，都值得被看见',
    builder: (BuildContext _) => const _AchievementsSheet(),
  );
}

/// 「成就解锁」庆祝对话框：新解锁的徽章、飘落的小彩纸与一句文案。
Future<void> showBadgeCelebrationDialog(
  BuildContext context,
  List<LedgerBadge> badges,
) {
  return showAppDialog<void>(
    context: context,
    title: '成就解锁',
    builder: (BuildContext _) => _BadgeCelebration(badges: badges),
    actions: <Widget>[
      Builder(
        builder: (BuildContext dialogContext) => AppButton(
          label: '收下这份成就',
          block: true,
          tall: true,
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
      ),
    ],
  );
}

/* ------------------------------------------------------------------ */
/* 我的成就                                                             */
/* ------------------------------------------------------------------ */

class _AchievementsSheet extends StatelessWidget {
  const _AchievementsSheet();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final data = StoreScope.of(context).data;
    final badges = buildBadges(data);
    final streak = recordStreak(data.transactions);
    final unlocked = badges.where((b) => b.unlocked).length;
    final ratio = badges.isEmpty ? 0.0 : unlocked / badges.length;
    final rows = <List<LedgerBadge>>[
      for (var i = 0; i < badges.length; i += 2)
        badges.sublist(i, math.min(i + 2, badges.length)),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // 连续记账统计
                Row(
                  children: <Widget>[
                    _StatCell(label: '连续记账', value: streak.current),
                    const SizedBox(width: 8),
                    _StatCell(label: '最长连续', value: streak.best),
                    const SizedBox(width: 8),
                    _StatCell(label: '累计天数', value: streak.totalDays),
                  ],
                ),
                const SizedBox(height: 12),
                // 总解锁进度
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Flexible(
                      child: Text.rich(
                        TextSpan(
                          children: <InlineSpan>[
                            const TextSpan(text: '已解锁 '),
                            TextSpan(
                              text: '$unlocked',
                              style: _ts(
                                colors,
                                size: 11.5,
                                weight: FontWeight.w600,
                              ),
                            ),
                            TextSpan(text: ' / ${badges.length}'),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _ts(
                          colors,
                          size: 11.5,
                          color: colors.text3,
                          tabular: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${(ratio * 100).round()}%',
                      style: _ts(
                        colors,
                        size: 11.5,
                        color: colors.text3,
                        tabular: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                AppProgressBar(value: ratio * 100),
                const SizedBox(height: 14),
                // 徽章两列网格
                for (var r = 0; r < rows.length; r++) ...<Widget>[
                  if (r > 0) const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(child: _BadgeCard(badge: rows[r][0])),
                      const SizedBox(width: 10),
                      Expanded(
                        child: rows[r].length > 1
                            ? _BadgeCard(badge: rows[r][1])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  '成就一旦解锁就会保留，断签或余额变化都不会收回。',
                  textAlign: TextAlign.center,
                  style: _ts(colors, size: 11, color: colors.text3),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// `.ach-stats > div`
class _StatCell extends StatelessWidget {
  const _StatCell({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: colors.surface2,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _ts(colors, size: 10.5, color: colors.text3),
            ),
            const SizedBox(height: 3),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Flexible(
                  child: Text(
                    '$value',
                    maxLines: 1,
                    style: _ts(
                      colors,
                      size: 20,
                      weight: FontWeight.w700,
                      letterSpacing: -0.4,
                      tabular: true,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Text(
                  '天',
                  style: _ts(
                    colors,
                    size: 10,
                    weight: FontWeight.w500,
                    color: colors.text3,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// `.badge-card`：未解锁时半透明并显示进度条
class _BadgeCard extends StatelessWidget {
  const _BadgeCard({required this.badge});

  final LedgerBadge badge;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final unlocked = badge.unlocked;
    final color = parseHexColor(badge.color);
    final progressLabel = badgeProgressLabel(badge);

    final Widget card = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: unlocked ? colors.surface : colors.surface2,
        borderRadius: BorderRadius.circular(16),
        border: unlocked ? Border.all(color: colors.line) : null,
        boxShadow: unlocked ? colors.shadowSm : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: unlocked ? color.withValues(alpha: 0.1) : colors.line,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: AppIcon(
                badge.icon,
                size: 20,
                color: unlocked ? color : colors.text3,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  badge.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ts(colors, size: 13, weight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  badge.desc,
                  style: _ts(
                    colors,
                    size: 10.5,
                    color: colors.text3,
                    height: 1.35,
                  ),
                ),
                if (!unlocked) ...<Widget>[
                  const SizedBox(height: 5),
                  AppProgressBar(
                    value: badge.progress * 100,
                    color: color,
                    height: 4,
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  progressLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ts(
                    colors,
                    size: 10,
                    color: unlocked ? colors.income : colors.text3,
                    weight: unlocked ? FontWeight.w600 : null,
                    tabular: true,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (unlocked) return card;
    return Opacity(opacity: 0.62, child: card);
  }
}

/* ------------------------------------------------------------------ */
/* 成就解锁庆祝                                                          */
/* ------------------------------------------------------------------ */

const int _sparkleCount = 12;
const Duration _sparkleFall = Duration(milliseconds: 2400);
const Duration _sparkleStagger = Duration(milliseconds: 70);
const Duration _sparkleLead = Duration(milliseconds: 100);

/// 第 n 个（从 1 起）小彩纸的颜色，对应 CSS 的 nth-child 规则
Color _sparkleColor(int n, AppColors colors) {
  if (n % 4 == 0) return const Color(0xFFEC4899);
  if (n % 3 == 0) return const Color(0xFFF59E0B);
  if (n % 3 == 1) return const Color(0xFF34D399);
  return colors.primary;
}

class _BadgeCelebration extends StatefulWidget {
  const _BadgeCelebration({required this.badges});

  final List<LedgerBadge> badges;

  @override
  State<_BadgeCelebration> createState() => _BadgeCelebrationState();
}

class _BadgeCelebrationState extends State<_BadgeCelebration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sparkles;

  @override
  void initState() {
    super.initState();
    _sparkles = AnimationController(
      vsync: this,
      duration:
          _sparkleFall + _sparkleStagger * (_sparkleCount - 1) + _sparkleLead,
    )..forward();
  }

  @override
  void dispose() {
    _sparkles.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final total = _sparkles.duration!.inMilliseconds;
    return Stack(
      alignment: Alignment.topCenter,
      children: <Widget>[
        // 飘落的小彩纸，叠在徽章后面
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 90,
          child: Center(
            child: SizedBox(
              width: 240,
              height: 90,
              child: AnimatedBuilder(
                animation: _sparkles,
                builder: (BuildContext context, Widget? _) {
                  final elapsed = _sparkles.value * total;
                  return Stack(
                    children: <Widget>[
                      for (var i = 0; i < _sparkleCount; i++)
                        Positioned(
                          top: 0,
                          left: (i - 5.5) * 20 + 120 - 3.5,
                          child: _Sparkle(
                            color: _sparkleColor(i + 1, colors),
                            t:
                                ((elapsed -
                                            _sparkleLead.inMilliseconds -
                                            i *
                                                _sparkleStagger
                                                    .inMilliseconds) /
                                        _sparkleFall.inMilliseconds)
                                    .clamp(0.0, 1.0),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 14,
              runSpacing: 14,
              children: <Widget>[
                for (final badge in widget.badges)
                  _CelebrateBadge(badge: badge),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              '每一次记录，都在让生活更清晰。',
              textAlign: TextAlign.center,
              style: _ts(colors, size: 12, color: colors.text3),
            ),
          ],
        ),
      ],
    );
  }
}

/// 一个小彩纸：从 -8px 落到 +58px 并旋转 200°，前 25% 淡入、之后淡出
class _Sparkle extends StatelessWidget {
  const _Sparkle({required this.color, required this.t});

  final Color color;
  final double t;

  @override
  Widget build(BuildContext context) {
    if (t <= 0 || t >= 1) return const SizedBox.shrink();
    final eased = Curves.easeOut.transform(t);
    final opacity = eased < 0.25 ? eased / 0.25 : 1 - (eased - 0.25) / 0.75;
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, -8 + 66 * eased),
        child: Transform.rotate(
          angle: 200 * math.pi / 180 * eased,
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.celebrate__badge`：图标弹出动画 + 名称 + 描述
class _CelebrateBadge extends StatelessWidget {
  const _CelebrateBadge({required this.badge});

  final LedgerBadge badge;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = parseHexColor(badge.color);
    return SizedBox(
      width: 118,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 400),
            curve: const Cubic(0.2, 0.9, 0.3, 1.25),
            builder: (BuildContext context, double t, Widget? child) {
              return Opacity(
                opacity: t.clamp(0.0, 1.0),
                child: Transform.scale(scale: 0.7 + 0.3 * t, child: child),
              );
            },
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Center(child: AppIcon(badge.icon, size: 26, color: color)),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            badge.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: _ts(colors, size: 14, weight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            badge.desc,
            textAlign: TextAlign.center,
            style: _ts(colors, size: 11, color: colors.text3, height: 1.4),
          ),
        ],
      ),
    );
  }
}
