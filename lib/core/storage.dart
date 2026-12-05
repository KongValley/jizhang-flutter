import 'dart:convert';

import 'icon_set.dart';
import 'models.dart';
import 'utils.dart';

const String storageKey = 'jizhang.data.v1';
const int dataVersion = 4;

bool _isDate(Object? value) => value is String && isValidDateKey(value);
bool _isMonth(Object? value) => value is String && isValidMonthKey(value);

const List<String> categoryColors = [
  '#f97316',
  '#3b82f6',
  '#8b5cf6',
  '#ec4899',
  '#14b8a6',
  '#ef4444',
  '#eab308',
  '#06b6d4',
  '#84cc16',
  '#6366f1',
  '#f43f5e',
  '#64748b',
];

const List<LedgerCategory> _seedCategories = [
  LedgerCategory(
    id: 'c-food',
    name: '餐饮',
    icon: 'food',
    color: '#f97316',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'c-transport',
    name: '交通',
    icon: 'bus',
    color: '#3b82f6',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'c-shopping',
    name: '购物',
    icon: 'shopping',
    color: '#ec4899',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'c-home',
    name: '居家',
    icon: 'home',
    color: '#8b5cf6',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'c-fun',
    name: '娱乐',
    icon: 'game',
    color: '#06b6d4',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'c-health',
    name: '医疗',
    icon: 'health',
    color: '#ef4444',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'c-study',
    name: '学习',
    icon: 'book',
    color: '#6366f1',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'c-phone',
    name: '通讯',
    icon: 'phone',
    color: '#14b8a6',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'c-gift',
    name: '人情',
    icon: 'gift',
    color: '#f43f5e',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'c-travel',
    name: '旅行',
    icon: 'plane',
    color: '#3b82f6',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'c-pet',
    name: '宠物',
    icon: 'pet',
    color: '#84cc16',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'c-other',
    name: '其他',
    icon: 'box',
    color: '#64748b',
    type: MoneyType.expense,
  ),
  LedgerCategory(
    id: 'i-salary',
    name: '工资',
    icon: 'money',
    color: '#10b981',
    type: MoneyType.income,
  ),
  LedgerCategory(
    id: 'i-bonus',
    name: '奖金',
    icon: 'award',
    color: '#f59e0b',
    type: MoneyType.income,
  ),
  LedgerCategory(
    id: 'i-invest',
    name: '理财',
    icon: 'invest',
    color: '#3b82f6',
    type: MoneyType.income,
  ),
  LedgerCategory(
    id: 'i-parttime',
    name: '兼职',
    icon: 'briefcase',
    color: '#8b5cf6',
    type: MoneyType.income,
  ),
  LedgerCategory(
    id: 'i-redpacket',
    name: '红包',
    icon: 'redpacket',
    color: '#ef4444',
    type: MoneyType.income,
  ),
  LedgerCategory(
    id: 'i-other',
    name: '其他',
    icon: 'box',
    color: '#64748b',
    type: MoneyType.income,
  ),
];

const List<Account> _seedAccounts = [
  Account(
    id: 'a-cash',
    name: '现金',
    kind: AccountKind.cash,
    nature: AccountNature.asset,
    initialBalance: 0,
  ),
  Account(
    id: 'a-wechat',
    name: '微信',
    kind: AccountKind.wechat,
    nature: AccountNature.asset,
    initialBalance: 0,
  ),
  Account(
    id: 'a-alipay',
    name: '支付宝',
    kind: AccountKind.alipay,
    nature: AccountNature.asset,
    initialBalance: 0,
  ),
  Account(
    id: 'a-bank',
    name: '银行卡',
    kind: AccountKind.bank,
    nature: AccountNature.asset,
    initialBalance: 0,
  ),
];

