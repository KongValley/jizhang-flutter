/// 数据模型定义（金额一律以整数「分」存储，JSON 结构与 v4 备份格式完全一致）
library;

const Object _unset = Object();

/// 流水类型：
/// - expense / income 计入收支统计
/// - transfer 账户间转账，不计入收支统计
/// - adjust 余额校准（amount 可为负），不计入收支统计
enum TxType {
  expense('expense'),
  income('income'),
  transfer('transfer'),
  adjust('adjust');

  const TxType(this.value);
  final String value;

  static TxType fromValue(Object? raw) {
    return switch (raw) {
      'income' => TxType.income,
      'transfer' => TxType.transfer,
      'adjust' => TxType.adjust,
      _ => TxType.expense,
    };
  }
}

/// 影响收支的记账类型
enum MoneyType {
  expense('expense'),
  income('income');

  const MoneyType(this.value);
  final String value;

  TxType get toTxType =>
      this == MoneyType.income ? TxType.income : TxType.expense;

  static MoneyType fromValue(Object? raw) {
    return raw == 'income' ? MoneyType.income : MoneyType.expense;
  }
}

enum AccountKind {
  cash('cash'),
  wechat('wechat'),
  alipay('alipay'),
  bank('bank'),
  credit('credit'),
  other('other');

  const AccountKind(this.value);
  final String value;

  static AccountKind fromValue(Object? raw) {
    for (final k in AccountKind.values) {
      if (k.value == raw) return k;
    }
    return AccountKind.other;
  }
}

enum AccountNature {
  asset('asset'),
  liability('liability');

  const AccountNature(this.value);
  final String value;
}

enum RecurrenceRule {
  daily('daily'),
  weekly('weekly'),
  monthly('monthly'),
  yearly('yearly');

  const RecurrenceRule(this.value);
  final String value;

  static RecurrenceRule fromValue(Object? raw) {
    for (final r in RecurrenceRule.values) {
      if (r.value == raw) return r;
    }
    return RecurrenceRule.monthly;
  }
}

enum ThemeModeSetting {
  auto('auto'),
  light('light'),
  dark('dark');

  const ThemeModeSetting(this.value);
  final String value;

  static ThemeModeSetting fromValue(Object? raw) {
    return switch (raw) {
      'light' => ThemeModeSetting.light,
      'dark' => ThemeModeSetting.dark,
      _ => ThemeModeSetting.auto,
    };
  }
}

