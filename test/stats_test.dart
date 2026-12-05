import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/core/models.dart';
import 'package:jizhang_app/core/stats.dart';

LedgerTransaction _tx({
  String id = 't',
  TxType type = TxType.expense,
  int amount = 1000,
  String categoryId = 'c-food',
  String accountId = 'a1',
  String? toAccountId,
  String note = '',
  String date = '2026-03-10',
  int createdAt = 1,
}) {
  return LedgerTransaction(
    id: id,
    type: type,
    amount: amount,
    categoryId: categoryId,
    accountId: accountId,
    toAccountId: toAccountId,
    note: note,
    date: date,
    createdAt: createdAt,
    updatedAt: createdAt,
  );
}

Account _account({
  String id = 'a1',
  String name = '现金',
  AccountKind kind = AccountKind.cash,
  AccountNature nature = AccountNature.asset,
  int initialBalance = 0,
  int? dueDay,
  bool archived = false,
}) {
  return Account(
    id: id,
    name: name,
    kind: kind,
    nature: nature,
    initialBalance: initialBalance,
    dueDay: dueDay,
    archived: archived,
  );
}

AppData _makeData({
  List<LedgerTransaction> transactions = const [],
  List<LedgerCategory> categories = const [],
  List<Account> accounts = const [],
  List<Budget> budgets = const [],
  List<RecurringRule> recurring = const [],
  List<RecurringDue> recurringDues = const [],
  List<QuickTemplate> templates = const [],
  List<DebtPlan> debts = const [],
}) {
  return AppData(
    version: 4,
    transactions: transactions,
    categories: categories,
    accounts: accounts,
    budgets: budgets,
    recurring: recurring,
    recurringDues: recurringDues,
    templates: templates,
    debts: debts,
    settings: const AppSettings(
      theme: ThemeModeSetting.auto,
      budgetReminder: true,
      overspendAlert: true,
      seenBadges: [],
    ),
    updatedAt: 0,
  );
}

