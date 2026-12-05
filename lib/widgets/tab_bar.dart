/// 底部导航（`.tabbar`）：明细 / 统计 / 记一笔 / 预算 / 我的。
library;

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../theme/app_theme.dart';
import 'app_icons.dart';

enum TabKey { home, stats, budget, settings }

/// 记一笔弹层的初始模式。
enum QuickMode { expense, income, transfer }

const double _rowHeight = 62;
const double _fabSize = 50;
const double _fabLift = 16;

/// 底部导航栏：毛玻璃底、5 个等宽槽位，中间是上探出一截的「记一笔」圆形按钮。
///
/// 「预算」上有待处理的周期账单时，[dueCount] 会显示成红色角标（超过 9 显示 `9+`）。
/// 导航栏自身处理底部安全区，并且最宽 560、在宽屏上居中，和内容列对齐。
class AppTabBar extends StatelessWidget {
  const AppTabBar({
    super.key,
    required this.tab,
    required this.onChange,
    required this.onAdd,
    this.dueCount = 0,
  });

  final TabKey tab;
  final ValueChanged<TabKey> onChange;

  /// 点中间的「+」。预选了类型时带上 [QuickMode]，直接打开对应模式的记一笔。
  final void Function([QuickMode mode]) onAdd;

  final int dueCount;

  /// 可见面板的高度：1px 分隔线 + 62 内容 + 4 留白（不含底部安全区，
  /// 也不含中间加号上探出来的那一截）。
  static const double height = 67;

  static const double _protrusion = _fabLift - (_rowHeight - _fabSize) / 2;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final double safeBottom =
        MediaQuery.maybePaddingOf(context)?.bottom ?? 0;
    final double scale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1.0, 2.0);
    final double rowH = math.max(_rowHeight, 44 + 18 * scale);
    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppTheme.contentMaxWidth),
        child: SizedBox(
          height: _protrusion + rowH + 5 + safeBottom,
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              // 加号要画出面板上沿，不能被裁掉。
              clipBehavior: Clip.none,
              children: <Widget>[
                Positioned(
                  left: 0,
                  right: 0,
                  top: _protrusion,
                  bottom: 0,
                  child: ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.bg.withValues(alpha: 0.84),
                          border: Border(top: BorderSide(color: colors.line)),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 8,
                  right: 8,
                  top: _protrusion + 1,
                  height: rowH,
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _TabItem(
                          sortOrder: 0,
                          icon: 'list',
                          label: '明细',
                          active: tab == TabKey.home,
                          onTap: () => onChange(TabKey.home),
                        ),
                      ),
                      Expanded(
                        child: _TabItem(
                          sortOrder: 1,
                          icon: 'chart',
                          label: '统计',
                          active: tab == TabKey.stats,
                          onTap: () => onChange(TabKey.stats),
                        ),
                      ),
                      const Expanded(child: SizedBox.shrink()),
                      Expanded(
                        child: _TabItem(
                          sortOrder: 3,
                          icon: 'target',
                          label: '预算',
                          active: tab == TabKey.budget,
                          badge: dueCount > 0 ? dueCount : 0,
                          onTap: () => onChange(TabKey.budget),
                        ),
                      ),
                      Expanded(
                        child: _TabItem(
                          sortOrder: 4,
                          icon: 'user',
                          label: '我的',
                          active: tab == TabKey.settings,
                          onTap: () => onChange(TabKey.settings),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: _fabSize,
                  child: Center(child: _Fab(onTap: () => onAdd())),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 单个导航项（`.tab`）：图标在上、文字在下，选中时变主色、线条加粗。
class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.sortOrder,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.badge = 0,
  });

  final double sortOrder;
  final String icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Semantics(
      sortKey: OrdinalSortKey(sortOrder),
      button: true,
      selected: active,
      label: label,
      value: badge > 0 ? '$badge' : null,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        hoverColor: colors.text.withValues(alpha: 0.04),
        highlightColor: colors.text.withValues(alpha: 0.06),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 22,
                height: 22,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(
                        begin: active ? 1 : 0,
                        end: active ? 1 : 0,
                      ),
                      duration: const Duration(milliseconds: 180),
                      builder: (BuildContext context, double t, Widget? _) =>
                          AppIcon(
                            icon,
                            size: 22,
                            color: Color.lerp(
                              colors.text3,
                              colors.primary,
                              t,
                            ),
                            strokeWidth: active ? 2.1 : 1.8,
                          ),
                    ),
                    if (badge > 0)
                      Positioned(top: -3, right: -8, child: _Badge(count: badge)),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 180),
                style: TextStyle(
                  color: active ? colors.primary : colors.text3,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w400,
                  letterSpacing: 0.2,
                  height: 1.35,
                ),
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `.tab__badge`：图标右上角的红色数字角标。
class _Badge extends StatelessWidget {
  const _Badge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 15, minHeight: 15),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.colors.expense,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        count > 9 ? '9+' : '$count',
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1,
        ),
      ),
    );
  }
}

/// 中间的「记一笔」按钮（`.fab`）：蓝紫渐变圆形，按下时缩到 0.95。
class _Fab extends StatefulWidget {
  const _Fab({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_Fab> createState() => _FabState();
}

class _FabState extends State<_Fab> {
  final WidgetStatesController _states = WidgetStatesController();

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      sortKey: const OrdinalSortKey(2),
      button: true,
      label: '记一笔',
      onTap: widget.onTap,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _states,
        builder: (BuildContext context, Widget? child) {
          final bool pressed = _states.value.contains(WidgetState.pressed);
          return AnimatedScale(
            scale: pressed ? 0.95 : 1,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            child: child,
          );
        },
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: const Color(0xFF4C6FFF).withValues(alpha: 0.95),
                offset: const Offset(0, 12),
                blurRadius: cssBlur(24),
                spreadRadius: -10,
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Ink(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: AppGradients.fab,
              ),
              child: InkWell(
                onTap: widget.onTap,
                statesController: _states,
                customBorder: const CircleBorder(),
                splashColor: Colors.white.withValues(alpha: 0.14),
                highlightColor: Colors.white.withValues(alpha: 0.18),
                child: const SizedBox(
                  width: _fabSize,
                  height: _fabSize,
                  child: Center(
                    child: AppIcon(
                      'plus',
                      size: 27,
                      color: Colors.white,
                      strokeWidth: 2.3,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