AppData seedData() {
  return AppData(
    version: dataVersion,
    transactions: const [],
    categories: List<LedgerCategory>.from(_seedCategories),
    accounts: List<Account>.from(_seedAccounts),
    budgets: const [],
    recurring: const [],
    recurringDues: const [],
    templates: const [],
    debts: const [],
    settings: const AppSettings(
      theme: ThemeModeSetting.auto,
      budgetReminder: true,
      overspendAlert: true,
      seenBadges: [],
    ),
    updatedAt: DateTime.now().millisecondsSinceEpoch,
  );
}

String categoryColor(int index) =>
    categoryColors[index % categoryColors.length];

class AccountKindOption {
  const AccountKindOption({
    required this.value,
    required this.label,
    required this.icon,
  });

  final AccountKind value;
  final String label;
  final String icon;
}

const List<AccountKindOption> accountKinds = [
  AccountKindOption(value: AccountKind.cash, label: '现金', icon: 'money'),
  AccountKindOption(value: AccountKind.wechat, label: '微信', icon: 'chat'),
  AccountKindOption(value: AccountKind.alipay, label: '支付宝', icon: 'wallet'),
  AccountKindOption(value: AccountKind.bank, label: '银行卡', icon: 'bank'),
  AccountKindOption(
    value: AccountKind.credit,
    label: '信用卡',
    icon: 'credit-card',
  ),
  AccountKindOption(value: AccountKind.other, label: '其他', icon: 'folder'),
];

class RecurrenceOption {
  const RecurrenceOption({
    required this.value,
    required this.label,
    required this.unit,
  });

  final RecurrenceRule value;
  final String label;
  final String unit;
}

const List<RecurrenceOption> recurrenceOptions = [
  RecurrenceOption(value: RecurrenceRule.daily, label: '每天', unit: '天'),
  RecurrenceOption(value: RecurrenceRule.weekly, label: '每周', unit: '周'),
  RecurrenceOption(value: RecurrenceRule.monthly, label: '每月', unit: '月'),
  RecurrenceOption(value: RecurrenceRule.yearly, label: '每年', unit: '年'),
];

String accountIcon(AccountKind kind) {
  for (final opt in accountKinds) {
    if (opt.value == kind) return opt.icon;
  }
  return 'folder';
}

/* ---------------- 读取 / 规范化 / 保存 ---------------- */

double? _toDouble(Object? v) {
  if (v is num) return v.isFinite ? v.toDouble() : null;
  if (v is String) {
    final parsed = double.tryParse(v);
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }
  return null;
}

int? _toRoundedInt(Object? v) {
  final d = _toDouble(v);
  if (d == null) return null;
  const maxSafe = 4503599627370496.0; // 1 << 52
  return d.clamp(-maxSafe, maxSafe).round();
}

int? _toSafeCents(Object? v) {
  final d = _toDouble(v);
  if (d == null) return null;
  final limit = maxSafeCents.toDouble();
  return d.clamp(-limit, limit).round();
}

int _toTimestamp(Object? v) {
  final n = _toRoundedInt(v);
  if (n == null || n <= 0) return DateTime.now().millisecondsSinceEpoch;
  return n;
}

int _toOptionalTimestamp(Object? v) {
  final n = _toRoundedInt(v);
  return (n != null && n > 0) ? n : 0;
}

LedgerTransaction? _normalizeTx(Object? input) {
  if (input is! Map) return null;
  final type = TxType.fromValue(input['type']);
  final amount = _toSafeCents(input['amount']);
  if (amount == null) return null;
  // 余额调整允许负数（调减），其余类型必须为正
  if (type == TxType.adjust ? amount == 0 : amount <= 0) return null;
  if (!_isDate(input['date'])) return null;
  final accountId = input['accountId'];
  if (input['categoryId'] is! String || accountId is! String) {
    return null;
  }
  final rawTo = input['toAccountId'];
  if (type == TxType.transfer &&
      (rawTo is! String || rawTo.isEmpty || rawTo == accountId)) {
    return null;
  }
  final isTransfer = type == TxType.transfer && rawTo is String;
  final rawId = input['id'];
  final rawRule = input['sourceRuleId'];
  return LedgerTransaction(
    id: rawId is String && rawId.isNotEmpty ? rawId : uid('t-'),
    type: type,
    amount: amount,
    categoryId: input['categoryId'] as String,
    accountId: accountId,
    toAccountId: isTransfer ? rawTo : null,
    note: input['note'] is String ? input['note'] as String : '',
    date: input['date'] as String,
    sourceRuleId: rawRule is String && rawRule.isNotEmpty ? rawRule : null,
    createdAt: _toTimestamp(input['createdAt']),
    updatedAt: _toTimestamp(input['updatedAt']),
  );
}