class LedgerTransaction {
  const LedgerTransaction({
    required this.id,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.accountId,
    this.toAccountId,
    required this.note,
    required this.date,
    this.sourceRuleId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final TxType type;

  /// 金额（整数分）；余额调整时可为负数，其余类型必须为正
  final int amount;
  final String categoryId;
  final String accountId;

  /// 转账目标账户
  final String? toAccountId;
  final String note;

  /// YYYY-MM-DD
  final String date;

  /// 由周期账单自动生成时记录来源规则 id，用于幂等去重
  final String? sourceRuleId;
  final int createdAt;
  final int updatedAt;

  LedgerTransaction copyWith({
    String? id,
    TxType? type,
    int? amount,
    String? categoryId,
    String? accountId,
    Object? toAccountId = _unset,
    String? note,
    String? date,
    Object? sourceRuleId = _unset,
    int? createdAt,
    int? updatedAt,
  }) {
    return LedgerTransaction(
      id: id ?? this.id,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      categoryId: categoryId ?? this.categoryId,
      accountId: accountId ?? this.accountId,
      toAccountId: identical(toAccountId, _unset)
          ? this.toAccountId
          : toAccountId as String?,
      note: note ?? this.note,
      date: date ?? this.date,
      sourceRuleId: identical(sourceRuleId, _unset)
          ? this.sourceRuleId
          : sourceRuleId as String?,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'type': type.value,
      'amount': amount,
      'categoryId': categoryId,
      'accountId': accountId,
      'note': note,
      'date': date,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
    };
    if (toAccountId != null && toAccountId!.isNotEmpty) {
      map['toAccountId'] = toAccountId;
    }
    if (sourceRuleId != null && sourceRuleId!.isNotEmpty) {
      map['sourceRuleId'] = sourceRuleId;
    }
    return map;
  }
}

class LedgerCategory {
  const LedgerCategory({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    required this.type,
    this.archived = false,
    this.updatedAt = 0,
  });

  final String id;
  final String name;
  final String icon;
  final String color;
  final MoneyType type;
  final bool archived;
  final int updatedAt;

  LedgerCategory copyWith({
    String? id,
    String? name,
    String? icon,
    String? color,
    MoneyType? type,
    bool? archived,
    int? updatedAt,
  }) {
    return LedgerCategory(
      id: id ?? this.id,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      color: color ?? this.color,
      type: type ?? this.type,
      archived: archived ?? this.archived,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'name': name,
      'icon': icon,
      'color': color,
      'type': type.value,
    };
    if (archived) map['archived'] = true;
    if (updatedAt > 0) map['updatedAt'] = updatedAt;
    return map;
  }
}

class Account {
  const Account({
    required this.id,
    required this.name,
    required this.kind,
    required this.nature,
    required this.initialBalance,
    this.dueDay,
    this.archived = false,
    this.updatedAt = 0,
  });

  final String id;
  final String name;
  final AccountKind kind;
  final AccountNature nature;

  /// 期初余额（整数分）；负债账户用负数表示期初欠款
  final int initialBalance;

  /// 每月还款日（1-31），仅负债账户使用
  final int? dueDay;
  final bool archived;
  final int updatedAt;

  Account copyWith({
    String? id,
    String? name,
    AccountKind? kind,
    AccountNature? nature,
    int? initialBalance,
    Object? dueDay = _unset,
    bool? archived,
    int? updatedAt,
  }) {
    return Account(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      nature: nature ?? this.nature,
      initialBalance: initialBalance ?? this.initialBalance,
      dueDay: identical(dueDay, _unset) ? this.dueDay : dueDay as int?,
      archived: archived ?? this.archived,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'name': name,
      'kind': kind.value,
      'nature': nature.value,
      'initialBalance': initialBalance,
    };
    if (dueDay != null) map['dueDay'] = dueDay;
    if (archived) map['archived'] = true;
    if (updatedAt > 0) map['updatedAt'] = updatedAt;
    return map;
  }
}

class Budget {
  const Budget({
    required this.id,
    required this.month,
    required this.categoryId,
    required this.amount,
    this.updatedAt = 0,
  });

  final String id;

  /// YYYY-MM
  final String month;

  /// 'all' 表示月度总预算
  final String categoryId;

  /// 金额（整数分）
  final int amount;
  final int updatedAt;

  Budget copyWith({
    String? id,
    String? month,
    String? categoryId,
    int? amount,
    int? updatedAt,
  }) {
    return Budget(
      id: id ?? this.id,
      month: month ?? this.month,
      categoryId: categoryId ?? this.categoryId,
      amount: amount ?? this.amount,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'month': month,
      'categoryId': categoryId,
      'amount': amount,
    };
    if (updatedAt > 0) map['updatedAt'] = updatedAt;
    return map;
  }
}

class RecurringRule {
  const RecurringRule({
    required this.id,
    required this.name,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.accountId,
    required this.note,
    required this.rule,
    required this.interval,
    required this.nextDate,
    this.anchorDay,
    this.endDate,
    required this.auto,
    required this.enabled,
    required this.createdAt,
    this.updatedAt = 0,
  });

  final String id;
  final String name;
  final MoneyType type;

  /// 金额（整数分）
  final int amount;
  final String categoryId;
  final String accountId;
  final String note;
  final RecurrenceRule rule;
  final int interval;

  /// YYYY-MM-DD
  final String nextDate;

  /// 每月固定记账的“锚定日”（1-31）
  final int? anchorDay;

  /// YYYY-MM-DD
  final String? endDate;
  final bool auto;
  final bool enabled;
  final int createdAt;
  final int updatedAt;

  RecurringRule copyWith({
    String? id,
    String? name,
    MoneyType? type,
    int? amount,
    String? categoryId,
    String? accountId,
    String? note,
    RecurrenceRule? rule,
    int? interval,
    String? nextDate,
    Object? anchorDay = _unset,
    Object? endDate = _unset,
    bool? auto,
    bool? enabled,
    int? createdAt,
    int? updatedAt,
  }) {
    return RecurringRule(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      categoryId: categoryId ?? this.categoryId,
      accountId: accountId ?? this.accountId,
      note: note ?? this.note,
      rule: rule ?? this.rule,
      interval: interval ?? this.interval,
      nextDate: nextDate ?? this.nextDate,
      anchorDay: identical(anchorDay, _unset)
          ? this.anchorDay
          : anchorDay as int?,
      endDate: identical(endDate, _unset) ? this.endDate : endDate as String?,
      auto: auto ?? this.auto,
      enabled: enabled ?? this.enabled,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'name': name,
      'type': type.value,
      'amount': amount,
      'categoryId': categoryId,
      'accountId': accountId,
      'note': note,
      'rule': rule.value,
      'interval': interval,
      'nextDate': nextDate,
      'auto': auto,
      'enabled': enabled,
      'createdAt': createdAt,
    };
    if (anchorDay != null) map['anchorDay'] = anchorDay;
    if (endDate != null && endDate!.isNotEmpty) map['endDate'] = endDate;
    if (updatedAt > 0) map['updatedAt'] = updatedAt;
    return map;
  }
}

class RecurringDue {
  const RecurringDue({
    required this.id,
    required this.ruleId,
    required this.date,
    required this.createdAt,
  });

  final String id;
  final String ruleId;
  final String date;
  final int createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'ruleId': ruleId,
    'date': date,
    'createdAt': createdAt,
  };
}

class QuickTemplate {
  const QuickTemplate({
    required this.id,
    required this.label,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.accountId,
    required this.note,
    required this.createdAt,
    this.updatedAt = 0,
  });

