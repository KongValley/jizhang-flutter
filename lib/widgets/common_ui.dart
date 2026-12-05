/// 通用 UI：Toast、确认框、底部弹层、对话框，以及一整套与 PWA 样式对齐的基础组件。
///
/// 视觉规范来自 Web 版 `src/styles.css`、`src/v2.css` 与 `src/ui.tsx`。
/// 交互约定沿用原版：Toast 2.2 秒自动消失，确认框返回 bool，弹层与对话框被关掉时返回 null。
/// 弹层都有可访问名称：有可见标题时用标题，没有时由调用方传入，读屏不会只念「对话框」。
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../core/store.dart';
import '../core/utils.dart';
import '../theme/app_theme.dart';
import 'app_icons.dart';

/// 等宽数字（`font-variant-numeric: tabular-nums`），金额、月份等需要上下对齐的地方用。
const List<FontFeature> tabularFigures = <FontFeature>[
  FontFeature.tabularFigures(),
];

const List<FontFeature> _tabularFigures = tabularFigures;

/// 统一只读保护检查，防止多处提示语漂移。
bool guardWritableStore(BuildContext context, AppStore store) {
  if (!store.corrupted) return true;
  showAppToast(
    context,
    '当前处于只读保护模式，请先恢复备份或重置数据',
    tone: ToastTone.warn,
  );
  return false;
}

TextStyle appTextStyle(
  AppColors colors, {
  required double size,
  FontWeight weight = FontWeight.w400,
  Color? color,
  double? letterSpacing,
  double height = 1.45,
  bool tabular = false,
}) => TextStyle(
  fontSize: size,
  fontWeight: weight,
  color: color ?? colors.text,
  letterSpacing: letterSpacing ?? 0,
  height: height,
  fontFeatures: tabular ? tabularFigures : null,
);

/// 共用的弹出表单滚动体，避让软键盘并留出底部安全空间。
Widget appSheetBody({
  required BuildContext context,
  required Widget child,
  Widget? footer,
}) {
  final AppColors colors = context.colors;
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
              color: colors.surface,
              border: Border(top: BorderSide(color: colors.line)),
            ),
            child: footer,
          ),
      ],
    ),
  );
}

class AppCardTitle extends StatelessWidget {
  const AppCardTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final Widget title = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: appTextStyle(
        context.colors,
        size: 15,
        weight: FontWeight.w600,
        letterSpacing: -0.15,
        height: 1.35,
      ),
    );
    if (trailing == null) return title;
    return Row(
      children: <Widget>[
        Expanded(child: title),
        const SizedBox(width: 10),
        trailing!,
      ],
    );
  }
}

class AppFormField extends StatelessWidget {
  const AppFormField({
    super.key,
    required this.label,
    required this.child,
    this.hint,
    this.strongHint = false,
  });

  final String label;
  final String? hint;
  final bool strongHint;
  final Widget child;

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
            style: appTextStyle(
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
              style: appTextStyle(
                colors,
                size: 11.5,
                color: strongHint ? colors.text2 : colors.text3,
                height: 1.55,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class DashedLine extends StatelessWidget {
  const DashedLine({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 1,
      width: double.infinity,
      child: CustomPaint(
        painter: _DashedLinePainter(color ?? context.colors.line),
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(math.min(x + 4, size.width), size.height / 2),
        paint,
      );
      x += 7;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}

class AppInlineLegend extends StatelessWidget {
  const AppInlineLegend({super.key, required this.entries});

  final List<({String label, Color color, bool dashed})> entries;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      children: <Widget>[
        for (final e in entries)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (e.dashed)
                SizedBox(width: 14, child: DashedLine(color: e.color))
              else
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: e.color,
                    shape: BoxShape.circle,
                  ),
                ),
              const SizedBox(width: 4),
              Text(
                e.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: appTextStyle(colors, size: 11, color: colors.text3),
              ),
            ],
          ),
      ],
    );
  }
}

class DueDayTextFormatter extends TextInputFormatter {
  const DueDayTextFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text.trim();
    if (raw.isEmpty) return newValue;
    if (!RegExp(r'^\d{1,2}$').hasMatch(raw)) return oldValue;
    final val = int.tryParse(raw);
    if (val == null || val < 1 || val > 31) return oldValue;
    return newValue;
  }
}

class DecimalTextFormatter extends TextInputFormatter {
  const DecimalTextFormatter({
    this.maxIntegerDigits = 8,
    this.maxDecimalDigits = 2,
  });

  final int maxIntegerDigits;
  final int maxDecimalDigits;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text;
    if (raw.isEmpty) return newValue;
    final re = RegExp(
      '^\\d{0,$maxIntegerDigits}(?:\\.\\d{0,$maxDecimalDigits})?\$',
    );
    return re.hasMatch(raw) ? newValue : oldValue;
  }
}

/* ------------------------------------------------------------------ */
/* 内部小零件                                                           */
/* ------------------------------------------------------------------ */

/// 不带水波纹的点击区域：悬停 / 按下只铺一层底色（对齐网页版的 `:hover` / `:active`），
/// 同时保留键盘焦点和回车 / 空格激活。
class _InkTap extends StatelessWidget {
  const _InkTap({
    required this.child,
    required this.onTap,
    required this.shape,
    required this.hover,
    required this.highlight,
  });

  final Widget child;
  final VoidCallback? onTap;
  final ShapeBorder shape;
  final Color hover;
  final Color highlight;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        splashFactory: NoSplash.splashFactory,
        hoverColor: hover,
        highlightColor: highlight,
        child: child,
      ),
    );
  }
}

/// 网页版 `.icon-btn`：36×36、圆角 12 的图标按钮。
class _IconButton extends StatelessWidget {
  const _IconButton({
    required this.icon,
    required this.iconSize,
    required this.tooltip,
    required this.onTap,
  });