LedgerCategory? _normalizeCategory(Object? input) {
  if (input is! Map) return null;
  final rawId = input['id'];
  final rawName = input['name'];
  if (rawId == null || rawName == null) return null;
  final idStr = rawId.toString();
  final nameStr = rawName.toString();
  if (idStr.isEmpty || nameStr.isEmpty) return null;
  final icon = isIconName(input['icon'])
      ? input['icon'] as String
      : emojiToIcon(input['emoji']);
  return LedgerCategory(
    id: idStr,
    name: nameStr,
    icon: icon,
    color: input['color'] is String
        ? input['color'] as String
        : categoryColors[11],
    type: MoneyType.fromValue(input['type']),
    archived: input['archived'] == true,
    updatedAt: _toOptionalTimestamp(input['updatedAt']),
  );
}

Account? _normalizeAccount(Object? input) {
  if (input is! Map) return null;
  final rawId = input['id'];
  final rawName = input['name'];
  if (rawId == null || rawName == null) return null;
  final idStr = rawId.toString();
  final nameStr = rawName.toString();
  if (idStr.isEmpty || nameStr.isEmpty) return null;
  final kind = AccountKind.fromValue(input['kind']);
  final rawNature = input['nature'];
  final nature = rawNature == 'liability'
      ? AccountNature.liability
      : rawNature == 'asset'
      ? AccountNature.asset
      : (kind == AccountKind.credit
            ? AccountNature.liability
            : AccountNature.asset);
  final rawDueDay = _toRoundedInt(input['dueDay']);
  final dueDay =
      nature == AccountNature.liability &&
          rawDueDay != null &&
          rawDueDay >= 1 &&
          rawDueDay <= 31
      ? rawDueDay
      : null;
  return Account(
    id: idStr,
    name: nameStr,
    kind: kind,
    nature: nature,
    initialBalance: _toSafeCents(input['initialBalance']) ?? 0,
    dueDay: dueDay,
    archived: input['archived'] == true,
    updatedAt: _toOptionalTimestamp(input['updatedAt']),
  );
}

Budget? _normalizeBudget(Object? input) {
  if (input is! Map) return null;
  final amount = _toSafeCents(input['amount']);
  if (amount == null || amount <= 0) return null;
  final month = input['month'];
  if (!_isMonth(month)) return null;
  final categoryId = input['categoryId'];
  if (categoryId is! String) return null;
  final rawId = input['id'];
  return Budget(
    id: rawId is String && rawId.isNotEmpty ? rawId : uid('b-'),
    month: month as String,
    categoryId: categoryId,
    amount: amount,
    updatedAt: _toOptionalTimestamp(input['updatedAt']),
  );
}

