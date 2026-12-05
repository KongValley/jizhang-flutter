/// 设计系统：设计令牌（与 PWA 的 `styles.css` / `v2.css` 保持 1:1）与明暗主题。
///
/// 颜色、阴影、渐变等视觉规范全部来自 Web 版 `src/styles.css` 与 `src/v2.css`。
/// 页面和组件请一律通过 `context.colors` 取色，不要散落硬编码色值。
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 构造随主题明暗同步的透明边到边系统栏样式。
SystemUiOverlayStyle systemUiOverlayStyleFor(Brightness brightness) {
  final bool isDark = brightness == Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
    statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness:
        isDark ? Brightness.light : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );
}

/// 解析十六进制颜色（`#rgb` / `#rrggbb` / `#aarrggbb`，`#` 可省略，大小写不敏感）。
///
/// 分类颜色等来自用户数据、格式不受控；解析失败时返回 [fallback]。
Color parseHexColor(String hex, [Color fallback = const Color(0xFF94A3B8)]) {
  var source = hex.trim();
  if (source.isEmpty) {
    return fallback;
  }
  if (source.startsWith('#')) {
    source = source.substring(1);
  } else if (source.length > 2 && source[0] == '0' && (source[1] == 'x' || source[1] == 'X')) {
    source = source.substring(2);
  }
  if (source.length == 3) {
    source = '${source[0]}${source[0]}${source[1]}${source[1]}${source[2]}${source[2]}';
  }
  if (source.length == 6) {
    source = 'ff$source';
  }
  if (source.length != 8) {
    return fallback;
  }
  final int? value = int.tryParse(source, radix: 16);
  return value == null ? fallback : Color(value);
}

/// 把 CSS 的模糊半径（`box-shadow` / `filter: blur()`）换算成 Flutter 的 `blurRadius`。
///
/// 两者对「模糊半径」的定义不同：CSS 的半径 r 对应 σ = r / 2，
/// Flutter 的 blurRadius r 对应 σ = 0.57735 × r + 0.5，直接套用会比网页版更糊。
double cssBlur(double cssRadius) {
  if (cssRadius <= 1) {
    return 0;
  }
  return (cssRadius - 1) / 1.1547005;
}

/// CSS `linear-gradient(<angle>deg, ...)` 的等价实现。
///
/// 角度从正上方起顺时针度量，渐变线穿过区域中心。Flutter 的 [LinearGradient] 用相对对齐
/// 描述起止点，在非正方形区域上直接套角度会让方向失真，所以这里在 [createShader] 里
/// 按实际尺寸计算。
class CssLinearGradient extends Gradient {
  const CssLinearGradient({
    required this.angle,
    required super.colors,
    super.stops,
  });

  /// 渐变方向，单位为度，含义与 CSS 一致。
  final double angle;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) {
    final double radians = angle * math.pi / 180;
    final double dx = math.sin(radians);
    final double dy = -math.cos(radians);
    final Offset center = rect.center;
    final double halfLength =
        (rect.width * dx.abs() + rect.height * dy.abs()) / 2;
    final Offset delta = Offset(dx * halfLength, dy * halfLength);
    return ui.Gradient.linear(
      center - delta,
      center + delta,
      colors,
      stops,
      TileMode.clamp,
    );
  }

  @override
  CssLinearGradient scale(double factor) => CssLinearGradient(
    angle: angle,
    colors: [
      for (final Color color in colors)
        color.withValues(alpha: color.a * factor),
    ],
    stops: stops,
  );

  @override
  CssLinearGradient withOpacity(double opacity) => CssLinearGradient(
    angle: angle,
    colors: [
      for (final Color color in colors) color.withValues(alpha: opacity),
    ],
    stops: stops,
  );
}

/// 设计稿里反复出现的渐变，角度与色值均来自 `styles.css` / `v2.css`。
abstract final class AppGradients {
  /// `.btn--primary`
  static const CssLinearGradient primary = CssLinearGradient(
    angle: 135,
    colors: [Color(0xFF3E5CE6), Color(0xFF5D4AE2)],
  );