  final String icon;
  final double iconSize;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        child: _InkTap(
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
          onTap: onTap,
          hover: colors.surface2.withValues(alpha: 0.8),
          highlight: colors.surface2,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Center(
              child: ExcludeSemantics(
                child: AppIcon(icon, size: iconSize, color: colors.text2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* Toast                                                               */
/* ------------------------------------------------------------------ */

enum ToastTone { ok, warn }

const Duration _toastDuration = Duration(milliseconds: 2200);
const Duration _toastIn = Duration(milliseconds: 250);
const Duration _toastOut = Duration(milliseconds: 140);

/// 当前正在显示（或刚插入等待首帧 / 正在淡出）的 toast 句柄，确保新 toast 立即替换旧的且不泄漏 OverlayEntry。
class _ToastHandle {
  _ToastHandle(this.entry);

  final OverlayEntry entry;
  _ToastHostState? state;
  bool inserted = false;
  bool disposed = false;

  void dismissImmediately() {
    if (disposed) return;
    disposed = true;
    state?._onExternalDismiss();
    if (inserted) {
      entry.remove();
    }
    entry.dispose();
    if (identical(_activeToast, this)) {
      _activeToast = null;
    }
  }
}

_ToastHandle? _activeToast;

/// 显示一条浮动 Toast（`.toast`），2.2 秒后自动消失；连续调用时新的替换旧的。
///
/// 挂在根 Overlay 上，所以会盖在弹层、对话框之上（对应网页版的 `z-index: 200`）。
/// 没有 Overlay 时退回到 `ScaffoldMessenger` 的 SnackBar，两者都没有时静默忽略，
/// 因此在任何 widget 测试里调用都安全：计时器归 toast 自己管，树销毁时随之取消。
void showAppToast(
  BuildContext context,
  String message, {
  ToastTone tone = ToastTone.ok,
}) {
  final OverlayState? overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) {
    void fallback() {
      if (context.mounted) {
        _showToastWithMessenger(context, message, tone);
      }
    }

    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => fallback());
    } else {
      fallback();
    }
    return;
  }

  void present() {
    if (!overlay.mounted) {
      return;
    }
    _activeToast?.dismissImmediately();
    late final _ToastHandle handle;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) =>
          _ToastHost(handle: handle, message: message, tone: tone),
    );
    handle = _ToastHandle(entry);
    // 在 insert 之前同步登记，消除同帧连续调用时的叠层竞态
    _activeToast = handle;
    overlay.insert(entry);
    handle.inserted = true;
  }

  // build / layout / paint 期间不能直接改 Overlay，推迟到当前帧结束。
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => present(),
      debugLabel: 'showAppToast',
    );
  } else {
    present();
  }
}

void _showToastWithMessenger(
  BuildContext context,
  String message,
  ToastTone tone,
) {
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) {
    return;
  }
  final bool warn = tone == ToastTone.warn;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: const StadiumBorder(),
        backgroundColor: warn
            ? const Color(0xF5783F04)
            : const Color(0xF0161A22),
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _toastIcon(warn),
            const SizedBox(width: 8),
            Flexible(child: Text(message, style: _toastText)),
          ],
        ),
      ),
    );
}

Widget _toastIcon(bool warn) => AppIcon(
  warn ? 'alert' : 'check',
  size: 17,
  strokeWidth: 2.2,
  color: warn ? const Color(0xFFFCD34D) : Colors.white,
);

const TextStyle _toastText = TextStyle(
  color: Colors.white,
  fontSize: 13,
  fontWeight: FontWeight.w500,
  letterSpacing: 0,
  height: 1.45,
);

class _ToastHost extends StatefulWidget {
  const _ToastHost({
    required this.handle,
    required this.message,
    required this.tone,
  });

  final _ToastHandle handle;
  final String message;
  final ToastTone tone;

  @override
  State<_ToastHost> createState() => _ToastHostState();
}

