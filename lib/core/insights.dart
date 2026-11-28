import 'dart:math';

import 'models.dart';
import 'stats.dart';
import 'utils.dart';

/* ================================================================
   连续记账
   ================================================================ */

class StreakInfo {
  const StreakInfo({
    required this.current,
    required this.best,
    required this.totalDays,
    required this.lastDate,
  });

  /// 当前连续天数（今天还没记时从昨天算，避免白天掉链子）
  final int current;

  /// 历史最长连续天数
  final int best;

  /// 累计记账天数
  final int totalDays;
  final String? lastDate;
}

StreakInfo recordStreak(List<LedgerTransaction> txs, {String? today}) {
  final todayStr = today ?? todayKey();
  final days = <String>{
    for (final t in txs)
      if (isMoneyTx(t)) t.date,
  };
  if (days.isEmpty) {
    return const StreakInfo(current: 0, best: 0, totalDays: 0, lastDate: null);
  }

  final dates = days.toList()..sort();
  var best = 1;
  var run = 1;
  for (var i = 1; i < dates.length; i++) {
    run = dayOffset(dates[i - 1], 1) == dates[i] ? run + 1 : 1;
    if (run > best) best = run;
  }

  var cursor = days.contains(todayStr) ? todayStr : dayOffset(todayStr, -1);
  var current = 0;
  while (days.contains(cursor)) {
    current += 1;
    cursor = dayOffset(cursor, -1);
  }

  return StreakInfo(
    current: current,
    best: best,
    totalDays: dates.length,
    lastDate: dates.last,
  );
}

String greetingFor([DateTime? date]) {
  final h = (date ?? DateTime.now()).hour;
  if (h < 5) return '夜深了';
  if (h < 9) return '早上好';
  if (h < 12) return '上午好';
  if (h < 14) return '中午好';
  if (h < 18) return '下午好';
  if (h < 23) return '晚上好';
  return '夜深了';
}

/* ================================================================
   成就徽章（15 枚，保持原情绪化文案）
   ================================================================ */

enum BadgeUnit { count, days, money, flag }

class LedgerBadge {
  const LedgerBadge({
    required this.id,
    required this.name,
    required this.desc,
    required this.icon,
    required this.color,
    required this.unit,
    required this.goal,
    required this.value,
    required this.progress,
    required this.unlocked,
  });

  final String id;
  final String name;
  final String desc;
  final String icon;
  final String color;
  final BadgeUnit unit;
  final int goal;
  final int value;
  final double progress;
  final bool unlocked;
}

class _BadgeContext {
  const _BadgeContext({
    required this.txCount,
    required this.streak,
    required this.netWorth,
    required this.positiveMonths,
    required this.budgetKeptMonths,
    required this.budgetsSet,
    required this.debtSettled,
    required this.recurringCount,
    required this.templateCount,
  });

  final int txCount;
  final StreakInfo streak;
  final int netWorth;
  final int positiveMonths;
  final int budgetKeptMonths;
  final int budgetsSet;
  final bool debtSettled;
  final int recurringCount;
  final int templateCount;
}

class _BadgeDef {
  const _BadgeDef({
    required this.id,
    required this.name,
    required this.desc,
    required this.icon,
    required this.color,
    required this.unit,
    required this.goal,
    required this.valueOf,
  });

  final String id;
  final String name;
  final String desc;
  final String icon;
  final String color;
  final BadgeUnit unit;
  final int goal;
  final int Function(_BadgeContext ctx) valueOf;
}

const String _blue = '#4c6fff';
const String _green = '#10b981';
const String _orange = '#f59e0b';
const String _cyan = '#06b6d4';
const String _purple = '#8b5cf6';
const String _red = '#ef4444';