void main() {
  group('summarize', () {
    test('只统计收支，忽略转账与余额调整', () {
      final s = summarize([
        _tx(type: TxType.expense, amount: 3000),
        _tx(type: TxType.income, amount: 5000),
        _tx(type: TxType.transfer, amount: 9999),
        _tx(type: TxType.adjust, amount: -9999),
      ]);
      expect(s.expense, 3000);
      expect(s.income, 5000);
      expect(s.net, 2000);
      expect(s.count, 2);
    });

    test('全程整数分累加无浮点误差', () {
      final list = List.generate(100, (i) => _tx(id: 't$i', amount: 10));
      expect(summarize(list).expense, 1000);
    });
  });

  group('breakdown / topWithRest', () {
    const categories = [
      LedgerCategory(
        id: 'c-food',
        name: '餐饮',
        icon: 'food',
        color: '#f00',
        type: MoneyType.expense,
      ),
    ];

    test('按分类聚合并算占比、未知分类回退为未分类', () {
      final items = breakdown(
        [_tx(amount: 3000), _tx(amount: 1000)],
        categories,
        MoneyType.expense,
      );
      expect(items, hasLength(1));
      expect(items[0].amount, 4000);
      expect(items[0].share, closeTo(1.0, 1e-6));

      final unknown = breakdown(
        [_tx(categoryId: 'ghost')],
        categories,
        MoneyType.expense,
      );
      expect(unknown[0].name, '未分类');
      expect(unknown[0].color, '#94a3b8');
    });

    test('尾部小项合并成「其他」且占比之和为 1', () {
      final amounts = List.generate(10, (i) => 1000 - i * 50);
      final total = amounts.fold(0, (s, v) => s + v);
      final items = [
        for (var i = 0; i < amounts.length; i++)
          BreakdownItem(
            id: 'c$i',
            name: '分类$i',
            icon: 'box',
            color: '#000',
            amount: amounts[i],
            count: 1,
            share: amounts[i] / total,
          ),
      ];
      final merged = topWithRest(items, 3);
      expect(merged, hasLength(4));
      expect(merged[3].name, '其他 7 类');
      expect(merged.fold(0.0, (s, i) => s + i.share), closeTo(1.0, 1e-5));
      expect(merged[3].amount, amounts.sublist(3).fold(0, (s, v) => s + v));
    });
  });

  group('账户余额与净资产', () {
    final accounts = [
      _account(id: 'a1', initialBalance: 10000),
      _account(
        id: 'a2',
        name: '信用卡',
        kind: AccountKind.credit,
        nature: AccountNature.liability,
        initialBalance: 0,
      ),
      _account(id: 'a3', name: '银行', kind: AccountKind.bank, initialBalance: 50000),
    ];
    final txs = [
      _tx(type: TxType.expense, amount: 3000, accountId: 'a1'),
      _tx(type: TxType.income, amount: 20000, accountId: 'a3'),
      _tx(
        type: TxType.transfer,
        amount: 5000,
        accountId: 'a3',
        toAccountId: 'a1',
      ),
      _tx(type: TxType.adjust, amount: -1500, accountId: 'a2'),
    ];

    test('balanceMap 与逐账户累加一致，且转账同时改变两端账户', () {
      final map = balanceMap(txs, accounts);
      for (final acc in accounts) {
        expect(map[acc.id], accountBalance(txs, acc));
      }
      expect(map['a3'], 50000 + 20000 - 5000);
      expect(map['a1'], 10000 - 3000 + 5000);
      expect(
        totalBalance(_makeData(transactions: txs, accounts: accounts)),
        accounts.fold(0, (s, a) => s + accountBalance(txs, a)),
      );
    });

    test('cutoff 排除之后账单', () {
      final list = [
        _tx(date: '2026-01-10', amount: 1000),
        _tx(date: '2026-02-10', amount: 5000),
      ];
      final m = balanceMap(
        list,
        [_account(id: 'a1', initialBalance: 0)],
        cutoff: '2026-01-31',
      );
      expect(m['a1'], -1000);
    });

    test('netWorthAt 区分负债欠款与溢缴，且净资产恒等于账户余额之和', () {
      final accs = [
        _account(id: 'a1', initialBalance: 100000),
        _account(
          id: 'a2',
          name: '房贷',
          nature: AccountNature.liability,
          initialBalance: -80000,
        ),
        _account(
          id: 'a3',
          name: '溢缴信用卡',
          kind: AccountKind.credit,
          nature: AccountNature.liability,
          initialBalance: 5000,
        ),
      ];
      final data = _makeData(accounts: accs);
      final nw = netWorthAt(data, '2026-12-31');
      expect(nw.assets, 105000);
      expect(nw.liabilities, 80000);
      expect(nw.net, 25000);
      expect(nw.net, totalBalance(data));
    });
  });

  group('预算与日均额度', () {
    final txs = [
      _tx(
        type: TxType.expense,
        amount: 3000,
        categoryId: 'c-food',
        date: '2026-03-05',
      ),
      _tx(
        type: TxType.expense,
        amount: 2000,
        categoryId: 'c-fun',
        date: '2026-03-06',
      ),
      _tx(
        type: TxType.income,
        amount: 9000,
        categoryId: 'i-salary',
        date: '2026-03-07',
      ),
      _tx(
        type: TxType.expense,
        amount: 7000,
        categoryId: 'c-food',
        date: '2026-04-01',
      ),
    ];

    test('spentByCategory 与 spentFor 等价且 budgetStatus 复用结果一致', () {
      final map = spentByCategory(txs, '2026-03');
      expect(spentFromMap(map, 'all'), 5000);
      expect(spentFromMap(map, 'c-food'), 3000);
      expect(spentFromMap(map, 'c-nothing'), 0);

      const b = Budget(
        id: 'b',
        month: '2026-03',
        categoryId: 'c-food',
        amount: 5000,
      );
      final s1 = budgetStatus(txs, '2026-03', b, spends: map);
      final s2 = budgetStatus(txs, '2026-03', b);
      expect(s1.spent, s2.spent);
      expect(s1.remaining, 2000);
      expect(s1.over, isFalse);

      expect(dailyAllowance([], '2026-03', 0), isNull);
      final allow = dailyAllowance(
        [_tx(amount: 1000, date: '2020-01-05')],
        '2020-01',
        100000,
      );
      expect(allow, isNotNull);
      expect(allow!.remaining / allow.daysLeft, closeTo(allow.todayAllow, 1e-6));
    });
  });

  group('周期账单：锚定日回归测试', () {
    test('每月 31 号经过 2 月/小月后恢复 31 号，含闰年与跨年', () {
      var cursor = '2026-01-31';
      final chain = <String>[];
      for (var i = 0; i < 4; i++) {
        cursor = nextRecurringDate(
          cursor,
          RecurrenceRule.monthly,
          1,
          anchorDay: 31,
        );
        chain.add(cursor);
      }
      expect(chain, ['2026-02-28', '2026-03-31', '2026-04-30', '2026-05-31']);
      expect(
        nextRecurringDate('2024-01-31', RecurrenceRule.monthly, 1, anchorDay: 31),
        '2024-02-29',
      );
      expect(
        nextRecurringDate('2026-11-30', RecurrenceRule.monthly, 2, anchorDay: 30),
        '2027-01-30',
      );
      expect(
        nextRecurringDate('2024-02-29', RecurrenceRule.yearly, 1),
        '2025-02-28',
      );
      expect(
        nextRecurringDate('2026-03-01', RecurrenceRule.weekly, 1),
        '2026-03-08',
      );
      expect(
        nextRecurringDate('2026-03-01', RecurrenceRule.daily, 5),
        '2026-03-06',
      );
    });

    test('dueInstances 锚定日、endDate 截断与 500 次上限', () {
      const rule = RecurringRule(
        id: 'r1',
        name: '房租',
        type: MoneyType.expense,
        amount: 300000,
        categoryId: 'c-home',
        accountId: 'a-bank',
        note: '',
        rule: RecurrenceRule.monthly,
        interval: 1,
        nextDate: '2026-01-31',
        anchorDay: 31,
        auto: true,
        enabled: true,
        createdAt: 0,
      );
      final res = dueInstances(rule, today: '2026-04-15');
      expect(res.dates, ['2026-01-31', '2026-02-28', '2026-03-31']);
      expect(res.nextDate, '2026-04-30');

      final capped = dueInstances(
        rule.copyWith(rule: RecurrenceRule.daily, nextDate: '2020-01-01'),
        today: '2026-04-15',
      );
      expect(capped.dates.length, lessThanOrEqualTo(500));
    });
  });

  group('负债预测与还款日历', () {
    test('0% 利率不产生利息，月供不足覆盖利息时不可行', () {
      final zero = forecastPayoff(
        100000,
        30000,
        aprPercent: 0,
        fromMonth: '2026-01',
      );
      expect(zero.months, 4);
      expect(zero.totalInterest, 0);
      expect(zero.monthlyInterest, 0);

      final interest = forecastPayoff(
        1000000,
        100000,
        aprPercent: 12,
        fromMonth: '2026-01',
      );
      expect(interest.totalInterest, greaterThan(0));
      expect(interest.totalInterest, lessThan(1000000));

      expect(forecastPayoff(120000, 1200, aprPercent: 12).feasible, isFalse);
      expect(forecastPayoff(100000, 0).feasible, isFalse);
      expect(forecastPayoff(0, 10000, aprPercent: 5).months, 0);
    });

    test('debtProjection 逐月归零', () {
      final data = _makeData(
        accounts: [
          _account(
            id: 'a-card',
            kind: AccountKind.credit,
            nature: AccountNature.liability,
            initialBalance: -30000,
          ),
        ],
        debts: const [
          DebtPlan(
            id: 'd1',
            accountId: 'a-card',
            principal: 30000,
            monthlyPayment: 10000,
            apr: 0,
            createdAt: 0,
          ),
        ],
      );
      final items = debtSummary(data, today: '2026-03-15').items;
      final points = debtProjection(items, startMonth: '2026-03');
      expect(points.first.balance, 30000);
      expect(points.last.balance, 0);
    });

    test('dueDateInMonth 小月与闰年/平年 2 月截断', () {
      expect(dueDateInMonth('2026-02', 31), '2026-02-28');
      expect(dueDateInMonth('2024-02', 31), '2024-02-29');
      expect(dueDateInMonth('2026-04', 31), '2026-04-30');
      expect(dueDateInMonth('2026-03', 15), '2026-03-15');
    });

    test('repaymentCalendar 区分五种状态且忽略调整流水', () {
      final data = _makeData(
        accounts: [
          _account(
            id: 'bank',
            name: '银行卡',
            kind: AccountKind.bank,
            initialBalance: 2000000,
          ),
          _account(
            id: 'overdue',
            name: '花呗',
            kind: AccountKind.credit,
            nature: AccountNature.liability,
            initialBalance: -100000,
            dueDay: 5,
          ),
          _account(
            id: 'today',
            name: '招行',
            kind: AccountKind.credit,
            nature: AccountNature.liability,
            initialBalance: -150000,
            dueDay: 10,
          ),
          _account(
            id: 'partial',
            name: '房贷',
            kind: AccountKind.other,
            nature: AccountNature.liability,
            initialBalance: -1000000,
            dueDay: 20,
          ),
          _account(
            id: 'paid',
            name: '白条',
            kind: AccountKind.credit,
            nature: AccountNature.liability,
            initialBalance: -80000,
            dueDay: 12,
          ),
          _account(
            id: 'settled',
            name: '空卡',
            kind: AccountKind.credit,
            nature: AccountNature.liability,
            initialBalance: 0,
            dueDay: 25,
          ),
        ],
        debts: const [
          DebtPlan(
            id: 'dp1',
            accountId: 'partial',
            principal: 1000000,
            monthlyPayment: 400000,
            apr: 0,
            createdAt: 1,
          ),
        ],
        transactions: [
          _tx(
            type: TxType.transfer,
            accountId: 'bank',
            toAccountId: 'partial',
            amount: 200000,
            date: '2026-03-08',
          ),
          _tx(
            type: TxType.transfer,
            accountId: 'bank',
            toAccountId: 'paid',
            amount: 80000,
            date: '2026-03-09',
          ),
          _tx(
            type: TxType.expense,
            accountId: 'paid',
            amount: 30000,
            date: '2026-03-10',
          ),
          _tx(
            type: TxType.adjust,
            accountId: 'overdue',
            amount: 10000,
            date: '2026-03-02',
          ),
        ],
      );

      final cal = repaymentCalendar(data, '2026-03', today: '2026-03-10');
      final byId = {for (final i in cal.items) i.account.id: i};
      expect(byId['overdue']?.status, RepaymentStatus.overdue);
      expect(byId['overdue']?.remainingAmount, 90000);
      expect(byId['today']?.status, RepaymentStatus.today);
      expect(byId['partial']?.status, RepaymentStatus.partial);
      expect(byId['partial']?.remainingAmount, 200000);
      expect(byId['paid']?.status, RepaymentStatus.paid);
      expect(byId['settled']?.status, RepaymentStatus.settled);
      expect(cal.overdueCount, 1);
      expect(cal.todayCount, 1);
      expect(cal.pendingCount, 3);
      expect(cal.nextDue?.account.id, 'overdue');
    });

    test('upcomingRepayments 跨月跨年捕获未来 7 天且同账户不重复', () {
      final data = _makeData(
        accounts: [
          _account(
            id: 'bank',
            kind: AccountKind.bank,
            initialBalance: 500000,
          ),
          _account(
            id: 'c-jan',
            name: '招行',
            kind: AccountKind.credit,
            nature: AccountNature.liability,
            initialBalance: -100000,
            dueDay: 2,
          ),
          _account(
            id: 'c-over',
            name: '花呗',
            kind: AccountKind.credit,
            nature: AccountNature.liability,
            initialBalance: -50000,
            dueDay: 5,
          ),
          _account(
            id: 'c-dec',
            name: '车贷',
            kind: AccountKind.other,
            nature: AccountNature.liability,
            initialBalance: -300000,
            dueDay: 30,
          ),
        ],
        transactions: [
          _tx(
            type: TxType.transfer,
            accountId: 'bank',
            toAccountId: 'c-jan',
            amount: 20000,
            date: '2026-12-01',
          ),
        ],
      );
      final list = upcomingRepayments(data, withinDays: 7, today: '2026-12-28');
      expect(list.map((i) => '${i.account.id}:${i.date}').toList(), [
        'c-over:2026-12-05',
        'c-dec:2026-12-30',
        'c-jan:2027-01-02',
      ]);
    });
  });

  group('热力图 / 趋势 / 快捷解析 / 固定支出', () {
    test('expenseHeatmap 闰年天数与最忙一天', () {
      final h = expenseHeatmap([
        _tx(amount: 100, date: '2026-03-01'),
        _tx(amount: 1000, date: '2026-03-02'),
      ], '2026-03');
      expect(h.days, hasLength(31));
      expect(h.worst?.date, '2026-03-02');
      expect(h.activeDays, 2);
      expect(expenseHeatmap([], '2026-02').days, hasLength(28));
      expect(expenseHeatmap([], '2024-02').days, hasLength(29));
    });

    test('categoryTrend 支持收入趋势回归测试', () {
      final txs = [
        _tx(
          type: TxType.income,
          amount: 50000,
          categoryId: 'i-salary',
          date: '2026-03-10',
        ),
      ];
      final t = categoryTrend(
        txs,
        'i-salary',
        '2026-03',
        6,
        type: MoneyType.income,
      );
      expect(t[5].amount, 50000);
    });

    test('parseQuickAdd 精准解析金额与分类', () {
      const categories = [
        LedgerCategory(
          id: 'c-food',
          name: '餐饮',
          icon: 'food',
          color: '#f00',
          type: MoneyType.expense,
        ),
      ];
      final r1 = parseQuickAdd('早餐 12', categories);
      expect(r1?.amount, 1200);
      expect(r1?.categoryId, 'c-food');
      expect(r1?.note, '早餐');
      expect(parseQuickAdd('打车 25.5元', categories)?.amount, 2550);
      expect(parseQuickAdd('没有金额', categories), isNull);
      expect(parseQuickAdd('早餐 0', categories), isNull);
      final r2 = parseQuickAdd('餐饮 12', categories);
      expect(r2?.categoryId, 'c-food');
      expect(r2?.note, '');
    });

    test('fixedExpenses 与 periodComparison 与 overspendStreak', () {
      final txs = ['2026-01', '2026-02', '2026-03']
          .map((m) => _tx(note: '房租', amount: 300000, date: '$m-05'))
          .toList();
      final r = fixedExpenses(txs, const [], '2026-03', months: 6);
      expect(r.items, hasLength(1));
      expect(r.items[0].monthlyAvg, 300000);

      final cmp = periodComparison(
        [_tx(amount: 500, date: '2026-03-10')],
        today: '2026-03-10',
      );
      expect(cmp[0].rate, isNull);

      final os = overspendStreak([
        _tx(amount: 5000, date: '2026-03-09'),
        _tx(amount: 5000, date: '2026-03-08'),
        _tx(amount: 5000, date: '2026-03-07'),
      ], 1000, today: '2026-03-09');
      expect(os.streak, 3);
    });

    test('forecastPayoff 复利循环与 parseQuickAdd 备注保留元字验证', () {
      // 本金 1000 元，月供 600 元，年利率 12%（月利率 1%）
      // 第 1 月：100000 + 1000(利息) - 60000 = 41000
      // 第 2 月：41000 + 410(利息) - 41410 = 0；总利息 = 1000 + 410 = 1410
      final f = forecastPayoff(100000, 60000, aprPercent: 12);
      expect(f.months, 2);
      expect(f.totalInterest, 1410);

      const cats = [
        LedgerCategory(
          id: 'c-food',
          name: '餐饮',
          icon: 'food',
          color: '#f00',
          type: MoneyType.expense,
        ),
      ];
      final q1 = parseQuickAdd('地铁 10元 买元气森林', cats);
      expect(q1?.amount, 1000);
      expect(q1?.note, '地铁 买元气森林');
      expect(parseQuickAdd('午饭 ¥32.5', cats)?.amount, 3250);
    });
  });
}