class _ToastHostState extends State<_ToastHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  Timer? _timer;
  bool _closing = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _toastIn,
      reverseDuration: _toastOut,
    );
    _curve = CurvedAnimation(
      parent: _controller,
      curve: const Cubic(0.2, 0.9, 0.3, 1.2),
      reverseCurve: Curves.easeIn,
    );
    widget.handle.state = this;
    _controller.forward();
    _timer = Timer(_toastDuration, () => _close(animate: true));
  }

  void _onExternalDismiss() {
    _closing = true;
    _timer?.cancel();
    _timer = null;
    if (!_disposed) {
      _controller.stop();
    }
  }

  void _close({required bool animate}) {
    if (_closing || _disposed || widget.handle.disposed) {
      return;
    }
    _closing = true;
    _timer?.cancel();
    _timer = null;
    if (!mounted) {
      widget.handle.dismissImmediately();
      return;
    }
    // 淡出动画期间继续保留 _activeToast 引用，避免新 toast 触发时两层重叠
    if (animate) {
      _controller.reverse().whenCompleteOrCancel(_finishClose);
    } else {
      widget.handle.dismissImmediately();
    }
  }

  void _finishClose() {
    if (widget.handle.disposed) return;
    widget.handle.dismissImmediately();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    if (identical(widget.handle.state, this)) {
      widget.handle.state = null;
    }
    // 若外层 Overlay 被销毁导致卸载，先清理全局句柄；此时树处于 finalize 阶段，
    // 待微任务中再调用 entry.remove()（解除 _overlay 引用）并 dispose，避免断言或泄漏。
    if (!widget.handle.disposed) {
      widget.handle.disposed = true;
      if (identical(_activeToast, widget.handle)) {
        _activeToast = null;
      }
      final OverlayEntry entry = widget.handle.entry;
      scheduleMicrotask(() {
        entry.remove();
        entry.dispose();
      });
    }
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// 底部导航 62 + 26 的间距；键盘弹起时改为贴在键盘上方。
  double _bottomInset(BuildContext context) {
    final MediaQueryData? media = MediaQuery.maybeOf(context);
    if (media == null) {
      return 88;
    }
    final double raw = media.viewInsets.bottom > 0
        ? media.viewInsets.bottom + 20
        : 88 + media.padding.bottom;
    final double maxBottom = math.max(
      16.0,
      media.size.height - media.padding.top - 72,
    );
    return raw.clamp(16.0, maxBottom);
  }

  @override
  Widget build(BuildContext context) {
    final bool warn = widget.tone == ToastTone.warn;
    return Positioned(
      left: 0,
      right: 0,
      bottom: _bottomInset(context),
      child: Semantics(
        liveRegion: true,
        container: true,
        label: widget.message,
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _curve,
            builder: (BuildContext context, Widget? child) {
              final double t = _curve.value;
              return Opacity(
                opacity: t.clamp(0.0, 1.0).toDouble(),
                child: Transform.translate(
                  offset: Offset(0, 10 * (1 - t)),
                  child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
                ),
              );
            },
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        offset: const Offset(0, 14),
                        blurRadius: cssBlur(34),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                      child: Container(
                        color: warn
                            ? const Color(0xF5783F04)
                            : const Color(0xF0161A22),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _toastIcon(warn),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(widget.message, style: _toastText),
                            ),
                          ],
                        ),
                      ),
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

/* ------------------------------------------------------------------ */
/* 按钮                                                                 */
/* ------------------------------------------------------------------ */

enum AppButtonVariant { primary, soft, ghost, danger }

/// 按钮（`.btn`）：主按钮是蓝紫渐变加一层淡蓝投影，其余为纯色。
///
/// 按下时轻微缩小（`.btn:active`），键盘可用回车 / 空格触发。
class AppButton extends StatefulWidget {
  const AppButton({
    super.key,
    this.label,
    this.child,
    this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.block = false,
    this.tall = false,
    this.small = false,
    this.icon,
    this.autofocus = false,
  }) : assert(
         label != null || child != null,
         'label 与 child 至少提供一个',
       );

  final String? label;
  final Widget? child;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;

  /// 占满一行（`.btn--block`）。
  final bool block;

  /// 48 高、15 号字（`.btn--tall`）。
  final bool tall;

  /// 紧凑尺寸（`.btn--sm`）。
  final bool small;

  /// 文字前的图标名。
  final String? icon;
  final bool autofocus;

  @override
  State<AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<AppButton> {
  final WidgetStatesController _states = WidgetStatesController();
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _states.addListener(_handleStatesChanged);
  }

  void _handleStatesChanged() {
    final bool next = _states.value.contains(WidgetState.pressed);
    if (next == _pressed || !mounted) return;
    setState(() => _pressed = next);
  }

  @override
  void dispose() {
    _states.removeListener(_handleStatesChanged);
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final bool enabled = widget.onPressed != null;
    final bool primary = widget.variant == AppButtonVariant.primary;
    final bool filled =
        enabled && (primary || widget.variant == AppButtonVariant.danger);
    final bool soft = widget.variant == AppButtonVariant.soft;
    final double radius = widget.small ? 10 : 14;
    final double fontSize = widget.tall ? 15 : (widget.small ? 12.5 : 14);
    final EdgeInsets padding = widget.small
        ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
        : const EdgeInsets.symmetric(horizontal: 18, vertical: 11);
    final Color foreground = !enabled
        ? colors.text3
        : filled
        ? (primary || !colors.isDark ? Colors.white : colors.bg)
        : soft
        ? colors.primary
        : colors.text2;
    final Color background = !enabled
        ? colors.surface2
        : switch (widget.variant) {
            AppButtonVariant.primary => colors.primary,
            AppButtonVariant.soft => colors.primarySoft,
            AppButtonVariant.ghost => colors.surface2,
            AppButtonVariant.danger => colors.danger,
          };
    final Color overlay = filled
        ? Colors.white.withValues(alpha: 0.12)
        : colors.primary.withValues(alpha: 0.1);

    final Widget button = TextButton(
      onPressed: widget.onPressed,
      autofocus: widget.autofocus,
      statesController: _states,
      clipBehavior: Clip.antiAlias,
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: widget.small
            ? MaterialTapTargetSize.shrinkWrap
            : MaterialTapTargetSize.padded,
        backgroundColor: filled && primary ? Colors.transparent : background,
        foregroundColor: foreground,
        disabledBackgroundColor: colors.surface2,
        disabledForegroundColor: colors.text3,
        overlayColor: overlay,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
        textStyle: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          height: 1.45,
        ),
      ),
      child: Ink(
        decoration: BoxDecoration(
          gradient: filled && primary ? AppGradients.primary : null,
          color: filled && primary ? null : background,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: widget.tall ? 48 : 0),
          child: Padding(
            padding: padding,
            child: Center(
              widthFactor: widget.block ? null : 1,
              heightFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (widget.icon != null) ...<Widget>[
                    AppIcon(widget.icon!, size: widget.small ? 14 : 16),
                    const SizedBox(width: 6),
                  ],
                  if (widget.label != null)
                    Flexible(
                      child: Text(
                        widget.label!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (widget.child != null) Flexible(child: widget.child!),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    Widget result = AnimatedScale(
      scale: _pressed ? 0.985 : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: filled && primary
              ? <BoxShadow>[
                  BoxShadow(
                    color: const Color(0xFF4C6FFF).withValues(
                      alpha: widget.small ? 0.34 : 0.48,
                    ),
                    offset: Offset(0, widget.small ? 6 : 10),
                    blurRadius: cssBlur(widget.small ? 14 : 22),
                    spreadRadius: widget.small ? -4 : -10,
                  ),
                ]
              : null,
        ),
        child: button,
      ),
    );
    if (widget.block) {
      result = SizedBox(width: double.infinity, child: result);
    }
    return result;
  }
}

/* ------------------------------------------------------------------ */
/* 弹层：确认框 / 底部弹层 / 对话框                                       */
/* ------------------------------------------------------------------ */

/// 遮罩层「点击关闭」的无障碍说明。
String _dismissLabel(BuildContext context) =>
    MaterialLocalizations.of(context).modalBarrierDismissLabel;

/// `.overlay` 里弹层的 popIn 动画：淡入、从 0.94 放大到 1、上浮 8px。
Widget _popInTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  return AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (BuildContext context, Widget? child) {
      final double t = const Cubic(0.2, 0.9, 0.3, 1.15).transform(
        animation.value,
      );
      return Opacity(
        opacity: t.clamp(0.0, 1.0).toDouble(),
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - t)),
          child: Transform.scale(scale: 0.94 + 0.06 * t, child: child),
        ),
      );
    },
  );
}