final List<_BadgeDef> _badgeDefs = [
  _BadgeDef(
    id: 'first-tx',
    name: '第一笔',
    desc: '记下第一笔账，账本正式开张',
    icon: 'sparkle',
    color: _blue,
    unit: BadgeUnit.count,
    goal: 1,
    valueOf: (c) => c.txCount,
  ),
  _BadgeDef(
    id: 'tx-50',
    name: '小有记录',
    desc: '累计记账 50 笔',
    icon: 'list',
    color: _cyan,
    unit: BadgeUnit.count,
    goal: 50,
    valueOf: (c) => c.txCount,
  ),
  _BadgeDef(
    id: 'tx-200',
    name: '账本达人',
    desc: '累计记账 200 笔',
    icon: 'book',
    color: _purple,
    unit: BadgeUnit.count,
    goal: 200,
    valueOf: (c) => c.txCount,
  ),
  _BadgeDef(
    id: 'tx-500',
    name: '一丝不苟',
    desc: '累计记账 500 笔',
    icon: 'award',
    color: _orange,
    unit: BadgeUnit.count,
    goal: 500,
    valueOf: (c) => c.txCount,
  ),
  _BadgeDef(
    id: 'streak-7',
    name: '一周不落',
    desc: '连续记账 7 天',
    icon: 'flame',
    color: _orange,
    unit: BadgeUnit.days,
    goal: 7,
    valueOf: (c) => c.streak.best,
  ),
  _BadgeDef(
    id: 'streak-30',
    name: '月度坚持',
    desc: '连续记账 30 天',
    icon: 'flame',
    color: _red,
    unit: BadgeUnit.days,
    goal: 30,
    valueOf: (c) => c.streak.best,
  ),
  _BadgeDef(
    id: 'streak-100',
    name: '百日成金',
    desc: '连续记账 100 天',
    icon: 'flame',
    color: _purple,
    unit: BadgeUnit.days,
    goal: 100,
    valueOf: (c) => c.streak.best,
  ),
  _BadgeDef(
    id: 'budget-set',
    name: '有目标的人',
    desc: '第一次设置月度预算',
    icon: 'target',
    color: _green,
    unit: BadgeUnit.flag,
    goal: 1,
    valueOf: (c) => c.budgetsSet > 0 ? 1 : 0,
  ),
  _BadgeDef(
    id: 'budget-kept',
    name: '说到做到',
    desc: '完整一个月没有超预算',
    icon: 'shield',
    color: _green,
    unit: BadgeUnit.flag,
    goal: 1,
    valueOf: (c) => c.budgetKeptMonths > 0 ? 1 : 0,
  ),
  _BadgeDef(
    id: 'debt-free',
    name: '无债一身轻',
    desc: '把一笔负债还到零',
    icon: 'check',
    color: _green,
    unit: BadgeUnit.flag,
    goal: 1,
    valueOf: (c) => c.debtSettled ? 1 : 0,
  ),
  _BadgeDef(
    id: 'save-10k',
    name: '第一桶金',
    desc: '净资产达到 ¥10,000',
    icon: 'money',
    color: _blue,
    unit: BadgeUnit.money,
    goal: 1000000,
    valueOf: (c) => max(0, c.netWorth),
  ),
  _BadgeDef(
    id: 'save-100k',
    name: '十万里程碑',
    desc: '净资产达到 ¥100,000',
    icon: 'invest',
    color: _purple,
    unit: BadgeUnit.money,
    goal: 10000000,
    valueOf: (c) => max(0, c.netWorth),
  ),
  _BadgeDef(
    id: 'positive-months',
    name: '稳步向前',
    desc: '有 3 个月是收入大于支出',
    icon: 'trending-up',
    color: _green,
    unit: BadgeUnit.count,
    goal: 3,
    valueOf: (c) => c.positiveMonths,
  ),
  _BadgeDef(
    id: 'recurring',
    name: '自动生活',
    desc: '创建第一个周期账单',
    icon: 'repeat',
    color: _cyan,
    unit: BadgeUnit.flag,
    goal: 1,
    valueOf: (c) => c.recurringCount > 0 ? 1 : 0,
  ),
  _BadgeDef(
    id: 'template',
    name: '熟能生巧',
    desc: '保存第一个快捷模板',
    icon: 'zap',
    color: _orange,
    unit: BadgeUnit.flag,
    goal: 1,
    valueOf: (c) => c.templateCount > 0 ? 1 : 0,
  ),
];

