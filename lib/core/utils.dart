import 'dart:math';

const List<String> _weekdays = ['日', '一', '二', '三', '四', '五', '六'];
final Random _rng = Random.secure();

String pad2(int n) => n.toString().padLeft(2, '0');

String stripUtf8Bom(String content) =>
    content.startsWith('\uFEFF') ? content.substring(1) : content;

int roundDiv(int numerator, int denominator) {
  if (denominator <= 0) return 0;
  return (numerator / denominator).round();
}

int roundPct(int part, int total) {
  if (total <= 0) return 0;
  return ((part / total) * 100).round();
}

final RegExp _strictDateRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final RegExp _strictMonthRe = RegExp(r'^\d{4}-\d{2}$');

bool isValidDateKey(String value) {
  if (!_strictDateRe.hasMatch(value)) return false;
  final y = int.parse(value.substring(0, 4));
  final m = int.parse(value.substring(5, 7));
  final d = int.parse(value.substring(8, 10));
  if (m < 1 || m > 12 || d < 1 || d > 31) return false;
  final dt = DateTime(y, m, d);
  return dt.year == y && dt.month == m && dt.day == d;
}

bool isValidMonthKey(String value) {
  if (!_strictMonthRe.hasMatch(value)) return false;
  final m = int.parse(value.substring(5, 7));
  return m >= 1 && m <= 12;
}

String uid([String prefix = '']) {
  const chars = '0123456789abcdef';
  final buf = StringBuffer(prefix);
  for (var i = 0; i < 12; i++) {
    buf.write(chars[_rng.nextInt(chars.length)]);
  }
  return buf.toString();
}

/* ---------- 日期 ---------- */

String todayKey([DateTime? d]) {
  final dt = d ?? DateTime.now();
  return '${dt.year}-${pad2(dt.month)}-${pad2(dt.day)}';
}

String currentMonth([DateTime? d]) => todayKey(d).substring(0, 7);

({int y, int m}) parseMonth(String month) {
  final parts = month.split('-');
  return (y: int.parse(parts[0]), m: int.parse(parts[1]));
}

String addMonths(String month, int delta) {
  final (:y, :m) = parseMonth(month);
  final dt = DateTime(y, m + delta, 1);
  return '${dt.year}-${pad2(dt.month)}';
}

String monthLabel(String month) {
  final (:y, :m) = parseMonth(month);
  return '$y年$m月';
}

String shortMonthLabel(String month) => '${parseMonth(month).m}月';

int daysInMonth(String month) {
  final (:y, :m) = parseMonth(month);
  return DateTime(y, m + 1, 0).day;
}

/// YYYY-MM-DD，该月最后一天
String monthEndKey(String month) => '$month-${pad2(daysInMonth(month))}';

/// 日期偏移（基于公历本地日期）
String dayOffset(String base, int days) {
  final parts = base.split('-');
  final dt = DateTime(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]) + days,
  );
  return todayKey(dt);
}

/// 计算两个 YYYY-MM-DD 之间相差的天数（to - from）
int diffDays(String from, String to) {
  final f = from.split('-');
  final t = to.split('-');
  final fUtc = DateTime.utc(int.parse(f[0]), int.parse(f[1]), int.parse(f[2]));
  final tUtc = DateTime.utc(int.parse(t[0]), int.parse(t[1]), int.parse(t[2]));
  return tUtc.difference(fUtc).inDays;
}

/// 10月31日 周六
String formatCalendarDate(String dateKey) {
  final parts = dateKey.split('-');
  final y = int.parse(parts[0]);
  final m = int.parse(parts[1]);
  final d = int.parse(parts[2]);
  final dt = DateTime(y, m, d);
  return '$m月$d日 周${_weekdays[dt.weekday % 7]}';
}

/// 已过去的天数 / 剩余天数，用于“日均可用”
({int elapsed, int total, int left}) monthProgress(
  String month, [
  DateTime? nowDate,
]) {
  final total = daysInMonth(month);
  final now = nowDate ?? DateTime.now();
  final nowMonth = currentMonth(now);
  if (month.compareTo(nowMonth) < 0) {
    return (elapsed: total, total: total, left: 0);
  }
  if (month.compareTo(nowMonth) > 0) {
    return (elapsed: 0, total: total, left: total);
  }
  final d = now.day;
  return (elapsed: d, total: total, left: total - d);
}

String formatDayLabel(String dateKey, [DateTime? nowDate]) {
  final now = nowDate ?? DateTime.now();
  final today = todayKey(now);
  if (dateKey == today) return '今天';
  final yesterday = todayKey(DateTime(now.year, now.month, now.day - 1));
  if (dateKey == yesterday) return '昨天';
  final parts = dateKey.split('-');
  final yy = int.parse(parts[0]);
  final mm = int.parse(parts[1]);
  final dd = int.parse(parts[2]);
  final dt = DateTime(yy, mm, dd);
  final wd = _weekdays[dt.weekday % 7];
  return yy == now.year ? '$mm月$dd日 周$wd' : '$yy年$mm月$dd日 周$wd';
}

/* ---------- 金额 ---------- */