/// `.dialog` 的面板：圆角 22、向下铺开的大范围柔和投影。
/// 投影要露在面板外面，所以由外层画，裁切只作用在内容上。
/// [maxHeight] 限制的是整个面板（含内边距），和网页版 `box-sizing: border-box` 一致。
Widget _dialogSurface({
  required AppColors colors,
  required EdgeInsetsGeometry padding,
  required Widget child,
  double? maxHeight,
}) {
  const BorderRadius borderRadius = BorderRadius.all(Radius.circular(22));
  return DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: borderRadius,
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.28),
          offset: const Offset(0, 34),
          blurRadius: cssBlur(70),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: borderRadius,
      child: ColoredBox(
        color: colors.surface,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight ?? double.infinity),
          child: Padding(padding: padding, child: child),
        ),
      ),
    ),
  );
}

/// 确认对话框（`.dialog` + `role="alertdialog"`）。
///
/// 点「确定」返回 true；点取消、点遮罩、按 Esc、系统返回键都返回 false。
Future<bool> showAppConfirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirmText = '确定',
  String cancelText = '取消',
  bool danger = false,
}) async {
  final bool? confirmed = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierColor: context.colors.scrim,
    barrierLabel: _dismissLabel(context),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (BuildContext dialogContext, _, _) => _ConfirmDialog(
      title: title,
      message: message,
      confirmText: confirmText,
      cancelText: cancelText,
      danger: danger,
    ),
    transitionBuilder: _popInTransition,
  );
  return confirmed ?? false;
}