RecurringRule? _normalizeRecurring(Object? input) {
  if (input is! Map) return null;
  final amount = _toSafeCents(input['amount']);
  if (amount == null || amount <= 0) return null;
  if (input['categoryId'] is! String || input['accountId'] is! String) {
    return null;
  }
  if (!_isDate(input['nextDate'])) return null;
  final nextDate = input['nextDate'] as String;
  final rawId = input['id'];
  final rawName = input['name'];
  final rawInterval = _toRoundedInt(input['interval']) ?? 1;
  final interval = rawInterval.clamp(1, 60);
  final fallbackAnchor = int.tryParse(nextDate.substring(8, 10)) ?? 1;
  final rawAnchor = _toRoundedInt(input['anchorDay']);
  final anchorDay = ((rawAnchor != null && rawAnchor > 0)
          ? rawAnchor
          : fallbackAnchor)
      .clamp(1, 31);
  return RecurringRule(
    id: rawId is String && rawId.isNotEmpty ? rawId : uid('r-'),
    name: rawName is String && rawName.isNotEmpty ? rawName : '周期账单',
    type: MoneyType.fromValue(input['type']),
    amount: amount,
    categoryId: input['categoryId'] as String,
    accountId: input['accountId'] as String,
    note: input['note'] is String ? input['note'] as String : '',
    rule: RecurrenceRule.fromValue(input['rule']),
    interval: interval,
    nextDate: nextDate,
    anchorDay: anchorDay,
    endDate: _isDate(input['endDate']) ? input['endDate'] as String : null,
    auto: input['auto'] == true,
    enabled: input['enabled'] != false,
    createdAt: _toTimestamp(input['createdAt']),
    updatedAt: _toOptionalTimestamp(input['updatedAt']),
  );
}

RecurringDue? _normalizeDue(Object? input) {
  if (input is! Map) return null;
  if (input['ruleId'] is! String || !_isDate(input['date'])) return null;
  final rawId = input['id'];
  return RecurringDue(
    id: rawId is String && rawId.isNotEmpty ? rawId : uid('d-'),
    ruleId: input['ruleId'] as String,
    date: input['date'] as String,
    createdAt: _toTimestamp(input['createdAt']),
  );
}

QuickTemplate? _normalizeTemplate(Object? input) {
  if (input is! Map) return null;
  final amount = _toSafeCents(input['amount']);
  if (amount == null || amount <= 0) return null;
  if (input['categoryId'] is! String || input['accountId'] is! String) {
    return null;
  }
  final rawId = input['id'];
  final rawLabel = input['label'];
  return QuickTemplate(
    id: rawId is String && rawId.isNotEmpty ? rawId : uid('q-'),
    label: rawLabel is String && rawLabel.isNotEmpty ? rawLabel : '快捷记账',
    type: MoneyType.fromValue(input['type']),
    amount: amount,
    categoryId: input['categoryId'] as String,
    accountId: input['accountId'] as String,
    note: input['note'] is String ? input['note'] as String : '',
    createdAt: _toTimestamp(input['createdAt']),
    updatedAt: _toOptionalTimestamp(input['updatedAt']),
  );
}

DebtPlan? _normalizeDebtPlan(Object? input) {
  if (input is! Map) return null;
  final accountId = input['accountId'];
  if (accountId is! String || accountId.isEmpty) return null;
  final principal = _toSafeCents(input['principal']);
  if (principal == null || principal < 0) return null;
  final monthlyPayment = (_toSafeCents(input['monthlyPayment']) ?? 0)
      .clamp(0, maxSafeCents);
  final rawApr = _toDouble(input['apr']) ?? 0.0;
  final apr = clampDouble(rawApr, 0, 100);
  final rawTarget = input['targetDate'];
  final rawId = input['id'];
  return DebtPlan(
    id: rawId is String && rawId.isNotEmpty ? rawId : uid('dp-'),
    accountId: accountId,
    principal: principal,
    monthlyPayment: monthlyPayment,
    apr: apr,
    targetDate: _isMonth(rawTarget) ? rawTarget as String : null,
    createdAt: _toTimestamp(input['createdAt']),
    updatedAt: _toOptionalTimestamp(input['updatedAt']),
  );
}

