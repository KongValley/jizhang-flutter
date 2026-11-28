// 统计页（收支 / 资产负债 / 还款）与月度小结弹层组件测试。
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/core/models.dart';
import 'package:jizhang_app/core/storage.dart';
import 'package:jizhang_app/core/store.dart';
import 'package:jizhang_app/core/utils.dart';
import 'package:jizhang_app/pages/recap_sheet.dart';
import 'package:jizhang_app/pages/stats_page.dart';
import 'package:jizhang_app/theme/app_theme.dart';
import 'package:jizhang_app/widgets/common_ui.dart';

AppData _richData() {
  final now = DateTime.now().millisecondsSinceEpoch;
  final thisMonth = currentMonth();
  final txs = <LedgerTransaction>[];
  var seq = 0;
  LedgerTransaction tx(
    TxType type,
    int amount,
    String cat,
    String acc,
    String date, {
    String? to,
    String note = '',
  }) {
    seq++;
    return LedgerTransaction(
      id: 't-$seq',
      type: type,
      amount: amount,
      categoryId: cat,
      accountId: acc,
      toAccountId: to,
      note: note,
      date: date,
      createdAt: now - seq,
      updatedAt: now - seq,
    );
  }

  for (var m = -7; m <= 0; m++) {
    final month = addMonths(thisMonth, m);
    final dim = daysInMonth(month);
    txs.add(tx(TxType.expense, 350000, 'c-home', 'a-bank', '$month-01', note: '房租'));
    txs.add(tx(TxType.expense, 2500, 'c-home', 'a-bank', '$month-03', note: 'Netflix 订阅'));
    for (var d = 1; d <= dim; d += 3) {
      txs.add(tx(TxType.expense, 1500 + d * 97, 'c-food', 'a-wechat', '$month-${pad2(d)}', note: '午餐'));
      txs.add(tx(TxType.expense, 3000 + d * 13, 'c-transport', 'a-alipay', '$month-${pad2(d)}'));
      txs.add(tx(TxType.expense, 900 + d * 7, 'c-shopping', 'c-unknown-cat', '$month-${pad2(d)}'));
    }
    txs.add(tx(TxType.expense, 12345678, 'c-shopping', 'a-bank', '$month-28', note: '大额购物一件很长的备注用来测试省略号是否生效而不是溢出'));
    txs.add(tx(TxType.income, 2000000, 'c-salary-unknown', 'a-bank', '$month-10', note: '工资'));
    if (m < 0) {
      txs.add(tx(TxType.transfer, 100000, '', 'a-bank', '$month-${pad2((5 + (-m) % 20).clamp(1, 28))}', to: 'a-credit', note: '还款'));
    }
  }
  final today = todayKey();
  txs.add(tx(TxType.transfer, 30000, '', 'a-bank', today, to: 'a-credit', note: '部分还款'));
  txs.add(tx(TxType.expense, 8800, 'c-food', 'a-cash', today, note: '今天午饭'));
  txs.add(tx(TxType.expense, 1200000, 'c-travel-unknown', 'a-bank', dayOffset(today, -1), note: '昨天机票'));

  final accounts = <Account>[
    ...seedData().accounts,
    const Account(id: 'a-credit', name: '招商银行信用卡', kind: AccountKind.credit, nature: AccountNature.liability, initialBalance: -800000, dueDay: 5),
    const Account(id: 'a-loan', name: '房贷（三十年期等额本息商业贷款）', kind: AccountKind.bank, nature: AccountNature.liability, initialBalance: -123456789, dueDay: 31),
    const Account(id: 'a-jd', name: '京东白条', kind: AccountKind.credit, nature: AccountNature.liability, initialBalance: -150000),
    const Account(id: 'a-old-cc', name: '已归档信用卡', kind: AccountKind.credit, nature: AccountNature.liability, initialBalance: -20000, dueDay: 20, archived: true),
  ];
  final debts = <DebtPlan>[
    DebtPlan(id: 'dp-1', accountId: 'a-credit', principal: 900000, monthlyPayment: 100000, apr: 18.5, createdAt: now),
    DebtPlan(id: 'dp-2', accountId: 'a-loan', principal: 150000000, monthlyPayment: 600000, apr: 4.2, targetDate: addMonths(thisMonth, 24), createdAt: now),
  ];
  final budgets = <Budget>[Budget(id: 'b-all', month: thisMonth, categoryId: 'all', amount: 1500000)];
  return seedData().copyWith(transactions: txs, accounts: accounts, debts: debts, budgets: budgets);
}