class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmText,
    required this.cancelText,
    required this.danger,
  });

  final String title;
  final String? message;
  final String confirmText;
  final String cancelText;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    // 遮罩上下各留 24，面板不能高过它；极矮窗口时避免产生负 maxHeight 断言错误。
    final double maxHeight = math.max(
      0.0,
      (MediaQuery.maybeOf(context)?.size.height ?? double.infinity) - 48,
    );
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      clipBehavior: Clip.none,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      constraints: const BoxConstraints(maxWidth: 340),
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        label: title,
        explicitChildNodes: true,
        child: _dialogSurface(
          colors: colors,
          padding: const EdgeInsets.all(20),
          maxHeight: maxHeight,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 小屏横屏时标题和正文可以滚，按钮始终留在面板里。
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      // 标题已经作为弹层的无障碍名称，这里不再重复念一遍。
                      ExcludeSemantics(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: colors.text,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.16,
                            height: 1.4,
                          ),
                        ),
                      ),
                      if (message != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            message!,
                            style: TextStyle(
                              color: colors.text2,
                              fontSize: 13,
                              letterSpacing: 0,
                              height: 1.6,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: <Widget>[
                  Expanded(
                    child: AppButton(
                      label: cancelText,
                      variant: AppButtonVariant.ghost,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppButton(
                      label: confirmText,
                      variant: danger
                          ? AppButtonVariant.danger
                          : AppButtonVariant.primary,
                      autofocus: true,
                      onPressed: () => Navigator.of(context).pop(true),
                    ),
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

/// 底部弹层（`.sheet`）：最宽 560、在宽屏上居中，从底部滑出。
///
/// [builder] 只负责内容区，把手、标题和关闭按钮由这里统一提供；高度随内容，
/// 最高到窗口的 94%（[isTall] 时 82%），内容区可以直接放 `Expanded` + 滚动视图。
/// 点遮罩、下拉、按 Esc 或系统返回键都会关闭并返回 null。
Future<T?> showAppSheet<T>({
  required BuildContext context,
  String? title,
  String? subtitle,
  bool hideClose = false,
  bool isTall = false,
  String? semanticsLabel,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    barrierColor: context.colors.scrim,
    elevation: 0,
    clipBehavior: Clip.none,
    showDragHandle: false,
    constraints: const BoxConstraints(maxWidth: AppTheme.contentMaxWidth),
    builder: (BuildContext sheetContext) => _SheetPanel(
      title: title,
      subtitle: subtitle,
      hideClose: hideClose,
      isTall: isTall,
      semanticsLabel: semanticsLabel,
      builder: builder,
    ),
  );
}

/// 面板上沿留给投影的空间（`0 -24px 60px` 的阴影大约伸出 30px）。
const double _sheetShadowRoom = 30;

class _SheetPanel extends StatelessWidget {
  const _SheetPanel({
    required this.title,
    required this.subtitle,
    required this.hideClose,
    required this.isTall,
    required this.semanticsLabel,
    required this.builder,
  });

  final String? title;
  final String? subtitle;
  final bool hideClose;
  final bool isTall;
  final String? semanticsLabel;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final double windowHeight =
        MediaQuery.maybeOf(context)?.size.height ?? 0;
    final double cap =
        windowHeight * (isTall ? 0.82 : 0.94) - _sheetShadowRoom;
    final bool showHead = title != null || subtitle != null || !hideClose;

    return Padding(
      padding: const EdgeInsets.only(top: _sheetShadowRoom),
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        label: title ?? semanticsLabel ?? '弹层',
        explicitChildNodes: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(24),
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.22),
                offset: const Offset(0, -24),
                blurRadius: cssBlur(60),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(24),
            ),
            child: SafeArea(
              top: false,
              left: false,
              right: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: cap > 0 ? cap : double.infinity,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const _Grabber(),
                    if (showHead)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 4, 14, 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  if (title != null)
                                    ExcludeSemantics(
                                      child: Text(
                                        title!,
                                        style: TextStyle(
                                          color: colors.text,
                                          fontSize: 17,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: -0.17,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                  if (subtitle != null)
                                    Padding(
                                      padding: EdgeInsets.only(
                                        top: title != null ? 2 : 0,
                                      ),
                                      child: Text(
                                        subtitle!,
                                        style: TextStyle(
                                          color: colors.text3,
                                          fontSize: 11.5,
                                          letterSpacing: 0,
                                          height: 1.5,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (!hideClose) ...<Widget>[
                              const SizedBox(width: 12),
                              _IconButton(
                                icon: 'close',
                                iconSize: 20,
                                tooltip: '关闭',
                                onTap: () => Navigator.of(context).pop(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    Flexible(child: builder(context)),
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

/// `.sheet__grabber`：顶部的小横条。
class _Grabber extends StatelessWidget {
  const _Grabber();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Center(
        child: Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: context.colors.lineStrong,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
    );
  }
}

/// 居中的表单对话框（`.dialog--form`）：最宽 420、最高到窗口的 84%，内容区可滚动。
///
/// [actions] 会等宽排在底部（`.dialog__footer .btn { flex: 1 }`），通常放 [AppButton]。
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required String title,
  required WidgetBuilder builder,
  List<Widget>? actions,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierColor: context.colors.scrim,
    barrierLabel: _dismissLabel(context),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (BuildContext dialogContext, _, _) => _AppDialogPanel(
      title: title,
      builder: builder,
      actions: actions,
    ),
    transitionBuilder: _popInTransition,
  );
}

class _AppDialogPanel extends StatelessWidget {
  const _AppDialogPanel({
    required this.title,
    required this.builder,
    required this.actions,
  });

  final String title;
  final WidgetBuilder builder;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final double windowHeight =
        MediaQuery.maybeOf(context)?.size.height ?? 0;
    final List<Widget> footer = actions ?? const <Widget>[];
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      clipBehavior: Clip.none,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      constraints: const BoxConstraints(maxWidth: 420),
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        label: title,
        explicitChildNodes: true,
        child: _dialogSurface(
          colors: colors,
          padding: const EdgeInsets.all(18),
          maxHeight: windowHeight > 0 ? windowHeight * 0.84 : double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: ExcludeSemantics(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.16,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _IconButton(
                    icon: 'close',
                    iconSize: 18,
                    tooltip: '关闭',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(child: builder(context)),
              ),
              if (footer.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Row(
                    children: <Widget>[
                      for (int i = 0; i < footer.length; i++) ...<Widget>[
                        if (i > 0) const SizedBox(width: 10),
                        Expanded(child: footer[i]),
                      ],
                    ],
                  ),
                ),
              ],
            ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 月份切换                                                             */
/* ------------------------------------------------------------------ */

/// 月份切换（`.month-nav`）：左右翻月，不在本月时多出一个「本月」按钮。
///
/// 默认不能翻到未来，[allowFuture] 为 true 时放开（还款日历用）。
/// [onCard] 为 true 时放在深色渐变卡片里用，配色切成半透明白。
class MonthSwitcher extends StatelessWidget {
  const MonthSwitcher({
    super.key,
    required this.month,
    required this.onChange,
    this.onCard = false,
    this.allowFuture = false,
  });

  final String month;
  final ValueChanged<String> onChange;
  final bool onCard;
  final bool allowFuture;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final String now = currentMonth();
    final bool canNext = allowFuture || month.compareTo(now) < 0;
    final Color arrow = onCard
        ? Colors.white.withValues(alpha: 0.7)
        : colors.text3;
    final Color hover = onCard
        ? Colors.white.withValues(alpha: 0.12)
        : colors.surface2;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _CircleIconButton(
          icon: 'left',
          color: arrow,
          hoverColor: hover,
          tooltip: '上个月',
          onTap: () => onChange(addMonths(month, -1)),
        ),
        const SizedBox(width: 1),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 78),
          child: Text(
            monthLabel(month),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: onCard
                  ? Colors.white.withValues(alpha: 0.82)
                  : colors.text2,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
              height: 1.45,
              fontFeatures: _tabularFigures,
            ),
          ),
        ),
        const SizedBox(width: 1),
        _CircleIconButton(
          icon: 'right',
          color: arrow,
          hoverColor: hover,
          tooltip: '下个月',
          enabled: canNext,
          onTap: () => onChange(addMonths(month, 1)),
        ),
        if (month != now) ...<Widget>[
          const SizedBox(width: 3),
          _MonthResetPill(onCard: onCard, onTap: () => onChange(now)),
        ],
      ],
    );
  }
}

/// `.month-nav__btn`：28×28 的圆形图标按钮。
class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    required this.icon,
    required this.color,
    required this.hoverColor,
    required this.tooltip,
    required this.onTap,
    this.enabled = true,
  });

  final String icon;
  final Color color;
  final Color hoverColor;
  final String tooltip;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final Widget button = Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      onTap: enabled ? onTap : null,
      excludeSemantics: true,
      child: _InkTap(
        shape: const CircleBorder(),
        onTap: enabled ? onTap : null,
        hover: hoverColor,
        highlight: hoverColor,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Center(child: AppIcon(icon, size: 17, color: color)),
        ),
      ),
    );
    return Opacity(
      opacity: enabled ? 1 : 0.28,
      child: enabled ? Tooltip(message: tooltip, child: button) : button,
    );
  }
}

/// `.month-nav__reset`：回到本月的「本月」小胶囊。
class _MonthResetPill extends StatelessWidget {
  const _MonthResetPill({required this.onCard, required this.onTap});

  final bool onCard;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Color overlay = onCard
        ? Colors.white.withValues(alpha: 0.14)
        : colors.primary.withValues(alpha: 0.1);
    return Semantics(
      button: true,
      label: '回到本月',
      onTap: onTap,
      excludeSemantics: true,
      child: _InkTap(
        shape: const StadiumBorder(),
        onTap: onTap,
        hover: overlay,
        highlight: overlay,
        child: Container(
          constraints: const BoxConstraints(minHeight: 32),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: onCard ? Colors.white.withValues(alpha: 0.14) : colors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: onCard ? Colors.white.withValues(alpha: 0.24) : colors.line,
            ),
          ),
          child: Text(
            '本月',
            style: TextStyle(
              color: onCard ? Colors.white : colors.primary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
              height: 1.45,
            ),
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 分段控件                                                             */
/* ------------------------------------------------------------------ */

class SegmentOption<T> {
  const SegmentOption({required this.value, required this.label});

  final T value;
  final String label;
}

/// 分段控件（`.segmented`）：胶囊轨道，选中的那段浮在白色的圆片上。
///
/// 选项多到放不下时可以横向滚动，不会溢出。
class SegmentedControl<T> extends StatelessWidget {
  const SegmentedControl({
    super.key,
    required this.value,
    required this.options,
    required this.onChange,
    this.dense = false,
  });

  final T value;
  final List<SegmentOption<T>> options;
  final ValueChanged<T> onChange;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(dense ? 2 : 3),
      decoration: BoxDecoration(
        color: context.colors.surface2,
        borderRadius: BorderRadius.circular(999),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int i = 0; i < options.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: 2),
              _SegmentItem<T>(
                option: options[i],
                selected: options[i].value == value,
                dense: dense,
                onTap: () => onChange(options[i].value),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SegmentItem<T> extends StatelessWidget {
  const _SegmentItem({
    required this.option,
    required this.selected,
    required this.dense,
    required this.onTap,
  });

  final SegmentOption<T> option;
  final bool selected;
  final bool dense;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      child: _InkTap(
        shape: const StadiumBorder(),
        onTap: onTap,
        hover: colors.text.withValues(alpha: 0.04),
        highlight: colors.text.withValues(alpha: 0.06),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: dense
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 4)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            boxShadow: selected
                ? <BoxShadow>[
                    BoxShadow(
                      color: const Color(0xFF111827).withValues(alpha: 0.1),
                      offset: const Offset(0, 1),
                      blurRadius: cssBlur(3),
                    ),
                  ]
                : null,
          ),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 180),
            style: TextStyle(
              color: selected ? colors.text : colors.text3,
              fontSize: dense ? 12 : 12.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
              height: 1.45,
            ),
            child: Text(option.label, maxLines: 1),
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 进度条                                                               */
/* ------------------------------------------------------------------ */

/// 进度条（`.progress`）：[value] 取 0 到 100，变化时用 0.35 秒过渡。
///
/// [danger] 换成红色渐变，[color] 指定纯色；放在深色卡片上时用 [trackColor] 换掉浅色轨道。
class AppProgressBar extends StatelessWidget {
  const AppProgressBar({
    super.key,
    required this.value,
    this.danger = false,
    this.color,
    this.trackColor,
    this.height = 7,
  });

  final double value;
  final bool danger;
  final Color? color;
  final Color? trackColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final double percent = value.isNaN
        ? 0
        : value.clamp(0.0, 100.0).toDouble() / 100;
    final Decoration fill = BoxDecoration(
      color: danger ? null : color,
      gradient: danger
          ? AppGradients.progressDanger
          : (color == null ? AppGradients.progress : null),
      borderRadius: BorderRadius.circular(999),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: percent, end: percent),
      duration: const Duration(milliseconds: 350),
      curve: Curves.ease,
      builder: (BuildContext context, double t, Widget? _) => Container(
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: trackColor ?? colors.surface2,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: t,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: fill,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 空状态                                                               */
/* ------------------------------------------------------------------ */

/// 空状态（`.empty`）：图标、标题、一行提示，可选一个「软」按钮。
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.hint,
    this.action,
    this.onAction,
  });

  final String icon;
  final String title;
  final String? hint;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 32, 16, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 62,
            height: 62,
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: colors.primarySoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Center(
              child: AppIcon(icon, size: 30, color: colors.primary),
            ),
          ),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.text,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
              height: 1.45,
            ),
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 250),
                child: Text(
                  hint!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.text3,
                    fontSize: 12,
                    letterSpacing: 0,
                    height: 1.6,
                  ),
                ),
              ),
            ),
          if (action != null && onAction != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: AppButton(
                label: action,
                variant: AppButtonVariant.soft,
                onPressed: onAction,
              ),
            ),
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 开关                                                                 */
/* ------------------------------------------------------------------ */