  /// `.fab`
  static const CssLinearGradient fab = CssLinearGradient(
    angle: 140,
    colors: [Color(0xFF5B7BFF), Color(0xFF7C5CFF)],
  );

  /// `.balance-card`
  static const CssLinearGradient hero = CssLinearGradient(
    angle: 148,
    colors: [Color(0xFF1F2942), Color(0xFF2A2348), Color(0xFF3A2B5E)],
    stops: [0, 0.55, 1],
  );

  /// `.progress i`
  static const CssLinearGradient progress = CssLinearGradient(
    angle: 90,
    colors: [Color(0xFF5B7BFF), Color(0xFF8B5CF6)],
  );

  /// `.progress--danger i`
  static const CssLinearGradient progressDanger = CssLinearGradient(
    angle: 90,
    colors: [Color(0xFFFB7185), Color(0xFFEF4444)],
  );
}

/// 设计令牌：全部颜色随明暗主题切换，取值与 `styles.css` 的 CSS 变量一一对应。
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bg,
    required this.bgOuter,
    required this.surface,
    required this.surface2,
    required this.text,
    required this.text2,
    required this.text3,
    required this.line,
    required this.lineStrong,
    required this.primary,
    required this.primary600,
    required this.primarySoft,
    required this.income,
    required this.expense,
    required this.danger,
    required this.warn,
    required this.chartExpense,
    required this.chartIncome,
    required this.chartAsset,
    required this.chartLiability,
    this.isDark = false,
  });

  /// 页面背景（`--bg`）。
  final Color bg;

  /// 桌面端宽屏下，560 列之外的背景（`--bg-outer`）。
  final Color bgOuter;

  /// 卡片、弹层的背景（`--surface`）。
  final Color surface;

  /// 次级背景：输入框、分段控件轨道、ghost 按钮（`--surface-2`）。
  final Color surface2;

  final Color text;
  final Color text2;
  final Color text3;
  final Color line;
  final Color lineStrong;
  final Color primary;
  final Color primary600;

  /// 主色的浅底（`--primary-soft`）。
  final Color primarySoft;
  final Color income;
  final Color expense;
  final Color danger;
  final Color warn;
  final Color chartExpense;
  final Color chartIncome;
  final Color chartAsset;
  final Color chartLiability;

  /// 是否为深色主题。
  final bool isDark;

  static const AppColors light = AppColors(
    bg: Color(0xFFF3F4F8),
    bgOuter: Color(0xFFE8EAF1),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF4F5F9),
    text: Color(0xFF14161C),
    text2: Color(0xFF5C6472),
    text3: Color(0xFF666E7C),
    line: Color(0xFFEDEFF4),
    lineStrong: Color(0xFFE1E4EB),
    primary: Color(0xFF3E5CE6),
    primary600: Color(0xFF2F4AD4),
    primarySoft: Color(0xFFECEFFF),
    income: Color(0xFF087B54),
    expense: Color(0xFFCE2C43),
    danger: Color(0xFFCF2E3A),
    warn: Color(0xFF9A5A00),
    chartExpense: Color(0xFFF0798C),
    chartIncome: Color(0xFF35C79A),
    chartAsset: Color(0xFF5B7BFF),
    chartLiability: Color(0xFFF0798C),
  );

  static const AppColors dark = AppColors(
    bg: Color(0xFF0E1015),
    bgOuter: Color(0xFF07080B),
    surface: Color(0xFF171A21),
    surface2: Color(0xFF1E222B),
    text: Color(0xFFF1F3F8),
    text2: Color(0xFFA3ABBA),
    text3: Color(0xFF8690A2),
    line: Color(0xFF242935),
    lineStrong: Color(0xFF2E3442),
    primary: Color(0xFF7089FF),
    primary600: Color(0xFF5F7BFF),
    primarySoft: Color(0xFF1D2745),
    income: Color(0xFF35D399),
    expense: Color(0xFFFB7185),
    danger: Color(0xFFF87171),
    warn: Color(0xFFF5B64A),
    chartExpense: Color(0xFFFB7185),
    chartIncome: Color(0xFF34D399),
    chartAsset: Color(0xFF7089FF),
    chartLiability: Color(0xFFFB7185),
    isDark: true,
  );

  /// 弹层遮罩（`.overlay`：rgba(9, 11, 17, 0.44)）。
  Color get scrim => const Color(0x70090B11);

  /// `--shadow-sm`：卡片、列表容器。
  List<BoxShadow> get shadowSm => isDark
      ? <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            offset: const Offset(0, 1),
            blurRadius: cssBlur(2),
          ),
        ]
      : <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF111827).withValues(alpha: 0.04),
            offset: const Offset(0, 1),
            blurRadius: cssBlur(2),
          ),
          BoxShadow(
            color: const Color(0xFF111827).withValues(alpha: 0.18),
            offset: const Offset(0, 6),
            blurRadius: cssBlur(16),
            spreadRadius: -12,
          ),
        ];

  /// `--shadow`：浮层、提示条。
  List<BoxShadow> get shadow => isDark
      ? <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            offset: const Offset(0, 2),
            blurRadius: cssBlur(6),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            offset: const Offset(0, 18),
            blurRadius: cssBlur(40),
          ),
        ]
      : <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF111827).withValues(alpha: 0.04),
            offset: const Offset(0, 2),
            blurRadius: cssBlur(6),
          ),
          BoxShadow(
            color: const Color(0xFF111827).withValues(alpha: 0.07),
            offset: const Offset(0, 16),
            blurRadius: cssBlur(36),
          ),
        ];

  @override
  AppColors copyWith({
    Color? bg,
    Color? bgOuter,
    Color? surface,
    Color? surface2,
    Color? text,
    Color? text2,
    Color? text3,
    Color? line,
    Color? lineStrong,
    Color? primary,
    Color? primary600,
    Color? primarySoft,
    Color? income,
    Color? expense,
    Color? danger,
    Color? warn,
    Color? chartExpense,
    Color? chartIncome,
    Color? chartAsset,
    Color? chartLiability,
    bool? isDark,
  }) {
    return AppColors(
      bg: bg ?? this.bg,
      bgOuter: bgOuter ?? this.bgOuter,
      surface: surface ?? this.surface,
      surface2: surface2 ?? this.surface2,
      text: text ?? this.text,
      text2: text2 ?? this.text2,
      text3: text3 ?? this.text3,
      line: line ?? this.line,
      lineStrong: lineStrong ?? this.lineStrong,
      primary: primary ?? this.primary,
      primary600: primary600 ?? this.primary600,
      primarySoft: primarySoft ?? this.primarySoft,
      income: income ?? this.income,
      expense: expense ?? this.expense,
      danger: danger ?? this.danger,
      warn: warn ?? this.warn,
      chartExpense: chartExpense ?? this.chartExpense,
      chartIncome: chartIncome ?? this.chartIncome,
      chartAsset: chartAsset ?? this.chartAsset,
      chartLiability: chartLiability ?? this.chartLiability,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  AppColors lerp(covariant ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors || identical(this, other)) {
      return this;
    }
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      bg: mix(bg, other.bg),
      bgOuter: mix(bgOuter, other.bgOuter),
      surface: mix(surface, other.surface),
      surface2: mix(surface2, other.surface2),
      text: mix(text, other.text),
      text2: mix(text2, other.text2),
      text3: mix(text3, other.text3),
      line: mix(line, other.line),
      lineStrong: mix(lineStrong, other.lineStrong),
      primary: mix(primary, other.primary),
      primary600: mix(primary600, other.primary600),
      primarySoft: mix(primarySoft, other.primarySoft),
      income: mix(income, other.income),
      expense: mix(expense, other.expense),
      danger: mix(danger, other.danger),
      warn: mix(warn, other.warn),
      chartExpense: mix(chartExpense, other.chartExpense),
      chartIncome: mix(chartIncome, other.chartIncome),
      chartAsset: mix(chartAsset, other.chartAsset),
      chartLiability: mix(chartLiability, other.chartLiability),
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

/// `context.colors`：取当前主题的设计令牌。
///
/// 主题里没有挂 [AppColors] 时（例如别人用裸 `ThemeData` 写的测试），按亮度回退到内置配色，
/// 这样组件不会因为主题没配好而直接崩掉。
extension AppColorsContext on BuildContext {
  AppColors get colors {
    final AppColors? colors = Theme.of(this).extension<AppColors>();
    if (colors != null) {
      return colors;
    }
    return Theme.of(this).brightness == Brightness.dark
        ? AppColors.dark
        : AppColors.light;
  }
}

/// 应用主题：Material 3 + [AppColors] 设计令牌。
class AppTheme {
  const AppTheme._();

  /// 中文字体回退链。
  ///
  /// 不指定主字体，拉丁字符与数字交给平台默认字体（Windows 上是 Segoe UI，Android 上是
  /// Roboto），中文依次尝试系统里的苹方、微软雅黑、思源黑体，都找不到时由系统兜底。
  static const List<String> fontFallback = <String>[
    'PingFang SC',
    'Microsoft YaHei',
    'Noto Sans SC',
  ];

  /// 内容区最大宽度：桌面端居中的单列布局，手机上占满。
  static const double contentMaxWidth = 560;

  static final ThemeData _light = _build(AppColors.light);
  static final ThemeData _dark = _build(AppColors.dark);

  static ThemeData light() => _light;

  static ThemeData dark() => _dark;

  static ThemeData _build(AppColors colors) {
    final bool dark = colors.isDark;
    final Color onAccent = dark ? colors.bg : Colors.white;
    final ColorScheme scheme = ColorScheme(
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: colors.primary,
      onPrimary: onAccent,
      primaryContainer: colors.primarySoft,
      onPrimaryContainer: colors.primary,
      secondary: colors.primary,
      onSecondary: onAccent,
      secondaryContainer: colors.primarySoft,
      onSecondaryContainer: colors.primary,
      tertiary: const Color(0xFF8B5CF6),
      onTertiary: Colors.white,
      error: colors.danger,
      onError: onAccent,
      errorContainer: Color.lerp(colors.surface, colors.danger, 0.14),
      onErrorContainer: colors.danger,
      surface: colors.surface,
      onSurface: colors.text,
      onSurfaceVariant: colors.text2,
      surfaceDim: colors.bg,
      surfaceBright: colors.surface,
      surfaceContainerLowest: colors.surface,
      surfaceContainerLow: colors.surface,
      surfaceContainer: colors.surface2,
      surfaceContainerHigh: colors.surface2,
      surfaceContainerHighest: colors.surface2,
      outline: colors.lineStrong,
      outlineVariant: colors.line,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: dark ? colors.text : const Color(0xFF161A22),
      onInverseSurface: dark ? colors.surface : Colors.white,
      inversePrimary: colors.primary,
      surfaceTint: Colors.transparent,
    );

    final Color inkOverlay = colors.primary.withValues(alpha: 0.1);
    const RoundedRectangleBorder buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(14)),
    );
    const TextStyle buttonText = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      height: 1.45,
    );
    const EdgeInsets buttonPadding = EdgeInsets.symmetric(
      horizontal: 18,
      vertical: 11,
    );
    final OutlineInputBorder fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: colors.line),
    );

    final ThemeData base = ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      colorScheme: scheme,
      extensions: <ThemeExtension<dynamic>>[colors],
      scaffoldBackgroundColor: colors.bg,
      canvasColor: colors.bg,
      cardColor: colors.surface,
      dividerColor: colors.line,
      fontFamilyFallback: fontFallback,
      iconTheme: IconThemeData(color: colors.text, size: 22),
      splashColor: inkOverlay,
      highlightColor: inkOverlay,
      hoverColor: colors.primary.withValues(alpha: 0.06),
      focusColor: colors.primary.withValues(alpha: 0.14),
      dividerTheme: DividerThemeData(
        color: colors.line,
        thickness: 1,
        space: 1,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.primary,
        selectionColor: colors.primary.withValues(alpha: 0.26),
        selectionHandleColor: colors.primary,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          color: const Color(0xF2161A22),
          borderRadius: BorderRadius.circular(8),
          border: dark ? Border.all(color: colors.lineStrong) : null,
        ),
        textStyle: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          letterSpacing: 0,
          height: 1.4,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xF0161A22),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          height: 1.45,
        ),
        shape: const StadiumBorder(),
        elevation: 0,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: colors.text,
        systemOverlayStyle: systemUiOverlayStyleFor(
          dark ? Brightness.dark : Brightness.light,
        ),
        titleTextStyle: TextStyle(
          color: colors.text,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.17,
          height: 1.35,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: onAccent,
          disabledBackgroundColor: colors.surface2,
          disabledForegroundColor: colors.text3,
          overlayColor: onAccent.withValues(alpha: 0.12),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: buttonPadding,
          minimumSize: Size.zero,
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.surface2,
          foregroundColor: colors.text2,
          disabledBackgroundColor: colors.surface2,
          disabledForegroundColor: colors.text3,
          overlayColor: inkOverlay,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: buttonPadding,
          minimumSize: Size.zero,
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.text,
          disabledForegroundColor: colors.text3,
          overlayColor: inkOverlay,
          side: BorderSide(color: colors.lineStrong),
          padding: buttonPadding,
          minimumSize: Size.zero,
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.primary,
          disabledForegroundColor: colors.text3,
          overlayColor: inkOverlay,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: Size.zero,
          shape: buttonShape,
          textStyle: buttonText.copyWith(fontSize: 13),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: colors.text2,
          disabledForegroundColor: colors.text3,
          overlayColor: inkOverlay,
          iconSize: 22,
          padding: const EdgeInsets.all(7),
          minimumSize: const Size(36, 36),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: WidgetStateColor.resolveWith(
          (Set<WidgetState> states) =>
              states.contains(WidgetState.focused)
                  ? colors.surface
                  : colors.surface2,
        ),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: colors.primary),
        ),
        errorBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: colors.danger),
        ),
        focusedErrorBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: colors.danger),
        ),
        hintStyle: TextStyle(
          color: colors.text3,
          fontSize: 15,
          letterSpacing: 0,
          height: 1.45,
        ),
        labelStyle: TextStyle(
          color: colors.text3,
          fontSize: 15,
          letterSpacing: 0,
          height: 1.45,
        ),
        errorStyle: TextStyle(
          color: colors.danger,
          fontSize: 11.5,
          letterSpacing: 0,
          height: 1.4,
        ),
        prefixIconColor: colors.text3,
        suffixIconColor: colors.text3,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(22)),
        ),
        titleTextStyle: TextStyle(
          color: colors.text,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.16,
          height: 1.4,
        ),
        contentTextStyle: TextStyle(
          color: colors.text2,
          fontSize: 13,
          letterSpacing: 0,
          height: 1.6,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        modalBackgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        modalElevation: 0,
        elevation: 0,
        shadowColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        constraints: const BoxConstraints(maxWidth: contentMaxWidth),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colors.text2,
        titleTextStyle: TextStyle(
          color: colors.text,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          height: 1.45,
        ),
        subtitleTextStyle: TextStyle(
          color: colors.text3,
          fontSize: 11.5,
          letterSpacing: 0,
          height: 1.5,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.primary,
        linearTrackColor: colors.surface2,
        circularTrackColor: Colors.transparent,
      ),
    );

    // 正文 14px / 行高 1.45 对齐网页版；Material 3 给正文和标签加的正字距对中文不友好，统一归零。
    final TextTheme text = base.textTheme;
    return base.copyWith(
      textTheme: text.copyWith(
        headlineSmall: text.headlineSmall?.copyWith(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.72,
          height: 1.25,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.44,
          height: 1.3,
        ),
        titleMedium: text.titleMedium?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.17,
          height: 1.35,
        ),
        titleSmall: text.titleSmall?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.15,
          height: 1.35,
        ),
        bodyLarge: text.bodyLarge?.copyWith(letterSpacing: 0, height: 1.45),
        bodyMedium: text.bodyMedium?.copyWith(letterSpacing: 0, height: 1.45),
        bodySmall: text.bodySmall?.copyWith(letterSpacing: 0, height: 1.45),
        labelLarge: text.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          height: 1.45,
        ),
        labelMedium: text.labelMedium?.copyWith(letterSpacing: 0, height: 1.45),
        labelSmall: text.labelSmall?.copyWith(letterSpacing: 0, height: 1.45),
      ),
    );
  }
}
