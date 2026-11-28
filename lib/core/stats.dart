import 'dart:math';

import 'models.dart';
import 'utils.dart';

class Summary {
  const Summary({
    required this.expense,
    required this.income,
    required this.net,
    required this.count,
  });

  final int expense;
  final int income;
  final int net;
  final int count;
}

/* ---------------- 类型判断 ---------------- */

bool isMoneyTx(LedgerTransaction t) =>
    t.type == TxType.expense || t.type == TxType.income;

String txTypeLabel(LedgerTransaction t, [List<Account>? accounts]) {
  if (t.type == TxType.transfer) {
    String findName(String? id) {
      if (accounts == null || id == null) return '账户';
      for (final a in accounts) {
        if (a.id == id) return a.name;
      }
      return '账户';
    }

    return '${findName(t.accountId)} → ${findName(t.toAccountId)}';
  }
  if (t.type == TxType.adjust) return '余额调整';
  return t.type == TxType.income ? '收入' : '支出';
}

/* ---------------- 基础汇总 ---------------- */

List<LedgerTransaction> sortTx(List<LedgerTransaction> txs) {
  final copy = List<LedgerTransaction>.from(txs);
  copy.sort((a, b) {
    if (a.date == b.date) return b.createdAt.compareTo(a.createdAt);
    return b.date.compareTo(a.date);
  });
  return copy;
}

List<LedgerTransaction> txInMonth(List<LedgerTransaction> txs, String month) {
  return txs.where((t) => t.date.startsWith(month)).toList();
}

/// 只统计收支，转账与余额调整不计入
Summary summarize(List<LedgerTransaction> txs) {
  var expense = 0;
  var income = 0;
  var count = 0;
  for (final t in txs) {
    if (t.type == TxType.income) {
      income += t.amount;
      count += 1;
    } else if (t.type == TxType.expense) {
      expense += t.amount;
      count += 1;
    }
  }
  return Summary(
    expense: expense,
    income: income,
    net: income - expense,
    count: count,
  );
}

class BreakdownItem {
  const BreakdownItem({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    required this.amount,
    required this.count,
    required this.share,
  });

  final String id;
  final String name;
  final String icon;
  final String color;
  final int amount;
  final int count;
  final double share;
}

List<BreakdownItem> breakdown(
  List<LedgerTransaction> txs,
  List<LedgerCategory> categories,
  MoneyType type,
) {
  final target = type.toTxType;
  final map = <String, ({int amount, int count})>{};
  var total = 0;
  for (final t in txs) {
    if (t.type != target) continue;
    final entry = map[t.categoryId];
    map[t.categoryId] = (
      amount: (entry?.amount ?? 0) + t.amount,
      count: (entry?.count ?? 0) + 1,
    );
    total += t.amount;
  }
  final catMap = {for (final c in categories) c.id: c};
  final items = map.entries.map((e) {
    final c = catMap[e.key];
    return BreakdownItem(
      id: e.key,
      name: c?.name ?? '未分类',
      icon: c?.icon ?? 'box',
      color: c?.color ?? '#94a3b8',
      amount: e.value.amount,
      count: e.value.count,
      share: total > 0 ? e.value.amount / total : 0,
    );
  }).toList();
  items.sort((a, b) => b.amount.compareTo(a.amount));
  return items;
}

/// 把尾部小项合并成“其他”，让图例保持简洁
List<BreakdownItem> topWithRest(List<BreakdownItem> items, int n) {
  if (items.length <= n + 1) return items;
  final head = items.sublist(0, n);
  final rest = items.sublist(n);
  var amount = 0;
  var count = 0;
  for (final i in rest) {
    amount += i.amount;
    count += i.count;
  }
  var headAmount = 0;
  for (final i in head) {
    headAmount += i.amount;
  }
  final total = headAmount + amount;
  return [
    ...head,
    BreakdownItem(
      id: '__rest__',
      name: '其他 ${rest.length} 类',
      icon: 'ellipsis',
      color: '#94a3b8',
      amount: amount,
      count: count,
      share: total > 0 ? amount / total : 0,
    ),
  ];
}

class TrendPoint {
  const TrendPoint({
    required this.month,
    required this.expense,
    required this.income,
  });

  final String month;
  final int expense;
  final int income;

  int valueFor(MoneyType type) => type == MoneyType.expense ? expense : income;
}

List<TrendPoint> trend(
  List<LedgerTransaction> txs,
  String endMonth,
  int count,
) {
  return List.generate(count, (i) {
    final month = addMonths(endMonth, i - count + 1);
    final s = summarize(txInMonth(txs, month));
    return TrendPoint(month: month, expense: s.expense, income: s.income);
  });
}

class CategoryTrendPoint {
  const CategoryTrendPoint({required this.month, required this.amount});

  final String month;
  final int amount;
}

/// 单个分类近 N 个月的金额（供分类趋势使用）；type 决定统计支出还是收入
List<CategoryTrendPoint> categoryTrend(
  List<LedgerTransaction> txs,
  String categoryId,
  String endMonth,
  int count, {
  MoneyType type = MoneyType.expense,
}) {
  final target = type.toTxType;
  return List.generate(count, (i) {
    final month = addMonths(endMonth, i - count + 1);
    var amount = 0;
    for (final t in txs) {
      if (t.type == target &&
          t.categoryId == categoryId &&
          t.date.startsWith(month)) {
        amount += t.amount;
      }
    }
    return CategoryTrendPoint(month: month, amount: amount);
  });
}

/* ---------------- 账户余额 ---------------- */

int _applyTx(int balance, LedgerTransaction t, String accountId) {
  switch (t.type) {
    case TxType.income:
      return t.accountId == accountId ? balance + t.amount : balance;
    case TxType.expense:
      return t.accountId == accountId ? balance - t.amount : balance;
    case TxType.transfer:
      var next = balance;
      if (t.accountId == accountId) next -= t.amount;
      if (t.toAccountId == accountId) next += t.amount;
      return next;
    case TxType.adjust:
      return t.accountId == accountId ? balance + t.amount : balance;
  }
}

int accountBalance(List<LedgerTransaction> txs, Account account) {
  var balance = account.initialBalance;
  for (final t in txs) {
    balance = _applyTx(balance, t, account.id);
  }
  return balance;
}

/// 一次遍历算出所有账户的余额变动（不含期初余额），避免 O(A × N)
Map<String, int> balanceDeltas(
  List<LedgerTransaction> txs, {
  String cutoff = '9999-12-31',
}) {
  final deltas = <String, int>{};
  void add(String? id, int amount) {
    if (id == null || id.isEmpty) return;
    deltas[id] = (deltas[id] ?? 0) + amount;
  }

  for (final t in txs) {
    if (t.date.compareTo(cutoff) > 0) continue;
    switch (t.type) {
      case TxType.income:
        add(t.accountId, t.amount);
      case TxType.expense:
        add(t.accountId, -t.amount);
      case TxType.adjust:
        add(t.accountId, t.amount);
      case TxType.transfer:
        add(t.accountId, -t.amount);
        add(t.toAccountId, t.amount);
    }
  }
  return deltas;
}