/// 开关（`.switch`）：42×25 的胶囊，滑块带一点回弹。
class AppToggle extends StatefulWidget {
  const AppToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  /// 没有可见文字说明时传给读屏的名称。
  final String? semanticLabel;

  @override
  State<AppToggle> createState() => _AppToggleState();
}

class _AppToggleState extends State<AppToggle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curve;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      value: widget.value ? 1 : 0,
    );
    _curve = CurvedAnimation(
      parent: _controller,
      curve: const Cubic(0.3, 0.8, 0.3, 1.2),
    );
  }

  @override
  void didUpdateWidget(AppToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) {
      if (widget.value) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleTap() => widget.onChanged?.call(!widget.value);

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final bool enabled = widget.onChanged != null;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Semantics(
        toggled: widget.value,
        enabled: enabled,
        label: widget.semanticLabel,
        onTap: enabled ? _handleTap : null,
        excludeSemantics: true,
        child: _InkTap(
          shape: const StadiumBorder(),
          onTap: enabled ? _handleTap : null,
          hover: colors.text.withValues(alpha: 0.05),
          highlight: colors.text.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
            child: AnimatedBuilder(
              animation: _curve,
              builder: (BuildContext context, Widget? child) {
                final double t = _curve.value;
                return Container(
                  width: 42,
                  height: 25,
                  decoration: BoxDecoration(
                    color: Color.lerp(colors.surface2, colors.primary, t),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Color.lerp(colors.lineStrong, colors.primary, t)!,
                    ),
                  ),
                  child: Stack(
                    children: <Widget>[
                      Positioned(left: 3 + 17 * t, top: 2.5, child: child!),
                    ],
                  ),
                );
              },
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      offset: const Offset(0, 1),
                      blurRadius: cssBlur(3),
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

/* ------------------------------------------------------------------ */
/* 金额输入                                                             */
/* ------------------------------------------------------------------ */

final RegExp _amountValid = RegExp(r'^\d{0,10}(?:\.\d{0,2})?$');

/// 只放行「纯数字 + 至多一个小数点 + 两位小数」的输入，和网页版的正则一致。
class _AmountInputFormatter extends TextInputFormatter {
  const _AmountInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (_amountValid.hasMatch(newValue.text)) {
      return newValue;
    }
    return oldValue;
  }
}

final List<TextInputFormatter> _amountFormatters = <TextInputFormatter>[
  FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
  const _AmountInputFormatter(),
];

/// 金额输入（`.amount-field`）：带 ¥ 前缀的大号数字输入框，最多两位小数。
///
/// [controller] 由调用方持有和释放。
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.controller,
    this.placeholder = '0.00',
    this.autofocus = false,
    this.onChanged,
  });

  final TextEditingController controller;
  final String placeholder;
  final bool autofocus;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    const TextStyle number = TextStyle(
      fontSize: 30,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.6,
      height: 1.45,
      fontFeatures: _tabularFigures,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: <Widget>[
          Text(
            '¥',
            style: TextStyle(
              color: colors.text3,
              fontSize: 20,
              fontWeight: FontWeight.w600,
              height: 1,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              label: '金额',
              child: TextField(
                controller: controller,
                autofocus: autofocus,
                onChanged: onChanged,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: _amountFormatters,
                style: number.copyWith(color: colors.text),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                  filled: false,
                  hintText: placeholder,
                  hintStyle: number.copyWith(
                    color: colors.text3.withValues(alpha: 0.6),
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

/* ------------------------------------------------------------------ */
/* 卡片                                                                 */
/* ------------------------------------------------------------------ */

/// 卡片（`.card`）：`surface` 底、圆角 18、一圈发丝线和很淡的投影，默认内边距 16。
///
/// 给了 [onTap] 就可以整卡点击（例如周期账单行），悬停 / 按下铺一层 `surface-2`。
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.radius = 18,
    this.color,
    this.onTap,
  });

  final Widget? child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Color surface = color ?? colors.surface;
    final BorderRadius borderRadius = BorderRadius.circular(radius);
    final Widget content = Padding(padding: padding, child: child);
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: colors.shadowSm,
        ),
        child: Material(
          color: surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: borderRadius,
            side: BorderSide(color: colors.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: onTap == null
              ? content
              : _InkTap(
                  shape: RoundedRectangleBorder(
                    borderRadius: borderRadius,
                  ),
                  onTap: onTap,
                  hover: colors.text.withValues(alpha: 0.03),
                  highlight: colors.surface2,
                  child: content,
                ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 虚线边框                                                             */
/* ------------------------------------------------------------------ */

/// 虚线边框（CSS `border-style: dashed`）。
///
/// Flutter 没有内置虚线，这里沿「跑道形」轮廓画短划：胶囊形的内容得到虚线描边，
/// 很扁的矩形（高度 1）则得到一条虚线分割线。
/// 它是 `OutlinedBorder`，要放进 `ShapeDecoration`（或 `Material.shape`），
/// 不能直接当作 `BoxDecoration.border`。
class DashedBorder extends StadiumBorder {
  const DashedBorder({
    required super.side,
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
  DashedBorder copyWith({BorderSide? side}) => DashedBorder(
    side: side ?? this.side,
    dashLength: dashLength,
    gapLength: gapLength,
  );

  @override
  ShapeBorder scale(double t) => DashedBorder(
    side: side.scale(t),
    dashLength: dashLength * t,
    gapLength: gapLength * t,
  );
}

/* ------------------------------------------------------------------ */
/* 标签 chips                                                           */
/* ------------------------------------------------------------------ */

const Duration _chipMotion = Duration(milliseconds: 160);

/// 可选中的胶囊标签（`.chip`）：账户、分类、快捷金额这类单选场景。
///
/// [icon] 是文字前的图标名，[trailing] 是文字后的内容（通常是余额）；
/// [active] 选中、[muted] 半透明（已归档）、[dashed] 虚线描边（「新建」或推荐项）。
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    this.icon,
    this.trailing,
    this.active = false,
    this.muted = false,
    this.dashed = false,
    this.small = false,
    this.onTap,
  });

  final String label;
  final String? icon;
  final Widget? trailing;
  final bool active;
  final bool muted;
  final bool dashed;
  final bool small;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Color foreground = active
        ? (colors.isDark ? colors.bg : Colors.white)
        : colors.text2;
    final Color background = active
        ? colors.primary
        : (dashed ? Colors.transparent : colors.surface);
    // Flutter 3.47 起 OutlinedBorder 不再是 BoxBorder，所以这里用 ShapeDecoration。
    final ShapeBorder border;
    if (active) {
      border = const StadiumBorder(side: BorderSide(color: Colors.transparent));
    } else if (dashed) {
      border = DashedBorder(side: BorderSide(color: colors.line));
    } else {
      border = StadiumBorder(side: BorderSide(color: colors.line));
    }
    // 网页版：.chip.is-muted 0.4，选中且归档的 0.55（保证还能看出选中）。
    final double opacity = !muted ? 1 : (active ? 0.55 : 0.4);

    // 纯文本的 trailing 当作 .chip__value 来排样式；调用方自己带了样式的原样保留。
    final Widget? value = switch (trailing) {
      null => null,
      final Text text when text.style == null => DefaultTextStyle.merge(
        style: TextStyle(
          color: active
              ? Colors.white.withValues(alpha: 0.7)
              : colors.text3,
          fontSize: 11,
          letterSpacing: 0,
          height: 1.45,
          fontFeatures: _tabularFigures,
        ),
        child: text,
      ),
      final Widget widget => widget,
    };

    Widget chip = AnimatedContainer(
      duration: _chipMotion,
      padding: small
          ? const EdgeInsets.symmetric(horizontal: 10, vertical: 5)
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: ShapeDecoration(
        color: background,
        shape: border,
        shadows: active
            ? <BoxShadow>[
                BoxShadow(
                  color: const Color(0xFF4C6FFF).withValues(alpha: 0.9),
                  offset: const Offset(0, 8),
                  blurRadius: cssBlur(16),
                  spreadRadius: -9,
                ),
              ]
            : null,
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: foreground),
        child: AnimatedDefaultTextStyle(
          duration: _chipMotion,
          style: TextStyle(
            color: foreground,
            fontSize: small ? 12 : 12.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 0,
            height: 1.45,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                AppIcon(icon!, size: small ? 13 : 15),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (value != null) ...<Widget>[
                const SizedBox(width: 5),
                value,
              ],
            ],
          ),
        ),
      ),
    );
    if (onTap != null) {
      chip = Semantics(
        button: true,
        selected: active,
        child: _InkTap(
          shape: const StadiumBorder(),
          onTap: onTap,
          hover: colors.text.withValues(alpha: 0.04),
          highlight: active
              ? Colors.white.withValues(alpha: 0.12)
              : colors.text.withValues(alpha: 0.07),
          child: chip,
        ),
      );
    }
    return Opacity(opacity: opacity, child: chip);
  }
}

/// 小状态标签（`.tag`）：「已归档」「超支」这类一行里的小标记。
///
/// 只给 [color] 不给 [backgroundColor] 时，底色自动取该色的 14%（等同网页版的 `color-mix`）。
class AppTag extends StatelessWidget {
  const AppTag({
    super.key,
    required this.text,
    this.color,
    this.backgroundColor,
  });

  final String text;
  final Color? color;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color:
            backgroundColor ??
            (color != null
                ? color!.withValues(alpha: 0.14)
                : colors.surface2),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color ?? colors.text3,
          fontSize: 10,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          height: 1.45,
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 渐变主视觉卡片                                                        */
/* ------------------------------------------------------------------ */

/// 深靛蓝渐变卡片（`.balance-card`）：首页余额、净资产、负债、月度小结的头部都用它。
///
/// 文字和图标默认是白色；放进去的 [MonthSwitcher] 记得开 `onCard`。
class GradientHeroCard extends StatelessWidget {
  const GradientHeroCard({
    super.key,
    this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    this.radius = 26,
  });

  final Widget? child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final BorderRadius borderRadius = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF23264A).withValues(alpha: 0.95),
            offset: const Offset(0, 22),
            blurRadius: cssBlur(40),
            spreadRadius: -26,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Material(
          type: MaterialType.transparency,
          child: DecoratedBox(
            decoration: const BoxDecoration(gradient: AppGradients.hero),
            child: Stack(
              children: <Widget>[
                const Positioned.fill(
                  child: RepaintBoundary(child: _HeroOrbs()),
                ),
                Padding(
                  padding: padding,
                  child: IconTheme.merge(
                    data: const IconThemeData(color: Colors.white),
                    child: DefaultTextStyle.merge(
                      style: const TextStyle(color: Colors.white),
                      child: child ?? const SizedBox.shrink(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `.balance-card__glow`：两团柔光，蓝色贴右上角外、紫色贴左下角外。
class _HeroOrbs extends StatelessWidget {
  const _HeroOrbs();

  @override
  Widget build(BuildContext context) {
    return const Stack(
      children: <Widget>[
        Positioned(
          top: -80,
          right: -50,
          child: _Orb(size: 180, color: Color(0xFF5B7BFF), opacity: 0.5),
        ),
        Positioned(
          bottom: -80,
          left: -50,
          child: _Orb(size: 150, color: Color(0xFFA855F7), opacity: 0.3),
        ),
      ],
    );
  }
}

class _Orb extends StatelessWidget {
  const _Orb({
    required this.size,
    required this.color,
    required this.opacity,
  });

  final double size;
  final Color color;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity,
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 13, sigmaY: 13),
        child: SizedBox(
          width: size,
          height: size,
          child: DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
        ),
      ),
    );
  }
}