List<LedgerBadge> buildBadges(AppData data, {String? today}) {
  final todayStr = today ?? todayKey();
  final streak = recordStreak(data.transactions, today: todayStr);
  final thisMonth = todayStr.substring(0, 7);
  var positiveMonths = 0;
  var budgetKeptMonths = 0;
  for (var i = 1; i <= 6; i++) {
    final month = addMonths(thisMonth, -i);
    final summary = summarize(txInMonth(data.transactions, month));
    if (summary.count > 0 && summary.net > 0) positiveMonths += 1;
    final budget = findBudget(data.budgets, month, 'all');
    if (budget != null && summary.expense <= budget.amount) {
      budgetKeptMonths += 1;
    }
  }

  final balances = balanceMap(data.transactions, data.accounts);
  var netWorth = 0;
  for (final v in balances.values) {
    netWorth += v;
  }
  final debtAccountIds = data.debts.map((d) => d.accountId).toSet();
  final trackedLiabilities = data.accounts.where(
    (a) =>
        accountNature(a) == AccountNature.liability &&
        (a.initialBalance < 0 || debtAccountIds.contains(a.id)),
  );
  final debtSettled =
      trackedLiabilities.isNotEmpty &&
      trackedLiabilities.every(
        (a) => -(balances[a.id] ?? a.initialBalance) <= 0,
      );

  final ctx = _BadgeContext(
    txCount: data.transactions.length,
    streak: streak,
    netWorth: netWorth,
    positiveMonths: positiveMonths,
    budgetKeptMonths: budgetKeptMonths,
    budgetsSet: data.budgets.length,
    debtSettled: debtSettled,
    recurringCount: data.recurring.length,
    templateCount: data.templates.length,
  );

  final seen = data.settings.seenBadges.toSet();
  return _badgeDefs.map((def) {
    final value = def.valueOf(ctx);
    final unlocked = seen.contains(def.id) || value >= def.goal;
    return LedgerBadge(
      id: def.id,
      name: def.name,
      desc: def.desc,
      icon: def.icon,
      color: def.color,
      unit: def.unit,
      goal: def.goal,
      value: value,
      progress: unlocked ? 1.0 : clampDouble(value / def.goal, 0, 1),
      unlocked: unlocked,
    );
  }).toList();
}

String badgeProgressLabel(LedgerBadge badge) {
  if (badge.unlocked) return '已解锁';
  switch (badge.unit) {
    case BadgeUnit.money:
      return '${yuan(badge.value, decimals: 0)} / ${yuan(badge.goal, decimals: 0)}';
    case BadgeUnit.days:
      return '${badge.value} / ${badge.goal} 天';
    case BadgeUnit.count:
      return '${badge.value} / ${badge.goal}';
    case BadgeUnit.flag:
      return '未达成';
  }
}

/* ================================================================
   月度回顾
   ================================================================ */

class RecapCategory {
  const RecapCategory({
    required this.name,
    required this.icon,
    required this.color,
    required this.amount,
    required this.count,
    required this.share,
  });

  final String name;
  final String icon;
  final String color;
  final int amount;
  final int count;
  final double share;
}

class RecapBiggest {
  const RecapBiggest({
    required this.amount,
    this.category,
    required this.note,
    required this.date,
  });

  final int amount;
  final LedgerCategory? category;
  final String note;
  final String date;
}

class RecapBudget {
  const RecapBudget({
    required this.amount,
    required this.spent,
    required this.ratio,
    required this.kept,
  });

  final int amount;
  final int spent;
  final double ratio;
  final bool kept;
}

class MonthlyRecap {
  const MonthlyRecap({
    required this.month,
    required this.title,
    required this.expense,
    required this.income,
    required this.net,
    required this.count,
    required this.activeDays,
    required this.totalDays,
    required this.prevExpense,
    required this.diffRate,
    this.top,
    this.frequent,
    this.biggest,
    this.budget,
    required this.note,
  });