/// 基于 balanceDeltas 的账户余额查询表
Map<String, int> balanceMap(
  List<LedgerTransaction> txs,
  List<Account> accounts, {
  String cutoff = '9999-12-31',
}) {
  final deltas = balanceDeltas(txs, cutoff: cutoff);
  return {
    for (final a in accounts) a.id: a.initialBalance + (deltas[a.id] ?? 0),
  };
}

AccountNature accountNature(Account account) => account.nature;

/// 截至某一天（含当天）的账户余额
int accountBalanceAt(
  List<LedgerTransaction> txs,
  Account account,
  String cutoff,
) {
  var balance = account.initialBalance;
  for (final t in txs) {
    if (t.date.compareTo(cutoff) > 0) continue;
    balance = _applyTx(balance, t, account.id);
  }
  return balance;
}

class AdjustTxPayload {
  const AdjustTxPayload({
    required this.amount,
    required this.accountId,
    required this.note,
    required this.date,
  });

  final int amount;
  final String accountId;
  final String note;
  final String date;
}

/// 余额校准：生成一笔调整记录，把账户当前余额对齐到目标值
AdjustTxPayload? adjustTransaction(
  Account account,
  List<LedgerTransaction> txs,
  int targetBalance, {
  String? date,
}) {
  final diff = targetBalance - accountBalance(txs, account);
  if (diff == 0) return null;
  return AdjustTxPayload(
    amount: diff,
    accountId: account.id,
    note: diff > 0 ? '余额调增' : '余额调减',
    date: date ?? todayKey(),
  );
}

class WorthItem {
  const WorthItem({
    required this.account,
    required this.balance,
    required this.share,
  });

  final Account account;
  final int balance;
  final double share;
}

class NetWorthSnapshot {
  const NetWorthSnapshot({
    required this.assets,
    required this.liabilities,
    required this.net,
    required this.assetItems,
    required this.liabilityItems,
  });

  final int assets;
  final int liabilities;
  final int net;
  final List<WorthItem> assetItems;
  final List<WorthItem> liabilityItems;
}

/// 资产负债快照：
/// - 资产账户余额直接计入资产（可为负）
/// - 负债账户余额为负时，绝对值计入负债；为正（溢缴）时计入资产
/// - 净资产 = 总资产 - 总负债 = 所有账户余额之和
NetWorthSnapshot netWorthAt(AppData data, String cutoff) {
  final rawAssets = <(Account, int)>[];
  final rawLiabilities = <(Account, int)>[];
  var assets = 0;
  var liabilities = 0;
  final balances = balanceMap(data.transactions, data.accounts, cutoff: cutoff);

  for (final account in data.accounts) {
    final balance = balances[account.id] ?? account.initialBalance;
    if (accountNature(account) == AccountNature.liability) {
      if (balance < 0) {
        final owed = -balance;
        liabilities += owed;
        rawLiabilities.add((account, owed));
      } else {
        assets += balance;
        rawAssets.add((account, balance));
      }
    } else {
      assets += balance;
      rawAssets.add((account, balance));
    }
  }

  var assetPositiveSum = 0;
  for (final (_, bal) in rawAssets) {
    if (bal > 0) assetPositiveSum += bal;
  }

  final assetItems = rawAssets
      .map(
        (e) => WorthItem(
          account: e.$1,
          balance: e.$2,
          share: assetPositiveSum > 0 ? max(e.$2, 0) / assetPositiveSum : 0,
        ),
      )
      .toList()
    ..sort((a, b) => b.balance.compareTo(a.balance));

  final liabilityItems = rawLiabilities
      .map(
        (e) => WorthItem(
          account: e.$1,
          balance: e.$2,
          share: liabilities > 0 ? e.$2 / liabilities : 0,
        ),
      )
      .toList()
    ..sort((a, b) => b.balance.compareTo(a.balance));

  return NetWorthSnapshot(
    assets: assets,
    liabilities: liabilities,
    net: assets - liabilities,
    assetItems: assetItems,
    liabilityItems: liabilityItems,
  );
}

class WorthTrendPoint {
  const WorthTrendPoint({
    required this.month,
    required this.assets,
    required this.liabilities,
    required this.net,
  });

  final String month;
  final int assets;
  final int liabilities;
  final int net;
}

List<WorthTrendPoint> balanceTrend(
  AppData data,
  String endMonth,
  int count, {
  String? today,
}) {
  final todayStr = today ?? todayKey();
  final nowMonth = todayStr.substring(0, 7);
  return List.generate(count, (i) {
    final month = addMonths(endMonth, i - count + 1);
    final cutoff = month == nowMonth ? todayStr : monthEndKey(month);
    final snapshot = netWorthAt(data, cutoff);
    return WorthTrendPoint(
      month: month,
      assets: snapshot.assets,
      liabilities: snapshot.liabilities,
      net: snapshot.net,
    );
  });
}

int totalBalance(AppData data) {
  final deltas = balanceDeltas(data.transactions);
  var sum = 0;
  for (final a in data.accounts) {
    sum += a.initialBalance + (deltas[a.id] ?? 0);
  }
  return sum;
}

/* ---------------- 预算 ---------------- */

Budget? findBudget(List<Budget> budgets, String month, String categoryId) {
  for (final b in budgets) {
    if (b.month == month && b.categoryId == categoryId) return b;
  }
  return null;
}

int spentFor(List<LedgerTransaction> txs, String month, String categoryId) {
  var total = 0;
  for (final t in txs) {
    if (t.type != TxType.expense || !t.date.startsWith(month)) continue;
    if (categoryId != 'all' && t.categoryId != categoryId) continue;
    total += t.amount;
  }
  return total;
}

/// 一次遍历统计本月各分类支出，供预算列表复用
Map<String, int> spentByCategory(List<LedgerTransaction> txs, String month) {
  final map = <String, int>{};
  for (final t in txs) {
    if (t.type != TxType.expense || !t.date.startsWith(month)) continue;
    map[t.categoryId] = (map[t.categoryId] ?? 0) + t.amount;
  }
  return map;
}

int spentFromMap(Map<String, int> map, String categoryId) {
  if (categoryId != 'all') return map[categoryId] ?? 0;
  var total = 0;
  for (final v in map.values) {
    total += v;
  }
  return total;
}

class BudgetStatus {
  const BudgetStatus({
    required this.budget,
    required this.spent,
    required this.remaining,
    required this.ratio,
    required this.over,
    required this.daysLeft,
    required this.dailyLeft,
  });

  final int budget;
  final int spent;
  final int remaining;
  final double ratio;
  final bool over;
  final int daysLeft;
  final double dailyLeft;
}

BudgetStatus budgetStatus(
  List<LedgerTransaction> txs,
  String month,
  Budget budget, {
  Map<String, int>? spends,
  DateTime? nowDate,
}) {
  final spent = spends != null
      ? spentFromMap(spends, budget.categoryId)
      : spentFor(txs, month, budget.categoryId);
  final remaining = budget.amount - spent;
  final now = nowDate ?? DateTime.now();
  final progress = monthProgress(month, now);
  final nowMonth = currentMonth(now);
  final daysLeft = month == nowMonth
      ? progress.left + 1
      : (progress.left > 0 ? progress.left : 0);
  return BudgetStatus(
    budget: budget.amount,
    spent: spent,
    remaining: remaining,
    ratio: budget.amount > 0 ? spent / budget.amount : 0,
    over: spent > budget.amount,
    daysLeft: daysLeft,
    dailyLeft: daysLeft > 0 ? max(remaining, 0) / daysLeft : 0,
  );
}