Future<AppStore> _pump(
  WidgetTester tester,
  AppData data, {
  Size size = const Size(360, 640),
  StatsView? view,
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final adapter = InMemoryStorageAdapter();
  saveData(adapter, data);
  final store = AppStore(adapter: adapter, debounceDuration: const Duration(milliseconds: 10));
  addTearDown(store.dispose);
  await tester.pumpWidget(
    StoreScope(
      store: store,
      child: MaterialApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: StatsPage(month: currentMonth(), onMonthChange: (_) {}, view: view),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

Future<void> _scrollToBottom(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 30; i++) {
    if (finder.evaluate().isNotEmpty && tester.getSize(finder).height > 0) {
      final pos = tester.getRect(finder);
      final view = Offset.zero & tester.view.physicalSize;
      if (pos.bottom <= view.bottom + 1 && pos.top >= view.top - 1) return;
    }
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
  }
}

Future<void> _settleToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('flow view: 360px 宽不溢出，所有分区渲染，趋势/小结可交互', (tester) async {
    final data = _richData();
    await _pump(tester, data, view: StatsView.flow);

    expect(find.text('分类占比'), findsOneWidget);
    expect(find.text('时段对比'), findsOneWidget);
    expect(find.textContaining('还没有支出记录'), findsNothing);

    // 展开一个分类的行内趋势 + 下方趋势卡
    final trendBtns = find.byTooltip('查看趋势');
    expect(trendBtns, findsWidgets);
    await tester.tap(trendBtns.first);
    await tester.pumpAndSettle();
    expect(find.textContaining('近 6 个月月均'), findsOneWidget);
    expect(find.byTooltip('收起趋势'), findsOneWidget);

    await _scrollToBottom(tester, find.textContaining('年度总结'));
    expect(find.text('最常见分类'), findsOneWidget);
    expect(find.text('固定支出'), findsOneWidget);
    expect(find.text('每日支出热力'), findsOneWidget);

    // 收起趋势
    await tester.ensureVisible(find.byTooltip('收起趋势'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('收起趋势'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('收起趋势'), findsNothing);

    // 切到收入（分段控件在页顶，先滚回去）
    final segments = find.byType(SegmentedControl<MoneyType>);
    await tester.ensureVisible(
      find.descendant(of: segments, matching: find.text('收入')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: segments, matching: find.text('收入')));
    await tester.pumpAndSettle();
    expect(find.text('总收入'), findsOneWidget);
    await tester.tap(find.descendant(of: segments, matching: find.text('支出')));
    await tester.pumpAndSettle();

    // 月度小结
    await tester.ensureVisible(find.text('查看'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();
    expect(find.text('收下这份小结'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('月度小结')), findsWidgets);
    expect(find.text('钱花在哪'), findsOneWidget);
    expect(find.text('最大的一笔'), findsOneWidget);
    expect(find.text('预算'), findsOneWidget);
    await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -2000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('收下这份小结'));
    await tester.pumpAndSettle();
    expect(find.text('收下这份小结'), findsNothing);
  });

  testWidgets('flow view: 320px 宽 + 深色主题不溢出', (tester) async {
    await _pump(tester, _richData(), size: const Size(320, 568), view: StatsView.flow, dark: true);
    await _scrollToBottom(tester, find.text('最常见分类'));
    expect(find.text('最常见分类'), findsOneWidget);
  });

  testWidgets('balance view: 320/360 宽不溢出，可跳到还款视图', (tester) async {
    // 不受控视图：通过点分段控件切换
    await _pump(tester, _richData(), size: const Size(320, 568));
    await tester.tap(find.text('资产负债'));
    await tester.pumpAndSettle();
    expect(find.text('净资产'), findsOneWidget);
    expect(find.textContaining('资产负债率'), findsOneWidget);
    await _scrollToBottom(tester, find.textContaining('按账户流水计算'));
    expect(find.text('近 6 个月资产负债'), findsOneWidget);
    expect(find.text('查看还款进度与预测'), findsOneWidget);

    // 切换视图后页面更新（分段控件在页顶，先滚回顶部）
    await tester.drag(find.byType(ListView).first, const Offset(0, 6000));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('还款'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('还款'));
    await tester.pumpAndSettle();
    expect(find.text('总欠款'), findsOneWidget);
  });

  testWidgets('debt view: 日历、进度、预测与两个弹层在 360 宽下可用', (tester) async {
    final data = _richData();
    final store = await _pump(tester, data, view: StatsView.debt);
    expect(find.text('截至今天'), findsNWidgets(2));
    expect(find.text('还款日历'), findsOneWidget);
    expect(find.text('还款进度'), findsOneWidget);
    expect(find.text('未设还款日：'), findsOneWidget);
    await _scrollToBottom(tester, find.text('还款预测'));
    expect(find.text('还款预测'), findsOneWidget);

    // 点日历上的某一天筛选，再查看全月
    await tester.drag(find.byType(ListView).first, const Offset(0, 6000));
    await tester.pumpAndSettle();
    final int mm = int.parse(currentMonth().substring(5, 7));
    await tester.tap(find.bySemanticsLabel(RegExp('$mm月5日')));
    await tester.pumpAndSettle();
    expect(find.text('查看全月'), findsOneWidget);
    await tester.ensureVisible(find.text('查看全月'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看全月'));
    await tester.pumpAndSettle();
    expect(find.text('查看全月'), findsNothing);

    // 从「未设还款日」入口打开还款计划
    await tester.ensureVisible(find.text('京东白条').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('京东白条').first);
    await tester.pumpAndSettle();
    expect(find.text('保存计划'), findsOneWidget);
    expect(find.textContaining('填入每月还款额后'), findsOneWidget);

    // 填月供、本金、年利率，选目标月份
    await tester.enterText(find.byType(TextField).at(1), '1500');
    await tester.pumpAndSettle();
    await tester.tap(find.text('¥2000').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(3), '12.5');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('不设').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('不设').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('10月').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('目标还清月份'), findsOneWidget);

    await tester.ensureVisible(find.text('月末'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('月末'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('清除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('15日'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15日'));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -2000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存计划'));
    await tester.pumpAndSettle();
    await _settleToasts(tester);
    expect(find.text('保存计划'), findsNothing);
    final jd = store.data.accounts.firstWhere((a) => a.id == 'a-jd');
    expect(jd.dueDay, 15);
    expect(store.data.debts.any((d) => d.accountId == 'a-jd'), isTrue);

    // 记还款
    await tester.ensureVisible(find.widgetWithText(AppButton, '记还款').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppButton, '记还款').first);
    await tester.pumpAndSettle();
    expect(find.text('确认还款'), findsOneWidget);
    expect(find.text('付款账户'), findsOneWidget);
    await tester.ensureVisible(find.text('确认还款'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认还款'));
    await tester.pumpAndSettle();
    await _settleToasts(tester);
    expect(find.text('确认还款'), findsNothing);
    final repayTx = store.data.transactions.firstWhere((t) => t.type == TxType.transfer && t.toAccountId != null);
    expect(repayTx.note, '还款');

    // 删除计划（确认框取消）
    await tester.ensureVisible(find.text('招商银行信用卡').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('招商银行信用卡').first);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除计划'));
    await tester.pumpAndSettle();
    expect(find.textContaining('的还款计划？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(store.data.debts.any((d) => d.accountId == 'a-credit'), isTrue);
    await tester.tap(find.text('删除计划'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await _settleToasts(tester);
    expect(store.data.debts.any((d) => d.accountId == 'a-credit'), isFalse);
  });

  testWidgets('debt view: 320 宽不溢出，还款日期可选择', (tester) async {
    await _pump(tester, _richData(), size: const Size(320, 568), view: StatsView.debt);
    await tester.ensureVisible(find.widgetWithText(AppButton, '记还款').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppButton, '记还款').first);
    await tester.pumpAndSettle();
    // 点日期字段打开系统日期选择器
    await tester.tap(find.text(todayKey()).last);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('确认还款'), findsNothing);
  });

  testWidgets('空数据：三个视图与小结弹层的空状态不溢出', (tester) async {
    final store = await _pump(tester, seedData());
    expect(find.text('${monthLabel(currentMonth())}还没有支出记录'), findsOneWidget);
    expect(find.text('查看'), findsNothing);

    // 没有记录时不应打开小结
    await showRecapSheet(
      tester.element(find.byType(StatsPage)),
      month: currentMonth(),
    );
    await tester.pumpAndSettle();
    expect(find.text('收下这份小结'), findsNothing);

    await tester.tap(find.text('资产负债'));
    await tester.pumpAndSettle();
    expect(find.textContaining('还没有负债账户'), findsOneWidget);
    expect(find.text('查看还款进度与预测'), findsNothing);

    await tester.tap(find.text('还款'));
    await tester.pumpAndSettle();
    expect(find.text('还没有负债账户'), findsOneWidget);
    expect(find.text('去添加账户'), findsNothing);
    expect(store.data.accounts.length, 4);
  });

  testWidgets('只有未设还款日的负债：日历空态 + 快捷设置入口', (tester) async {
    final data = seedData().copyWith(
      accounts: [
        ...seedData().accounts,
        const Account(id: 'a-x', name: '花呗', kind: AccountKind.credit, nature: AccountNature.liability, initialBalance: -120000),
      ],
    );
    await _pump(tester, data, view: StatsView.debt);
    expect(find.text('还没有设置还款日'), findsOneWidget);
    // 有欠款所以总览主卡在，但没有还款日所以日历是空态
    expect(find.text('总欠款'), findsOneWidget);
    expect(find.text('还款进度'), findsOneWidget);
    await tester.tap(find.text('花呗').first);
    await tester.pumpAndSettle();
    expect(find.text('保存计划'), findsOneWidget);
    expect(find.textContaining('填入每月还款额后'), findsOneWidget);
    expect(find.text('删除计划'), findsNothing);
  });
}