/// 校验并迁移 v1~v4 JSON 数据为规范化 AppData
AppData normalizeData(Object? input) {
  if (input is! Map) {
    throw const FormatException('文件内容不是有效的记账数据');
  }
  final hasShape =
      input.containsKey('version') ||
      input['transactions'] is List ||
      input['accounts'] is List;
  if (!hasShape) {
    throw const FormatException('文件内容不是有效的记账数据');
  }

  final seed = seedData();
  final categories = input['categories'] is List
      ? (input['categories'] as List)
            .map(_normalizeCategory)
            .whereType<LedgerCategory>()
            .toList()
      : <LedgerCategory>[];
  final accounts = input['accounts'] is List
      ? (input['accounts'] as List)
            .map(_normalizeAccount)
            .whereType<Account>()
            .toList()
      : <Account>[];
  final transactions = input['transactions'] is List
      ? (input['transactions'] as List)
            .map(_normalizeTx)
            .whereType<LedgerTransaction>()
            .toList()
      : <LedgerTransaction>[];
  final budgets = input['budgets'] is List
      ? (input['budgets'] as List)
            .map(_normalizeBudget)
            .whereType<Budget>()
            .toList()
      : <Budget>[];
  final recurring = input['recurring'] is List
      ? (input['recurring'] as List)
            .map(_normalizeRecurring)
            .whereType<RecurringRule>()
            .toList()
      : <RecurringRule>[];
  final ruleIds = recurring.map((r) => r.id).toSet();
  final recurringDues = input['recurringDues'] is List
      ? (input['recurringDues'] as List)
            .map(_normalizeDue)
            .whereType<RecurringDue>()
            .where((d) => ruleIds.contains(d.ruleId))
            .toList()
      : <RecurringDue>[];
  final templates = input['templates'] is List
      ? (input['templates'] as List)
            .map(_normalizeTemplate)
            .whereType<QuickTemplate>()
            .toList()
      : <QuickTemplate>[];
  final effectiveAccounts = accounts.isNotEmpty ? accounts : seed.accounts;
  final accountIds = effectiveAccounts.map((a) => a.id).toSet();
  final debts = input['debts'] is List
      ? (input['debts'] as List)
            .map(_normalizeDebtPlan)
            .whereType<DebtPlan>()
            .where((d) => accountIds.contains(d.accountId))
            .toList()
      : <DebtPlan>[];

  final rawSettings = input['settings'];
  final settingsMap = rawSettings is Map ? rawSettings : const <String, dynamic>{};
  final rawSeen = settingsMap['seenBadges'];
  final settings = AppSettings(
    theme: ThemeModeSetting.fromValue(settingsMap['theme']),
    budgetReminder: settingsMap['budgetReminder'] != false,
    overspendAlert: settingsMap['overspendAlert'] != false,
    seenBadges: rawSeen is List
        ? rawSeen.whereType<String>().toList()
        : const <String>[],
  );

  final rawTombstones = input['tombstones'];
  final tombstones = <String, int>{};
  if (rawTombstones is Map) {
    for (final entry in rawTombstones.entries) {
      final k = entry.key;
      final ts = _toOptionalTimestamp(entry.value);
      if (k is String && k.isNotEmpty && ts > 0) {
        tombstones[k] = ts;
      }
    }
  }
  if (tombstones.length > 1000) {
    final sorted = tombstones.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    tombstones
      ..clear()
      ..addEntries(sorted.take(1000));
  }

  return AppData(
    version: dataVersion,
    transactions: transactions,
    categories: categories.isNotEmpty ? categories : seed.categories,
    accounts: effectiveAccounts,
    budgets: budgets,
    recurring: recurring,
    recurringDues: recurringDues,
    templates: templates,
    debts: debts,
    settings: settings,
    updatedAt: _toTimestamp(input['updatedAt']),
    tombstones: tombstones,
  );
}

/// 本地数据无法解析时抛出，交由界面进入只读保护模式并提示用户恢复备份
class DataCorruptedException implements Exception {
  const DataCorruptedException(this.raw);

  final String raw;

  @override
  String toString() => 'DataCorruptedException: 本地数据已损坏';
}

/// 抽象存储后端（生产环境走本地文件，单元测试走内存实现）
abstract interface class StorageAdapter {
  String? readRaw(String key);
  bool writeRaw(String key, String value);
}

class InMemoryStorageAdapter implements StorageAdapter {
  InMemoryStorageAdapter({this.failWrites = false});