int daysLeftInMonth(String month) => monthProgress(month).left;

int daysTotal(String month) => daysInMonth(month);

/* ---------------- 日均预算提醒 ---------------- */

class DailyAllowance {
  const DailyAllowance({
    required this.budget,
    required this.spent,
    required this.remaining,
    required this.daysLeft,
    required this.todayAllow,
    required this.todaySpent,
    required this.overToday,
    required this.idealRatio,
    required this.actualRatio,
    required this.ahead,
  });

  final int budget;
  final int spent;
  final int remaining;
  final int daysLeft;
  final double todayAllow;
  final int todaySpent;
  final bool overToday;
  final double idealRatio;
  final double actualRatio;
  final bool ahead;
}

DateTime? _tryParseDateKey(String dateKey) {
  final parts = dateKey.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

DailyAllowance? dailyAllowance(
  List<LedgerTransaction> txs,
  String month,
  int budget, {
  String? today,
  DateTime? nowDate,
}) {
  if (budget <= 0) return null;
  final effectiveNow =
      nowDate ?? (today != null ? _tryParseDateKey(today) : null) ?? DateTime.now();
  final todayStr = today ?? todayKey(effectiveNow);
  final spent = spentFor(txs, month, 'all');
  final progress = monthProgress(month, effectiveNow);
  final nowMonth = currentMonth(effectiveNow);
  final daysLeft = month == nowMonth ? progress.left + 1 : max(1, progress.left);
  final remaining = budget - spent;
  var todaySpent = 0;
  for (final t in txs) {
    if (t.type == TxType.expense && t.date == todayStr) {
      todaySpent += t.amount;
    }
  }
  final todayAllow = max(0, remaining) / daysLeft;
  final idealRatio = progress.elapsed / progress.total;
  final actualRatio = spent / budget;
  return DailyAllowance(
    budget: budget,
    spent: spent,
    remaining: remaining,
    daysLeft: daysLeft,
    todayAllow: todayAllow,
    todaySpent: todaySpent,
    overToday: todaySpent > todayAllow,
    idealRatio: idealRatio,
    actualRatio: actualRatio,
    ahead: actualRatio > idealRatio * 1.15 && progress.elapsed < progress.total,
  );
}

/* ---------------- 年度总结 ---------------- */

class AnnualTopMonth {
  const AnnualTopMonth({required this.month, required this.amount});
  final String month;
  final int amount;
}

class AnnualTopCategory {
  const AnnualTopCategory({
    required this.name,
    required this.icon,
    required this.color,
    required this.count,
  });

  final String name;
  final String icon;
  final String color;
  final int count;
}

class AnnualSummary {
  const AnnualSummary({
    required this.year,
    required this.expense,
    required this.income,
    required this.net,
    required this.count,
    required this.monthsRecorded,
    required this.monthlyAvg,
    required this.topMonth,
    required this.topCategory,
  });

  final String year;
  final int expense;
  final int income;
  final int net;
  final int count;
  final int monthsRecorded;
  final double monthlyAvg;
  final AnnualTopMonth? topMonth;
  final AnnualTopCategory? topCategory;
}

AnnualSummary annualSummary(
  List<LedgerTransaction> txs,
  List<LedgerCategory> categories,
  String month,
) {
  final year = month.substring(0, 4);
  final catMap = {for (final c in categories) c.id: c};
  final byMonth = <String, int>{};
  final byCat = <String, int>{};
  var expense = 0;
  var income = 0;
  var count = 0;

  for (final t in txs) {
    if (!isMoneyTx(t)) continue;
    if (!t.date.startsWith(year)) continue;
    final m = t.date.substring(0, 7);
    count += 1;
    if (t.type == TxType.expense) {
      expense += t.amount;
      byMonth[m] = (byMonth[m] ?? 0) + t.amount;
      byCat[t.categoryId] = (byCat[t.categoryId] ?? 0) + 1;
    } else {
      income += t.amount;
    }
  }

  AnnualTopMonth? topMonth;
  for (final e in byMonth.entries) {
    if (topMonth == null || e.value > topMonth.amount) {
      topMonth = AnnualTopMonth(month: e.key, amount: e.value);
    }
  }

  String? topCatId;
  var topCatCount = 0;
  for (final e in byCat.entries) {
    if (e.value > topCatCount) {
      topCatId = e.key;
      topCatCount = e.value;
    }
  }
  final topCat = topCatId != null ? catMap[topCatId] : null;

  return AnnualSummary(
    year: year,
    expense: expense,
    income: income,
    net: income - expense,
    count: count,
    monthsRecorded: byMonth.length,
    monthlyAvg: byMonth.isNotEmpty ? expense / byMonth.length : 0,
    topMonth: topMonth,
    topCategory: topCat != null
        ? AnnualTopCategory(
            name: topCat.name,
            icon: topCat.icon,
            color: topCat.color,
            count: topCatCount,
          )
        : null,
  );
}

/* ---------------- 每日热力图 ---------------- */

class HeatDay {
  const HeatDay({
    required this.date,
    required this.expense,
    required this.income,
    required this.level,
  });

  final String date;
  final int expense;
  final int income;

  /// 0-4 档
  final int level;
}

class HeatmapData {
  const HeatmapData({
    required this.weeks,
    required this.days,
    required this.max,
    required this.total,
    required this.worst,
    required this.activeDays,
  });

  final List<List<HeatDay?>> weeks;
  final List<HeatDay> days;
  final int max;
  final int total;
  final HeatDay? worst;
  final int activeDays;
}

HeatmapData expenseHeatmap(List<LedgerTransaction> txs, String month) {
  final total = daysInMonth(month);
  final daily = <String, ({int expense, int income})>{};
  for (final t in txs) {
    if (!t.date.startsWith(month)) continue;
    if (!isMoneyTx(t)) continue;
    final entry = daily[t.date] ?? (expense: 0, income: 0);
    if (t.type == TxType.expense) {
      daily[t.date] = (expense: entry.expense + t.amount, income: entry.income);
    } else {
      daily[t.date] = (expense: entry.expense, income: entry.income + t.amount);
    }
  }

  var maxVal = 0;
  for (final v in daily.values) {
    if (v.expense > maxVal) maxVal = v.expense;
  }

  final days = <HeatDay>[];
  HeatDay? worst;
  var totalExpense = 0;
  var activeDays = 0;
  for (var d = 1; d <= total; d++) {
    final date = '$month-${pad2(d)}';
    final v = daily[date] ?? (expense: 0, income: 0);
    var level = 0;
    if (v.expense > 0 && maxVal > 0) {
      final ratio = v.expense / maxVal;
      level = ratio >= 0.75
          ? 4
          : ratio >= 0.5
          ? 3
          : ratio >= 0.25
          ? 2
          : 1;
    }
    final hd = HeatDay(
      date: date,
      expense: v.expense,
      income: v.income,
      level: level,
    );
    days.add(hd);
    totalExpense += v.expense;
    if (v.expense > 0) {
      activeDays += 1;
      if (worst == null || v.expense > worst.expense) worst = hd;
    }
  }

  final (:y, :m) = parseMonth(month);
  final firstWeekday = DateTime(y, m, 1).weekday - 1; // 周一为 0
  final weeks = <List<HeatDay?>>[];
  var current = List<HeatDay?>.filled(firstWeekday, null, growable: true);
  for (final day in days) {
    current.add(day);
    if (current.length == 7) {
      weeks.add(current);
      current = <HeatDay?>[];
    }
  }
  if (current.isNotEmpty) {
    while (current.length < 7) {
      current.add(null);
    }
    weeks.add(current);
  }

  return HeatmapData(
    weeks: weeks.length > 6 ? weeks.sublist(weeks.length - 6) : weeks,
    days: days,
    max: maxVal,
    total: totalExpense,
    worst: worst,
    activeDays: activeDays,
  );
}

/* ---------------- 时段对比 ---------------- */

class PeriodCompare {
  const PeriodCompare({
    required this.label,
    required this.current,
    required this.previous,
    required this.diff,
    required this.rate,
  });

  final String label;
  final int current;
  final int previous;
  final int diff;
  final double? rate;
}

int _sumExpense(Iterable<LedgerTransaction> txs) {
  var sum = 0;
  for (final t in txs) {
    if (t.type == TxType.expense) sum += t.amount;
  }
  return sum;
}

PeriodCompare _compare(String label, int current, int previous) {
  final diff = current - previous;
  return PeriodCompare(
    label: label,
    current: current,
    previous: previous,
    diff: diff,
    rate: previous > 0 ? (diff / previous) * 100 : null,
  );
}

/// 今天 vs 昨天、近 7 天 vs 前 7 天、本月 vs 上月同期
List<PeriodCompare> periodComparison(
  List<LedgerTransaction> txs, {
  String? today,
}) {
  final todayStr = today ?? todayKey();
  final yesterday = dayOffset(todayStr, -1);
  final thisMonth = todayStr.substring(0, 7);
  final prevMonth = addMonths(thisMonth, -1);
  final day = int.parse(todayStr.substring(8, 10));
  final sameDayPrevMonth =
      '$prevMonth-${pad2(min(day, daysInMonth(prevMonth)))}';

  final thisWeekFrom = dayOffset(todayStr, -6);
  final lastWeekFrom = dayOffset(todayStr, -13);
  final lastWeekTo = dayOffset(todayStr, -7);

  Iterable<LedgerTransaction> inRange(String from, String to) => txs.where(
    (t) => t.date.compareTo(from) >= 0 && t.date.compareTo(to) <= 0,
  );

  return [
    _compare(
      '今天 vs 昨天',
      _sumExpense(txs.where((t) => t.date == todayStr)),
      _sumExpense(txs.where((t) => t.date == yesterday)),
    ),
    _compare(
      '近 7 天 vs 前 7 天',
      _sumExpense(inRange(thisWeekFrom, todayStr)),
      _sumExpense(inRange(lastWeekFrom, lastWeekTo)),
    ),
    _compare(
      '本月 vs 上月同期',
      _sumExpense(inRange('$thisMonth-01', todayStr)),
      _sumExpense(inRange('$prevMonth-01', sameDayPrevMonth)),
    ),
  ];
}

/* ---------------- 固定支出 ---------------- */

class FixedItem {
  const FixedItem({
    required this.key,
    required this.name,
    required this.icon,
    required this.color,
    required this.categoryId,
    required this.monthlyAvg,
    required this.lastAmount,
    required this.months,
    required this.share,
  });

  final String key;
  final String name;
  final String icon;
  final String color;
  final String categoryId;
  final double monthlyAvg;
  final int lastAmount;
  final int months;
  final double share;
}

class FixedExpenseResult {
  const FixedExpenseResult({
    required this.items,
    required this.monthlyTotal,
    required this.total,
    required this.share,
    required this.monthsUsed,
  });

  final List<FixedItem> items;
  final double monthlyTotal;
  final int total;
  final double share;
  final int monthsUsed;
}

class _FixedGroup {
  _FixedGroup({required this.categoryId, required this.note});

  final String categoryId;
  final String note;
  final Map<String, int> byMonth = {};
  String lastDate = '';
  int lastAmount = 0;
}

FixedExpenseResult fixedExpenses(
  List<LedgerTransaction> txs,
  List<LedgerCategory> categories,
  String endMonth, {
  int months = 6,
}) {
  final monthSet = {
    for (var i = 0; i < months; i++) addMonths(endMonth, i - months + 1),
  };
  final catMap = {for (final c in categories) c.id: c};
  final groups = <String, _FixedGroup>{};
  var regularTotal = 0;

  for (final t in txs) {
    if (t.type != TxType.expense) continue;
    final month = t.date.substring(0, 7);
    if (!monthSet.contains(month)) continue;
    regularTotal += t.amount;
    final note = t.note.trim();
    final key = note.isNotEmpty
        ? 'note:${t.categoryId}:$note'
        : 'category:${t.categoryId}';
    final g = groups.putIfAbsent(
      key,
      () => _FixedGroup(categoryId: t.categoryId, note: note),
    );
    g.byMonth[month] = (g.byMonth[month] ?? 0) + t.amount;
    if (t.date.compareTo(g.lastDate) >= 0) {
      g.lastDate = t.date;
      g.lastAmount = t.amount;
    }
  }

  final minMonths = max(2, (months / 2).ceil());
  final rawItems = <FixedItem>[];
  var monthlyTotal = 0.0;
  var total = 0;

  for (final e in groups.entries) {
    final g = e.value;
    if (g.byMonth.length < minMonths) continue;
    var sum = 0;
    for (final v in g.byMonth.values) {
      sum += v;
    }
    final monthlyAvg = sum / g.byMonth.length;
    final cat = catMap[g.categoryId];
    rawItems.add(
      FixedItem(
        key: e.key,
        name: g.note.isNotEmpty ? g.note : (cat?.name ?? '未分类'),
        icon: cat?.icon ?? 'box',
        color: cat?.color ?? '#94a3b8',
        categoryId: g.categoryId,
        monthlyAvg: monthlyAvg,
        lastAmount: g.lastAmount,
        months: g.byMonth.length,
        share: 0,
      ),
    );
    monthlyTotal += monthlyAvg;
    total += sum;
  }

  rawItems.sort((a, b) => b.monthlyAvg.compareTo(a.monthlyAvg));
  final items = rawItems
      .map(
        (item) => FixedItem(
          key: item.key,
          name: item.name,
          icon: item.icon,
          color: item.color,
          categoryId: item.categoryId,
          monthlyAvg: item.monthlyAvg,
          lastAmount: item.lastAmount,
          months: item.months,
          share: monthlyTotal > 0 ? item.monthlyAvg / monthlyTotal : 0,
        ),
      )
      .toList();

  return FixedExpenseResult(
    items: items,
    monthlyTotal: monthlyTotal,
    total: total,
    share: regularTotal > 0 ? total / regularTotal : 0,
    monthsUsed: months,
  );
}

/* ---------------- 负债还款计划 ---------------- */

class PayoffForecast {
  const PayoffForecast({
    required this.months,
    required this.date,
    required this.monthlyInterest,
    required this.totalInterest,
    required this.feasible,
  });

  final int? months;
  final String? date;
  final int monthlyInterest;
  final int totalInterest;
  final bool feasible;
}

/// 按等额月供估算还清时间（含利息）
PayoffForecast forecastPayoff(
  int owed,
  int monthlyPayment, {
  double aprPercent = 0,
  String? fromMonth,
}) {
  final start = fromMonth ?? currentMonth();
  if (owed <= 0) {
    return PayoffForecast(
      months: 0,
      date: start,
      monthlyInterest: 0,
      totalInterest: 0,
      feasible: true,
    );
  }
  if (!aprPercent.isFinite) {
    return const PayoffForecast(
      months: null,
      date: null,
      monthlyInterest: 0,
      totalInterest: 0,
      feasible: false,
    );
  }
  final rate = max(0.0, aprPercent) / 100 / 12;
  final exactInterest = owed * rate;
  if (!exactInterest.isFinite || exactInterest > maxSafeCents) {
    return const PayoffForecast(
      months: null,
      date: null,
      monthlyInterest: 0,
      totalInterest: 0,
      feasible: false,
    );
  }
  final monthlyInterest = exactInterest.round();
  if (monthlyPayment <= 0) {
    return PayoffForecast(
      months: null,
      date: null,
      monthlyInterest: monthlyInterest,
      totalInterest: 0,
      feasible: false,
    );
  }
  if (rate > 0 && monthlyPayment <= exactInterest) {
    return PayoffForecast(
      months: null,
      date: null,
      monthlyInterest: monthlyInterest,
      totalInterest: 0,
      feasible: false,
    );
  }

  int months;
  if (rate == 0) {
    months = (owed / monthlyPayment).ceil();
  } else {
    final val =
        log(monthlyPayment / (monthlyPayment - exactInterest)) / log(1 + rate);
    if (!val.isFinite) {
      return PayoffForecast(
        months: null,
        date: null,
        monthlyInterest: monthlyInterest,
        totalInterest: 0,
        feasible: false,
      );
    }
    months = max(1, val.ceil());
  }
  if (months <= 0 || months > 1200) {
    return PayoffForecast(
      months: null,
      date: null,
      monthlyInterest: monthlyInterest,
      totalInterest: 0,
      feasible: false,
    );
  }

  final totalInterest = rate == 0
      ? 0
      : max(0, months * monthlyPayment - owed);
  return PayoffForecast(
    months: months,
    date: addMonths(start, months),
    monthlyInterest: monthlyInterest,
    totalInterest: totalInterest,
    feasible: true,
  );
}

/// 在目标月份内还清需要的月供（分）
int suggestPayment(int owed, String targetMonth, double apr, {String? from}) {
  if (owed <= 0 || !apr.isFinite) return 0;
  final start = parseMonth(from ?? currentMonth());
  final end = parseMonth(targetMonth);
  final months = max(1, (end.y - start.y) * 12 + (end.m - start.m));
  final rate = max(0.0, apr) / 100 / 12;
  if (rate == 0) return (owed / months).ceil();
  final denom = 1 - pow(1 + rate, -months);
  if (!denom.isFinite || denom <= 0) return (owed / months).ceil();
  final raw = (owed * rate) / denom;
  if (!raw.isFinite || raw > maxSafeCents) return 0;
  return raw.ceil();
}

enum PaymentSource { plan, history, none }

class DebtItem {
  const DebtItem({
    required this.account,
    this.plan,
    required this.owed,
    required this.principal,
    required this.repaid,
    required this.progress,
    required this.monthlyPayment,
    required this.paymentSource,
    required this.avgReduction,
    required this.forecast,
    required this.repaidThisMonth,
    required this.settled,
    required this.overPrincipal,
  });

  final Account account;
  final DebtPlan? plan;
  final int owed;
  final int principal;
  final int repaid;
  final double progress;
  final int monthlyPayment;
  final PaymentSource paymentSource;
  final int avgReduction;
  final PayoffForecast forecast;
  final int repaidThisMonth;
  final bool settled;
  final bool overPrincipal;
}

class DebtSummary {
  const DebtSummary({
    required this.items,
    required this.totalOwed,
    required this.totalPrincipal,
    required this.totalRepaid,
    required this.progress,
    required this.monthlyPayment,
    required this.monthsLeft,
    required this.payoffDate,
    required this.totalInterest,
    required this.repaidThisMonth,
    required this.settled,
    required this.stalled,
  });

  final List<DebtItem> items;
  final int totalOwed;
  final int totalPrincipal;
  final int totalRepaid;
  final double progress;
  final int monthlyPayment;
  final int? monthsLeft;
  final String? payoffDate;
  final int totalInterest;
  final int repaidThisMonth;
  final bool settled;
  final bool stalled;
}

int _averageReduction(int startBalance, int currentBalance) {
  final startDebt = max(0, -startBalance);
  final current = max(0, -currentBalance);
  final reduction = (startDebt - current) / 6;
  return reduction > 0 ? reduction.round() : 0;
}

DebtSummary debtSummary(AppData data, {String? today}) {
  final todayStr = today ?? todayKey();
  final items = <DebtItem>[];
  final plans = {for (final d in data.debts) d.accountId: d};
  final thisMonth = todayStr.substring(0, 7);
  final prevMonthEnd = monthEndKey(addMonths(thisMonth, -1));
  final startMonthEnd = monthEndKey(addMonths(thisMonth, -6));

  final nowBalances = balanceMap(data.transactions, data.accounts);
  final prevBalances = balanceMap(
    data.transactions,
    data.accounts,
    cutoff: prevMonthEnd,
  );
  final startBalances = balanceMap(
    data.transactions,
    data.accounts,
    cutoff: startMonthEnd,
  );

  for (final account in data.accounts) {
    if (accountNature(account) != AccountNature.liability) continue;
    final plan = plans[account.id];
    final balance = nowBalances[account.id] ?? account.initialBalance;
    final owed = max(0, -balance);
    final isTracked =
        plan != null ||
        account.initialBalance < 0 ||
        owed > 0 ||
        (!account.archived && account.dueDay != null);
    if (!isTracked) continue;

    final principal = plan?.principal ?? max(owed, account.initialBalance.abs());
    final repaid = principal - owed;
    final progress = principal > 0 ? clampDouble(repaid / principal, 0, 1) : 0.0;
    final avgReduction = _averageReduction(
      startBalances[account.id] ?? account.initialBalance,
      balance,
    );
    final monthlyPayment = (plan != null && plan.monthlyPayment > 0)
        ? plan.monthlyPayment
        : avgReduction;
    final paymentSource = (plan != null && plan.monthlyPayment > 0)
        ? PaymentSource.plan
        : (avgReduction > 0 ? PaymentSource.history : PaymentSource.none);
    final forecast = forecastPayoff(
      owed,
      monthlyPayment,
      aprPercent: plan?.apr ?? 0,
      fromMonth: thisMonth,
    );
    final prevOwed = max(0, -(prevBalances[account.id] ?? account.initialBalance));

    items.add(
      DebtItem(
        account: account,
        plan: plan,
        owed: owed,
        principal: principal,
        repaid: repaid,
        progress: progress,
        monthlyPayment: monthlyPayment,
        paymentSource: paymentSource,
        avgReduction: avgReduction,
        forecast: forecast,
        repaidThisMonth: max(0, prevOwed - owed),
        settled: owed <= 0,
        overPrincipal: owed > principal,
      ),
    );
  }

  items.sort((a, b) => b.owed.compareTo(a.owed));
  final active = items.where((i) => i.owed > 0).toList();
  final totalOwed = items.fold(0, (s, i) => s + i.owed);
  final totalPrincipal = items.fold(0, (s, i) => s + i.principal);
  final totalRepaid = totalPrincipal - totalOwed;
  final monthlyPayment = items.fold(0, (s, i) => s + i.monthlyPayment);
  final stalled = active.any((i) => i.forecast.months == null);
  final int? monthsLeft = active.isEmpty
      ? 0
      : stalled
      ? null
      : active.fold<int>(0, (m, i) => max(m, i.forecast.months ?? 0));
  final payoffDate = monthsLeft == null ? null : addMonths(thisMonth, monthsLeft);
  final totalInterest = active.fold(0, (s, i) => s + i.forecast.totalInterest);
  final repaidThisMonth = items.fold(0, (s, i) => s + i.repaidThisMonth);

  return DebtSummary(
    items: items,
    totalOwed: totalOwed,
    totalPrincipal: totalPrincipal,
    totalRepaid: totalRepaid,
    progress: totalPrincipal > 0
        ? clampDouble(totalRepaid / totalPrincipal, 0, 1)
        : 0,
    monthlyPayment: monthlyPayment,
    monthsLeft: monthsLeft,
    payoffDate: payoffDate,
    totalInterest: totalInterest,
    repaidThisMonth: repaidThisMonth,
    settled: active.isEmpty,
    stalled: stalled,
  );
}

class DebtProjectionPoint {
  const DebtProjectionPoint({required this.month, required this.balance});

  final String month;
  final int balance;
}

/// 未来若干个月的总欠款走势
List<DebtProjectionPoint> debtProjection(
  List<DebtItem> items, {
  int maxMonths = 600,
  String? startMonth,
}) {
  final active = items.where((i) => i.owed > 0).toList();
  if (active.isEmpty) return const [];
  final start = startMonth ?? currentMonth();
  final balances = active.map((i) => i.owed.toDouble()).toList();
  final payments = active.map((i) => i.monthlyPayment.toDouble()).toList();
  final rates = active
      .map((i) {
        final raw = i.plan?.apr ?? 0;
        final safe = raw.isFinite ? clampDouble(raw, 0, 100) : 0.0;
        return safe / 100 / 12;
      })
      .toList();

  final points = <DebtProjectionPoint>[
    DebtProjectionPoint(
      month: start,
      balance: balances.fold(0.0, (s, v) => s + v).round(),
    ),
  ];

  for (var m = 1; m <= maxMonths; m++) {
    var alive = false;
    for (var i = 0; i < balances.length; i++) {
      if (balances[i] <= 0) continue;
      final next = balances[i] * (1 + rates[i]) - payments[i];
      if (!next.isFinite || next > maxSafeCents) {
        balances[i] = maxSafeCents.toDouble();
        alive = true;
      } else if (next > 0.5) {
        balances[i] = next;
        alive = true;
      } else {
        balances[i] = 0;
      }
    }
    final month = addMonths(start, m);
    final totalDouble = balances.fold(0.0, (s, v) => s + v);
    if (!totalDouble.isFinite) break;
    final total = max(0, totalDouble.round());
    points.add(DebtProjectionPoint(month: month, balance: total));
    if (!alive) break;
  }
  return points;
}

/* ---------------- 还款日历 ---------------- */

enum RepaymentStatus { overdue, today, upcoming, partial, paid, settled }

const Map<RepaymentStatus, int> _repaymentPriority = {
  RepaymentStatus.overdue: 6,
  RepaymentStatus.today: 5,
  RepaymentStatus.partial: 4,
  RepaymentStatus.upcoming: 3,
  RepaymentStatus.paid: 2,
  RepaymentStatus.settled: 1,
};

bool _isPendingStatus(RepaymentStatus status) =>
    status == RepaymentStatus.overdue ||
    status == RepaymentStatus.today ||
    status == RepaymentStatus.partial ||
    status == RepaymentStatus.upcoming;

class RepaymentItem {
  const RepaymentItem({
    required this.account,
    this.plan,
    required this.dueDay,
    required this.date,
    required this.owed,
    required this.expectedAmount,
    required this.repaidInMonth,
    required this.remainingAmount,
    required this.daysDiff,
    required this.status,
  });

  final Account account;
  final DebtPlan? plan;
  final int dueDay;
  final String date;
  final int owed;
  final int expectedAmount;
  final int repaidInMonth;
  final int remainingAmount;
  final int daysDiff;
  final RepaymentStatus status;
}

class RepaymentCalendarDay {
  const RepaymentCalendarDay({
    required this.date,
    required this.day,
    required this.items,
    required this.totalExpected,
    required this.totalRemaining,
    required this.status,
  });

  final String date;
  final int day;
  final List<RepaymentItem> items;
  final int totalExpected;
  final int totalRemaining;
  final RepaymentStatus? status;
}

class RepaymentCalendarData {
  const RepaymentCalendarData({
    required this.month,
    required this.weeks,
    required this.days,
    required this.items,
    required this.dueDaysCount,
    required this.totalExpected,
    required this.totalRepaid,
    required this.totalRemaining,
    required this.overdueCount,
    required this.todayCount,
    required this.pendingCount,
    required this.nextDue,
  });

  final String month;
  final List<List<RepaymentCalendarDay?>> weeks;
  final List<RepaymentCalendarDay> days;
  final List<RepaymentItem> items;
  final int dueDaysCount;
  final int totalExpected;
  final int totalRepaid;
  final int totalRemaining;
  final int overdueCount;
  final int todayCount;
  final int pendingCount;
  final RepaymentItem? nextDue;
}

/// 某月的实际还款日期（例如每月 31 日在 2 月落到 28/29 日）
String dueDateInMonth(String month, int dueDay) {
  final maxDay = daysInMonth(month);
  final day = dueDay.clamp(1, maxDay);
  return '$month-${pad2(day)}';
}

/// 构建指定月份的还款日历（单次遍历 O(A + N)）
RepaymentCalendarData repaymentCalendar(
  AppData data,
  String month, {
  String? today,
}) {
  final todayStr = today ?? todayKey();
  final balances = balanceMap(data.transactions, data.accounts);
  final plans = {for (final d in data.debts) d.accountId: d};

  // 显式按流水类型统计当月流入负债账户的还款额（转入 + 收入）
  final repaidByAccount = <String, int>{};
  for (final t in data.transactions) {
    if (!t.date.startsWith(month)) continue;
    if (t.type == TxType.transfer && t.toAccountId != null) {
      repaidByAccount[t.toAccountId!] =
          (repaidByAccount[t.toAccountId!] ?? 0) + t.amount;
    } else if (t.type == TxType.income) {
      repaidByAccount[t.accountId] =
          (repaidByAccount[t.accountId] ?? 0) + t.amount;
    }
  }

  final items = <RepaymentItem>[];
  for (final account in data.accounts) {
    if (account.archived) continue;
    if (accountNature(account) != AccountNature.liability) continue;
    final dueDay = account.dueDay;
    if (dueDay == null) continue;

    final balance = balances[account.id] ?? account.initialBalance;
    final owed = max(0, -balance);
    final repaidInMonth = repaidByAccount[account.id] ?? 0;
    final plan = plans[account.id];
    final planPay = (plan != null && plan.monthlyPayment > 0)
        ? plan.monthlyPayment
        : 0;
    final date = dueDateInMonth(month, dueDay);
    final daysDiff = diffDays(todayStr, date);

    var expectedAmount = 0;
    var remainingAmount = 0;
    RepaymentStatus status;

    if (planPay > 0) {
      if (owed == 0 && repaidInMonth == 0) {
        status = RepaymentStatus.settled;
      } else {
        expectedAmount = min(planPay, owed + repaidInMonth);
        remainingAmount = max(0, min(expectedAmount - repaidInMonth, owed));
        if (remainingAmount == 0) {
          status = RepaymentStatus.paid;
        } else if (date.compareTo(todayStr) < 0) {
          status = RepaymentStatus.overdue;
        } else if (date == todayStr) {
          status = RepaymentStatus.today;
        } else if (repaidInMonth > 0) {
          status = RepaymentStatus.partial;
        } else {
          status = RepaymentStatus.upcoming;
        }
      }
    } else if (repaidInMonth > 0) {
      expectedAmount = repaidInMonth;
      remainingAmount = 0;
      status = RepaymentStatus.paid;
    } else if (owed > 0) {
      expectedAmount = owed;
      remainingAmount = owed;
      status = date.compareTo(todayStr) < 0
          ? RepaymentStatus.overdue
          : date == todayStr
          ? RepaymentStatus.today
          : RepaymentStatus.upcoming;
    } else {
      status = RepaymentStatus.settled;
    }

    items.add(
      RepaymentItem(
        account: account,
        plan: plan,
        dueDay: dueDay,
        date: date,
        owed: owed,
        expectedAmount: expectedAmount,
        repaidInMonth: repaidInMonth,
        remainingAmount: remainingAmount,
        daysDiff: daysDiff,
        status: status,
      ),
    );
  }

  items.sort((a, b) {
    if (a.date != b.date) return a.date.compareTo(b.date);
    if (b.remainingAmount != a.remainingAmount) {
      return b.remainingAmount.compareTo(a.remainingAmount);
    }
    return b.owed.compareTo(a.owed);
  });

  final byDate = <String, List<RepaymentItem>>{};
  for (final item in items) {
    byDate.putIfAbsent(item.date, () => <RepaymentItem>[]).add(item);
  }

  final totalDays = daysInMonth(month);
  final days = <RepaymentCalendarDay>[];
  for (var d = 1; d <= totalDays; d++) {
    final date = '$month-${pad2(d)}';
    final list = byDate[date] ?? const <RepaymentItem>[];
    RepaymentStatus? status;
    var totalExpected = 0;
    var totalRemaining = 0;
    for (final item in list) {
      totalExpected += item.expectedAmount;
      totalRemaining += item.remainingAmount;
      if (status == null ||
          _repaymentPriority[item.status]! > _repaymentPriority[status]!) {
        status = item.status;
      }
    }
    days.add(
      RepaymentCalendarDay(
        date: date,
        day: d,
        items: list,
        totalExpected: totalExpected,
        totalRemaining: totalRemaining,
        status: status,
      ),
    );
  }

  final (:y, :m) = parseMonth(month);
  final firstWeekday = DateTime(y, m, 1).weekday - 1;
  final weeks = <List<RepaymentCalendarDay?>>[];
  var current = List<RepaymentCalendarDay?>.filled(
    firstWeekday,
    null,
    growable: true,
  );
  for (final day in days) {
    current.add(day);
    if (current.length == 7) {
      weeks.add(current);
      current = <RepaymentCalendarDay?>[];
    }
  }
  if (current.isNotEmpty) {
    while (current.length < 7) {
      current.add(null);
    }
    weeks.add(current);
  }

  var totalExpected = 0;
  var totalRepaid = 0;
  var totalRemaining = 0;
  var overdueCount = 0;
  var todayCount = 0;
  var pendingCount = 0;
  RepaymentItem? nextDue;

  for (final item in items) {
    totalExpected += item.expectedAmount;
    totalRepaid += item.repaidInMonth;
    totalRemaining += item.remainingAmount;
    if (item.status == RepaymentStatus.overdue) overdueCount += 1;
    if (item.status == RepaymentStatus.today) todayCount += 1;
    if (_isPendingStatus(item.status)) {
      pendingCount += 1;
      nextDue ??= item;
    }
  }

  return RepaymentCalendarData(
    month: month,
    weeks: weeks,
    days: days,
    items: items,
    dueDaysCount: byDate.length,
    totalExpected: totalExpected,
    totalRepaid: totalRepaid,
    totalRemaining: totalRemaining,
    overdueCount: overdueCount,
    todayCount: todayCount,
    pendingCount: pendingCount,
    nextDue: nextDue,
  );
}

/// 近期需要关注的未还清还款（含逾期、今日、未来 withinDays 天，支持跨月/跨年）
List<RepaymentItem> upcomingRepayments(
  AppData data, {
  int withinDays = 7,
  String? today,
}) {
  final todayStr = today ?? todayKey();
  final thisMonth = todayStr.substring(0, 7);
  final calThis = repaymentCalendar(data, thisMonth, today: todayStr);
  final result = <RepaymentItem>[];
  final seenAccounts = <String>{};

  for (final item in calThis.items) {
    if (!_isPendingStatus(item.status)) continue;
    if (item.daysDiff <= withinDays) {
      result.add(item);
      seenAccounts.add(item.account.id);
    }
  }

  if (diffDays(todayStr, monthEndKey(thisMonth)) < withinDays) {
    final calNext = repaymentCalendar(
      data,
      addMonths(thisMonth, 1),
      today: todayStr,
    );
    for (final item in calNext.items) {
      if (!_isPendingStatus(item.status)) continue;
      if (seenAccounts.contains(item.account.id)) continue;
      if (item.daysDiff <= withinDays) {
        result.add(item);
        seenAccounts.add(item.account.id);
      }
    }
  }

  result.sort((a, b) {
    if (a.date != b.date) return a.date.compareTo(b.date);
    return b.remainingAmount.compareTo(a.remainingAmount);
  });
  return result;
}

/* ---------------- 连续超支 ---------------- */

class OverspendSignal {
  const OverspendSignal({
    required this.streak,
    required this.average,
    required this.allowance,
  });

  final int streak;
  final double average;
  final double allowance;
}

OverspendSignal overspendStreak(
  List<LedgerTransaction> txs,
  double allowance, {
  String? today,
}) {
  if (allowance <= 0) {
    return const OverspendSignal(streak: 0, average: 0, allowance: 0);
  }
  final byDay = <String, int>{};
  for (final t in txs) {
    if (t.type != TxType.expense) continue;
    byDay[t.date] = (byDay[t.date] ?? 0) + t.amount;
  }
  var streak = 0;
  var sum = 0;
  var cursor = today ?? todayKey();
  for (var i = 0; i < 30; i++) {
    final spent = byDay[cursor] ?? 0;
    if (i == 0 && spent == 0) {
      cursor = dayOffset(cursor, -1);
      continue;
    }
    if (spent <= allowance) break;
    streak += 1;
    sum += spent;
    cursor = dayOffset(cursor, -1);
  }
  return OverspendSignal(
    streak: streak,
    average: streak > 0 ? sum / streak : 0,
    allowance: allowance,
  );
}

/* ---------------- 快捷记账解析 ---------------- */

class ParsedQuickAdd {
  const ParsedQuickAdd({
    required this.amount,
    required this.categoryId,
    required this.categoryName,
    required this.note,
  });

  final int amount;
  final String? categoryId;
  final String? categoryName;
  final String note;
}

final RegExp _amountPattern = RegExp(
  r'(?:^|\s)(\d{1,7}(?:\.\d{1,2})?)(?:\s*元)?(?=\s|$)',
);

/// 解析“早餐 12”“打车 25.5元”这类输入
ParsedQuickAdd? parseQuickAdd(
  String text,
  List<LedgerCategory> categories, {
  MoneyType type = MoneyType.expense,
}) {
  final raw = text.trim();
  if (raw.isEmpty) return null;
  final match = _amountPattern.firstMatch(raw);
  if (match == null) return null;
  final amount = parseAmountText(match.group(1)!);
  if (amount <= 0) return null;

  final rest =
      '${raw.substring(0, match.start)} ${raw.substring(match.end)}'
          .replaceAll('元', ' ')
          .trim()
          .replaceAll(RegExp(r'\s+'), ' ');

  final active = categories
      .where((c) => c.type == type && !c.archived)
      .toList();
  LedgerCategory? matched;
  for (final c in active) {
    if (rest == c.name) {
      matched = c;
      break;
    }
  }
  if (matched == null && type == MoneyType.expense && rest.startsWith('早餐')) {
    for (final c in active) {
      if (c.name == '餐饮') {
        matched = c;
        break;
      }
    }
  }

  return ParsedQuickAdd(
    amount: amount,
    categoryId: matched?.id,
    categoryName: matched?.name,
    note: matched != null && rest == matched.name ? '' : rest,
  );
}

class _SuggestGroup {
  _SuggestGroup({required this.last, required this.sum}) : count = 1;
  int count;
  LedgerTransaction last;
  int sum;
}

/// 根据历史记录生成快捷记账模板：按“分类 + 备注”统计最近 90 天出现次数
List<QuickTemplate> suggestTemplates(
  List<LedgerTransaction> txs, {
  int limit = 4,
  String? today,
}) {
  final cutoff = dayOffset(today ?? todayKey(), -90);
  final groups = <String, _SuggestGroup>{};
  for (final t in txs) {
    if (t.type != TxType.expense || t.date.compareTo(cutoff) < 0) continue;
    final key = '${t.categoryId}|${t.note.trim()}';
    final g = groups[key];
    if (g != null) {
      g.count += 1;
      g.sum += t.amount;
      if (t.date.compareTo(g.last.date) >= 0) g.last = t;
    } else {
      groups[key] = _SuggestGroup(last: t, sum: t.amount);
    }
  }

  final eligible = groups.values.where((g) => g.count >= 2).toList()
    ..sort((a, b) => b.count.compareTo(a.count));

  final now = DateTime.now().millisecondsSinceEpoch;
  return [
    for (var i = 0; i < min(limit, eligible.length); i++)
      QuickTemplate(
        id: 'suggest-$i',
        label: eligible[i].last.note.trim().isNotEmpty
            ? eligible[i].last.note.trim()
            : '常用记账',
        type: MoneyType.expense,
        amount: (eligible[i].sum / eligible[i].count).round(),
        categoryId: eligible[i].last.categoryId,
        accountId: eligible[i].last.accountId,
        note: eligible[i].last.note,
        createdAt: now,
      ),
  ];
}

/* ---------------- 周期账单 ---------------- */

/// 在给定日期上加周期（支持 monthly anchorDay 锚定日）
String nextRecurringDate(
  String date,
  RecurrenceRule rule,
  int interval, {
  int? anchorDay,
}) {
  final parts = date.split('-');
  final y = int.parse(parts[0]);
  final m = int.parse(parts[1]);
  final d = int.parse(parts[2]);
  final step = max(1, interval);

  if (rule == RecurrenceRule.daily) {
    return dayOffset(date, step);
  }
  if (rule == RecurrenceRule.weekly) {
    return dayOffset(date, step * 7);
  }
  if (rule == RecurrenceRule.yearly) {
    final targetMonth = '${y + step}-${pad2(m)}';
    final maxDay = daysInMonth(targetMonth);
    final day = min(max(1, anchorDay ?? d), maxDay);
    return '$targetMonth-${pad2(day)}';
  }
  final monthIndex = y * 12 + (m - 1) + step;
  final ty = monthIndex ~/ 12;
  final tm = (monthIndex % 12) + 1;
  final targetMonth = '$ty-${pad2(tm)}';
  final maxDay = daysInMonth(targetMonth);
  final day = min(max(1, anchorDay ?? d), maxDay);
  return '$targetMonth-${pad2(day)}';
}

class DueInstancesResult {
  const DueInstancesResult({required this.dates, required this.nextDate});

  final List<String> dates;
  final String nextDate;
}

/// 计算某条周期规则到今天为止应该生成的所有账单日期（不改动原对象）
DueInstancesResult dueInstances(RecurringRule rule, {String? today}) {
  final todayStr = today ?? todayKey();
  final dates = <String>[];
  final anchor = rule.anchorDay ?? int.parse(rule.nextDate.substring(8, 10));
  final endDate = rule.endDate;
  final hasEnd = endDate != null && endDate.isNotEmpty;
  var cursor = rule.nextDate;
  var guard = 0;
  while (cursor.compareTo(todayStr) <= 0 &&
      (!hasEnd || cursor.compareTo(endDate) <= 0) &&
      guard < 500) {
    dates.add(cursor);
    cursor = nextRecurringDate(
      cursor,
      rule.rule,
      rule.interval,
      anchorDay: anchor,
    );
    guard += 1;
  }
  return DueInstancesResult(dates: dates, nextDate: cursor);
}