final RegExp _thousandsRe = RegExp(r'\B(?=(\d{3})+(?!\d))');

String formatMoney(num cents, {int decimals = 2}) {
  final rounded = cents.round();
  final sign = rounded < 0 ? '-' : '';
  final abs = rounded.abs();
  if (decimals == 0) {
    final roundedYuan = (abs + 50) ~/ 100;
    final intStr = roundedYuan.toString().replaceAll(_thousandsRe, ',');
    return '$sign$intStr';
  }
  final yuanPart = abs ~/ 100;
  final rest = abs % 100;
  final intStr = yuanPart.toString().replaceAll(_thousandsRe, ',');
  return '$sign$intStr.${rest.toString().padLeft(2, '0')}';
}

/// ¥1,234.50
String yuan(num cents, {int decimals = 2}) =>
    '¥${formatMoney(cents, decimals: decimals)}';

/// 金额较大时省略小数，小金额保留两位
String smartYuan(num cents) =>
    yuan(cents, decimals: cents.abs() >= 100000 ? 0 : 2);

/// -¥1,234.00（符号在货币符号前）
String signedYuan(num cents, {int decimals = 2}) {
  final rounded = cents.round();
  final formatted = formatMoney(rounded.abs(), decimals: decimals);
  final hasNonZero = formatted.codeUnits.any((c) => c >= 49 && c <= 57);
  final sign = rounded < 0 && hasNonZero ? '-' : '';
  return '$sign¥$formatted';
}

/// 智能小数带符号金额（大额省略小数，小额保留两位）
String signedSmartYuan(num cents) =>
    signedYuan(cents, decimals: cents.abs() >= 100000 ? 0 : 2);

/// 图表用紧凑金额：¥1.2万
String compactYuan(num cents) {
  final v = cents / 100;
  if (v >= 10000) {
    return '¥${(v / 10000).toStringAsFixed(v >= 100000 ? 0 : 1)}万';
  }
  return '¥${formatMoney(cents, decimals: 0)}';
}

/// 输入框里的金额格式化：1234.5 -> 1,234.5
String formatAmountInput(String text) {
  if (text.isEmpty) return '';
  final dotIdx = text.indexOf('.');
  final intRaw = dotIdx == -1 ? text : text.substring(0, dotIdx);
  final dec = dotIdx == -1 ? null : text.substring(dotIdx + 1);
  final cleanInt = (intRaw.isEmpty ? '0' : intRaw)
      .replaceFirst(RegExp(r'^0+(?=\d)'), '')
      .replaceAll(_thousandsRe, ',');
  return dec != null ? '$cleanInt.$dec' : cleanInt;
}

/// 金额安全上限（整数分，与 storage.dart 保持一致，避免 64 位整数累加溢出）
const int maxSafeCents = 1 << 50;

final RegExp _amountTextRe = RegExp(r'^([+-])?(?:(\d+)(?:\.(\d*))?|\.(\d+))$');

/// 解析用户输入的金额文本为整数「分」（纯整数解析，无浮点误差，不抛异常）
int parseAmountText(String text) {
  final cleaned = text.replaceAll(',', '').trim();
  if (cleaned.isEmpty) return 0;
  final match = _amountTextRe.firstMatch(cleaned);
  if (match == null) return 0;
  final negative = match.group(1) == '-';
  final intRaw = (match.group(2) ?? '0').replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final decRaw = match.group(3) ?? match.group(4) ?? '';

  // 超过 14 位整数元肯定超出 maxSafeCents，直接钳制，避免 int64 溢出
  if (intRaw.length > 14) {
    return negative ? -maxSafeCents : maxSafeCents;
  }
  final yuanPart = int.parse(intRaw);
  var centsPart = 0;
  var carry = 0;
  if (decRaw.isNotEmpty) {
    final d1 = decRaw.codeUnitAt(0) - 48;
    final d2 = decRaw.length >= 2 ? decRaw.codeUnitAt(1) - 48 : 0;
    centsPart = d1 * 10 + d2;
    // 第三位小数四舍五入（half-up）
    if (decRaw.length >= 3 && decRaw.codeUnitAt(2) - 48 >= 5) {
      centsPart += 1;
      if (centsPart >= 100) {
        centsPart = 0;
        carry = 1;
      }
    }
  }
  final total = (yuanPart + carry) * 100 + centsPart;
  final clamped = total > maxSafeCents ? maxSafeCents : total;
  return negative ? -clamped : clamped;
}

/// 整数分转两位小数纯数字串（用于 CSV 等无需千分位场景，纯整数运算）
String centsToFixed2(int cents) {
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

String centsToInput(int cents) {
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  final yuanPart = abs ~/ 100;
  final rem = abs % 100;
  if (rem == 0) return '$sign$yuanPart';
  if (rem % 10 == 0) return '$sign$yuanPart.${rem ~/ 10}';
  return '$sign$yuanPart.${rem.toString().padLeft(2, '0')}';
}

double percent(num value, num total) {
  if (total <= 0) return 0;
  return (value / total) * 100;
}

double clampDouble(double v, double min, double max) {
  if (v < min) return min;
  if (v > max) return max;
  return v;
}