  final String month;
  final String title;
  final int expense;
  final int income;
  final int net;
  final int count;
  final int activeDays;
  final int totalDays;
  final int prevExpense;
  final double? diffRate;
  final RecapCategory? top;
  final RecapCategory? frequent;
  final RecapBiggest? biggest;
  final RecapBudget? budget;
  final String note;
}

MonthlyRecap? buildRecap(AppData data, String month) {
  final txs = txInMonth(data.transactions, month);
  final summary = summarize(txs);
  if (summary.count == 0) return null;

  final expenseTx = txs.where((t) => t.type == TxType.expense).toList();
  final activeDays = {
    for (final t in txs)
      if (isMoneyTx(t)) t.date,
  }.length;
  final items = breakdown(txs, data.categories, MoneyType.expense);
  final top = items.isNotEmpty ? items.first : null;
  BreakdownItem? frequent;
  if (items.isNotEmpty) {
    final sorted = List<BreakdownItem>.from(items)
      ..sort((a, b) {
        if (b.count != a.count) return b.count.compareTo(a.count);
        return b.amount.compareTo(a.amount);
      });
    frequent = sorted.first;
  }

  LedgerTransaction? biggestTx;
  for (final t in expenseTx) {
    if (biggestTx == null || t.amount > biggestTx.amount) biggestTx = t;
  }
  LedgerCategory? biggestCategory;
  if (biggestTx != null) {
    for (final c in data.categories) {
      if (c.id == biggestTx.categoryId) {
        biggestCategory = c;
        break;
      }
    }
  }

  final prev = summarize(txInMonth(data.transactions, addMonths(month, -1)));
  final budget = findBudget(data.budgets, month, 'all');
  final budgetSpent = summary.expense;
  final kept = budget != null && budgetSpent <= budget.amount;

  final title = summary.net > 0 && kept
      ? '稳稳的一个月'
      : summary.net > 0
      ? '有结余的一个月'
      : (budget != null && !kept)
      ? '花得有点猛'
      : '认真生活的一个月';

  final notes = <String>[];
  if (budget != null) {
    notes.add(
      kept
          ? '预算守住了，这种掌控感很值钱。'
          : '预算超了 ${yuan(budgetSpent - budget.amount, decimals: 0)}，别太苛责自己，下个月微调就好。',
    );
  }
  if (summary.net > 0) {
    notes.add('这个月攒下了 ${yuan(summary.net, decimals: 0)}，离想要的生活又近一步。');
  } else if (summary.net < 0) {
    notes.add('这个月花得比收入多一点，慢慢找回来就好。');
  }
  if (summary.count >= 20) {
    notes.add('认真记了 ${summary.count} 笔，生活被你好好对待了。');
  }
  if (notes.isEmpty) {
    notes.add('每个月的记录，都是在为生活留一份底稿。');
  }

  return MonthlyRecap(
    month: month,
    title: title,
    expense: summary.expense,
    income: summary.income,
    net: summary.net,
    count: summary.count,
    activeDays: activeDays,
    totalDays: daysInMonth(month),
    prevExpense: prev.expense,
    diffRate: prev.expense > 0
        ? ((summary.expense - prev.expense) / prev.expense) * 100
        : null,
    top: top != null
        ? RecapCategory(
            name: top.name,
            icon: top.icon,
            color: top.color,
            amount: top.amount,
            count: top.count,
            share: top.share,
          )
        : null,
    frequent: frequent != null
        ? RecapCategory(
            name: frequent.name,
            icon: frequent.icon,
            color: frequent.color,
            amount: frequent.amount,
            count: frequent.count,
            share: frequent.share,
          )
        : null,
    biggest: biggestTx != null
        ? RecapBiggest(
            amount: biggestTx.amount,
            category: biggestCategory,
            note: biggestTx.note,
            date: biggestTx.date,
          )
        : null,
    budget: budget != null
        ? RecapBudget(
            amount: budget.amount,
            spent: budgetSpent,
            ratio: budget.amount > 0 ? budgetSpent / budget.amount : 0.0,
            kept: kept,
          )
        : null,
    note: notes.take(2).join(' '),
  );
}