  final String id;
  final String label;
  final MoneyType type;

  /// 金额（整数分）
  final int amount;
  final String categoryId;
  final String accountId;
  final String note;
  final int createdAt;
  final int updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'type': type.value,
    'amount': amount,
    'categoryId': categoryId,
    'accountId': accountId,
    'note': note,
    'createdAt': createdAt,
    if (updatedAt > 0) 'updatedAt': updatedAt,
  };
}

class DebtPlan {
  const DebtPlan({
    required this.id,
    required this.accountId,
    required this.principal,
    required this.monthlyPayment,
    required this.apr,
    this.targetDate,
    required this.createdAt,
    this.updatedAt = 0,
  });

  final String id;
  final String accountId;

  /// 起始本金（整数分）
  final int principal;

  /// 每月还款额（整数分）；0 表示按历史还款估算
  final int monthlyPayment;

  /// 年利率（%），0 表示无息
  final double apr;

  /// 目标还清月份 YYYY-MM
  final String? targetDate;
  final int createdAt;
  final int updatedAt;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'id': id,
      'accountId': accountId,
      'principal': principal,
      'monthlyPayment': monthlyPayment,
      'apr': apr,
      'createdAt': createdAt,
    };
    if (targetDate != null && targetDate!.isNotEmpty) {
      map['targetDate'] = targetDate;
    }
    if (updatedAt > 0) map['updatedAt'] = updatedAt;
    return map;
  }
}

class AppSettings {
  const AppSettings({
    required this.theme,
    required this.budgetReminder,
    required this.overspendAlert,
    required this.seenBadges,
  });

  final ThemeModeSetting theme;
  final bool budgetReminder;
  final bool overspendAlert;
  final List<String> seenBadges;

  AppSettings copyWith({
    ThemeModeSetting? theme,
    bool? budgetReminder,
    bool? overspendAlert,
    List<String>? seenBadges,
  }) {
    return AppSettings(
      theme: theme ?? this.theme,
      budgetReminder: budgetReminder ?? this.budgetReminder,
      overspendAlert: overspendAlert ?? this.overspendAlert,
      seenBadges: seenBadges ?? this.seenBadges,
    );
  }

  Map<String, dynamic> toJson() => {
    'theme': theme.value,
    'budgetReminder': budgetReminder,
    'overspendAlert': overspendAlert,
    'seenBadges': seenBadges,
  };
}

class AppData {
  const AppData({
    required this.version,
    required this.transactions,
    required this.categories,
    required this.accounts,
    required this.budgets,
    required this.recurring,
    required this.recurringDues,
    required this.templates,
    required this.debts,
    required this.settings,
    required this.updatedAt,
    this.tombstones = const {},
  });

  final int version;
  final List<LedgerTransaction> transactions;
  final List<LedgerCategory> categories;
  final List<Account> accounts;
  final List<Budget> budgets;
  final List<RecurringRule> recurring;
  final List<RecurringDue> recurringDues;
  final List<QuickTemplate> templates;
  final List<DebtPlan> debts;
  final AppSettings settings;
  final int updatedAt;

  /// 多端同步软删除墓碑表（key: `tx:<id>` / `cat:<id>` 等，value: 删除毫秒时间戳）
  final Map<String, int> tombstones;

  AppData copyWith({
    int? version,
    List<LedgerTransaction>? transactions,
    List<LedgerCategory>? categories,
    List<Account>? accounts,
    List<Budget>? budgets,
    List<RecurringRule>? recurring,
    List<RecurringDue>? recurringDues,
    List<QuickTemplate>? templates,
    List<DebtPlan>? debts,
    AppSettings? settings,
    int? updatedAt,
    Map<String, int>? tombstones,
  }) {
    return AppData(
      version: version ?? this.version,
      transactions: transactions ?? this.transactions,
      categories: categories ?? this.categories,
      accounts: accounts ?? this.accounts,
      budgets: budgets ?? this.budgets,
      recurring: recurring ?? this.recurring,
      recurringDues: recurringDues ?? this.recurringDues,
      templates: templates ?? this.templates,
      debts: debts ?? this.debts,
      settings: settings ?? this.settings,
      updatedAt: updatedAt ?? this.updatedAt,
      tombstones: tombstones ?? this.tombstones,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': version,
    'transactions': transactions.map((e) => e.toJson()).toList(),
    'categories': categories.map((e) => e.toJson()).toList(),
    'accounts': accounts.map((e) => e.toJson()).toList(),
    'budgets': budgets.map((e) => e.toJson()).toList(),
    'recurring': recurring.map((e) => e.toJson()).toList(),
    'recurringDues': recurringDues.map((e) => e.toJson()).toList(),
    'templates': templates.map((e) => e.toJson()).toList(),
    'debts': debts.map((e) => e.toJson()).toList(),
    'settings': settings.toJson(),
    'updatedAt': updatedAt,
    if (tombstones.isNotEmpty) 'tombstones': tombstones,
  };
}