  final Map<String, String> store = {};
  bool failWrites;

  @override
  String? readRaw(String key) => store[key];

  @override
  bool writeRaw(String key, String value) {
    if (failWrites) return false;
    store[key] = value;
    return true;
  }
}

/// 读取账本数据；损坏时先备份原文到 `jizhang.data.v1.corrupt` 再抛异常，绝不静默清空
AppData loadData(StorageAdapter adapter) {
  final String? raw;
  try {
    raw = adapter.readRaw(storageKey);
  } on DataCorruptedException {
    rethrow;
  } catch (_) {
    throw const DataCorruptedException('<read-error>');
  }
  if (raw == null) return seedData();
  if (raw.trim().isEmpty) {
    throw const DataCorruptedException('<empty-file>');
  }
  try {
    final cleaned = stripUtf8Bom(raw);
    return normalizeData(jsonDecode(cleaned));
  } catch (_) {
    try {
      adapter.writeRaw('$storageKey.corrupt', raw);
    } catch (_) {
      // 备份失败也不能掩盖损坏异常
    }
    throw DataCorruptedException(raw);
  }
}

/// 保存账本数据；失败返回 false（由界面提醒用户）
bool saveData(StorageAdapter adapter, AppData data) {
  try {
    final payload = data.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    return adapter.writeRaw(storageKey, jsonEncode(payload.toJson()));
  } catch (_) {
    return false;
  }
}

/* ---------------- 导出 ---------------- */

final RegExp _csvEscapeRe = RegExp(r'[",\r\n]');
final RegExp _csvFormulaRe = RegExp(r'^[=+\-@\t\r]');
final RegExp _csvPureNumberRe = RegExp(r'^-?\d+(?:\.\d+)?$');

String _csvCell(String value, {bool allowNumeric = false}) {
  var safe = value;
  if (_csvFormulaRe.hasMatch(safe) &&
      !(allowNumeric && _csvPureNumberRe.hasMatch(safe))) {
    safe = "'$safe";
  }
  if (_csvEscapeRe.hasMatch(safe)) {
    return '"${safe.replaceAll('"', '""')}"';
  }
  return safe;
}

String toCsv(AppData data, {String? month}) {
  final catName = {for (final c in data.categories) c.id: c.name};
  final accName = {for (final a in data.accounts) a.id: a.name};
  final rows = <List<String>>[
    ['日期', '类型', '分类', '账户', '金额', '备注'],
  ];
  final list = data.transactions
      .where((t) => month == null || t.date.startsWith(month))
      .toList()
    ..sort((a, b) {
      if (a.date == b.date) return a.createdAt.compareTo(b.createdAt);
      return a.date.compareTo(b.date);
    });

  for (final t in list) {
    if (t.type == TxType.transfer) {
      rows.add([
        t.date,
        '转账',
        '${accName[t.accountId] ?? '未知账户'} → ${accName[t.toAccountId ?? ''] ?? '未知账户'}',
        '不计收支',
        centsToFixed2(t.amount),
        t.note,
      ]);
      continue;
    }
    if (t.type == TxType.adjust) {
      rows.add([
        t.date,
        '余额调整',
        '账户校准',
        accName[t.accountId] ?? '未知账户',
        centsToFixed2(t.amount),
        t.note,
      ]);
      continue;
    }
    rows.add([
      t.date,
      t.type == TxType.expense ? '支出' : '收入',
      catName[t.categoryId] ?? '未分类',
      accName[t.accountId] ?? '未知账户',
      centsToFixed2(t.amount),
      t.note,
    ]);
  }
  return '\uFEFF${rows.map((r) => [
    for (var i = 0; i < r.length; i++) _csvCell(r[i], allowNumeric: i == 4),
  ].join(',')).join('\r\n')}';
}

String toBackup(AppData data) {
  return const JsonEncoder.withIndent('  ').convert(data.toJson());
}

String stamp([DateTime? now]) => todayKey(now).replaceAll('-', '');
