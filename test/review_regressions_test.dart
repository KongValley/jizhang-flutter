// 针对 4 路 Code Review 发现的全部 Critical / High 及关键 Medium / Low 缺陷的回归测试。
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/app.dart';
import 'package:jizhang_app/core/file_io.dart';
import 'package:jizhang_app/core/file_storage.dart';
import 'package:jizhang_app/core/insights.dart';
import 'package:jizhang_app/core/models.dart';
import 'package:jizhang_app/core/stats.dart';
import 'package:jizhang_app/core/storage.dart';
import 'package:jizhang_app/core/store.dart';
import 'package:jizhang_app/core/utils.dart';
import 'package:jizhang_app/pages/balance_view.dart';
import 'package:jizhang_app/pages/budget_page.dart';
import 'package:jizhang_app/pages/debt_page.dart';
import 'package:jizhang_app/pages/flow_view.dart';
import 'package:jizhang_app/pages/home_page.dart';
import 'package:jizhang_app/pages/quick_add_sheet.dart';
import 'package:jizhang_app/pages/settings_page.dart';
import 'package:jizhang_app/pages/stats_page.dart';
import 'package:jizhang_app/pages/templates_sheets.dart';
import 'package:jizhang_app/theme/app_theme.dart';
import 'package:jizhang_app/widgets/charts.dart';
import 'package:jizhang_app/widgets/common_ui.dart';
import 'package:jizhang_app/widgets/tab_bar.dart';

class _NoopFileIo implements FileIo {
  @override
  Future<bool> saveTextFile({
    required String fileName,
    required String content,
    required String mimeType,
    String? dialogTitle,
  }) async => true;

  @override
  Future<String?> pickJsonText({String? dialogTitle}) async => null;
}

Widget _wrapWithStore(
  AppStore store,
  Widget child, {
  double textScale = 1.0,
}) {
  return StoreScope(
    store: store,
    child: MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const <Locale>[Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (BuildContext context, Widget? home) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: home!,
        );
      },
      home: Scaffold(body: child),
    ),
  );
}

Future<void> _settleToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  /* ================================================================== */
  /* 1. 核心金额解析 / 文件存储 / Store 数据保护                          */
  /* ================================================================== */

  group('核心金额解析与整数格式化回归', () {
    test('parseAmountText 纯整数解析无浮点漂移且对超大/科学计数法输入安全', () {
      expect(parseAmountText('1.005'), 101);
      expect(parseAmountText('19.99'), 1999);
      expect(parseAmountText('-12.345'), -1235);
      expect(parseAmountText('0.004'), 0);
      expect(parseAmountText('1e307'), 0);
      expect(parseAmountText('NaN'), 0);
      expect(parseAmountText('Infinity'), 0);
      expect(parseAmountText('99999999999999.99'), maxSafeCents);
      expect(parseAmountText('9999999999999999999999999'), maxSafeCents);
      expect(parseAmountText('-9999999999999999999999999'), -maxSafeCents);
      expect(centsToFixed2(1999), '19.99');
      expect(centsToFixed2(-5), '-0.05');
      expect(centsToFixed2(0), '0.00');
      expect(centsToInput(1000), '10');
      expect(centsToInput(1050), '10.5');
      expect(centsToInput(1005), '10.05');
      expect(centsToInput(-5), '-0.05');
    });

    test('FileStorageAdapter 遇到非法 UTF-8 字节进入只读保护并原样备份字节', () async {
      final dir = await Directory.systemTemp.createTemp('jizhang_utf8_test_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      final badBytes = Uint8List.fromList(<int>[0xFF, 0xFE, 0x00, 0x80, 0xC3]);
      final mainFile = File('${dir.path}${Platform.pathSeparator}$storageKey');
      await mainFile.writeAsBytes(badBytes, flush: true);

      final adapter = FileStorageAdapter(dir);
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      expect(store.corrupted, isTrue);
      // 原文件与 .corrupt 备份均保留原始字节
      expect(await mainFile.readAsBytes(), badBytes);
      final corruptFile = File(
        '${dir.path}${Platform.pathSeparator}$storageKey.corrupt',
      );
      expect(await corruptFile.exists(), isTrue);
      expect(await corruptFile.readAsBytes(), badBytes);

      // 只读保护下一切写入均被拦截，不会覆盖磁盘上的原文件
      store.addTransaction(
        type: TxType.expense,
        amount: 500,
        categoryId: 'c-food',
        accountId: 'a-cash',
        note: '不应写入',
        date: todayKey(),
      );
      store.reconcileAccount('a-cash', 99999);
      store.flushSave();
      expect(store.data.transactions, isEmpty);
      expect(await mainFile.readAsBytes(), badBytes);
    });

    test('loadData 自动剥离 UTF-8 BOM', () {
      final adapter = InMemoryStorageAdapter();
      final raw = toBackup(seedData());
      adapter.store[storageKey] = '\uFEFF$raw';
      final loaded = loadData(adapter);
      expect(loaded.accounts, isNotEmpty);
    });

    test('normalizeData 在空账户回退后仍过滤指向不存在账户的孤立 debts', () {
      final normalized = normalizeData(<String, Object?>{
        'version': 4,
        'accounts': <Object?>[],
        'debts': <Object?>[
          <String, Object?>{
            'id': 'd-orphan',
            'accountId': 'a-nonexistent',
            'principal': 10000,
            'monthlyPayment': 1000,
            'apr': 0,
            'createdAt': 1,
          },
          <String, Object?>{
            'id': 'd-valid',
            'accountId': 'a-cash',
            'principal': 10000,
            'monthlyPayment': 1000,
            'apr': 0,
            'createdAt': 1,
          },
        ],
      });
      expect(normalized.debts.map((d) => d.id), <String>['d-valid']);
    });

    test('Store: 转账改为支出清空 toAccountId；删账户清理孤立 dues；删分类清理关联项；空 endDate 规范化', () {
      final adapter = InMemoryStorageAdapter();
      final base = seedData();
      saveData(adapter, base);
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      // 转账改为支出时应清除 toAccountId
      store.addTransaction(
        type: TxType.transfer,
        amount: 2000,
        categoryId: '',
        accountId: 'a-cash',
        toAccountId: 'a-bank',
        note: '转存',
        date: '2026-04-01',
      );
      final txId = store.data.transactions.first.id;
      store.updateTransaction(
        txId,
        type: TxType.expense,
        categoryId: 'c-food',
      );
      final after = store.data.transactions.firstWhere((t) => t.id == txId);
      expect(after.type, TxType.expense);
      expect(after.toAccountId, isNull);

      // 空字符串 endDate 规范化为 null，重新启动时仍会触发到期待办
      store.addAccount(
        name: '临时卡',
        kind: AccountKind.bank,
        nature: AccountNature.asset,
        initialBalance: 0,
      );
      final accId = store.data.accounts.last.id;
      store.addCategory(
        name: '临时分类',
        icon: 'tag',
        color: '#22c55e',
        type: MoneyType.expense,
      );
      final catId = store.data.categories.last.id;
      store.addRecurring(
        name: '会员',
        type: MoneyType.expense,
        amount: 1500,
        categoryId: catId,
        accountId: accId,
        note: '',
        rule: RecurrenceRule.monthly,
        interval: 1,
        nextDate: dayOffset(todayKey(), -1),
        endDate: '',
        auto: false,
      );
      final rule1 = store.data.recurring.last;
      expect(rule1.endDate, isNull);
      store.flushSave();

      // 重新挂载 AppStore 触发启动期 _processDueRecurring
      final reloaded = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(reloaded.dispose);
      expect(reloaded.data.recurringDues.any((d) => d.ruleId == rule1.id), isTrue);

      // 删账户同时清理关联 recurring 与 recurringDues
      reloaded.deleteAccount(accId);
      expect(reloaded.data.recurring.any((r) => r.id == rule1.id), isFalse);
      expect(reloaded.data.recurringDues.any((d) => d.ruleId == rule1.id), isFalse);

      // 删分类同时清理关联 budgets / templates / recurring / dues
      reloaded.setBudget('2026-04', catId, 10000);
      reloaded.addTemplate(
        label: '临时模板',
        type: MoneyType.expense,
        amount: 1000,
        categoryId: catId,
        accountId: 'a-cash',
        note: '',
      );
      reloaded.addRecurring(
        name: '待清规则',
        type: MoneyType.expense,
        amount: 1000,
        categoryId: catId,
        accountId: 'a-cash',
        note: '',
        rule: RecurrenceRule.monthly,
        interval: 1,
        nextDate: dayOffset(todayKey(), -1),
        auto: false,
      );
      final rule2Id = reloaded.data.recurring.last.id;
      reloaded.flushSave();

      final reloaded2 = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(reloaded2.dispose);
      expect(reloaded2.data.recurringDues.any((d) => d.ruleId == rule2Id), isTrue);

      reloaded2.deleteCategory(catId);
      expect(reloaded2.data.budgets.any((b) => b.categoryId == catId), isFalse);
      expect(reloaded2.data.templates.any((t) => t.categoryId == catId), isFalse);
      expect(reloaded2.data.recurring.any((r) => r.id == rule2Id), isFalse);
      expect(reloaded2.data.recurringDues.any((d) => d.ruleId == rule2Id), isFalse);
    });
  });

  /* ================================================================== */
  /* 2. 核心统计计算与洞察回归                                            */
  /* ================================================================== */

  group('核心统计与洞察计算回归', () {
    test('自转账与孤立账户余额在 totalBalance / balanceMap / balanceAt 保持一致', () {
      final base = seedData();
      final data = base.copyWith(
        transactions: const <LedgerTransaction>[
          LedgerTransaction(
            id: 't-self',
            type: TxType.transfer,
            amount: 50000,
            categoryId: '',
            accountId: 'a-cash',
            toAccountId: 'a-cash',
            note: '自转',
            date: '2026-04-01',
            createdAt: 1,
            updatedAt: 1,
          ),
          LedgerTransaction(
            id: 't-orphan',
            type: TxType.expense,
            amount: 88800,
            categoryId: 'c-food',
            accountId: 'a-deleted',
            note: '孤立账户',
            date: '2026-04-01',
            createdAt: 2,
            updatedAt: 2,
          ),
        ],
      );
      final map = balanceMap(data.transactions, data.accounts);
      expect(map['a-cash'], 0);
      expect(accountBalance(data.transactions, data.accounts.first), 0);
      expect(totalBalance(data), 0);
      expect(netWorthAt(data, '2026-04-30').net, 0);
    });

    test('dailyAllowance 仅传 today（不传 nowDate）时按 today 算剩余天数', () {
      final allowance = dailyAllowance(
        const <LedgerTransaction>[],
        '2026-04',
        300000,
        today: '2026-04-10',
      );
      expect(allowance, isNotNull);
      expect(allowance!.daysLeft, 21); // 4 月共 30 天：10..30 共 21 天
      expect(allowance.todayAllow, closeTo(300000 / 21, 0.01));
    });

    test('forecastPayoff 与 suggestPayment 在小额有息/极端 APR/零欠款下不崩溃且精准', () {
      // 小额有息负债：欠 1 元、年利率 5%、月供 1 元 -> 首月含 0.4167 分利息，需 2 个月
      final small = forecastPayoff(100, 100, aprPercent: 5);
      expect(small.feasible, isTrue);
      expect(small.months, 2);

      // 精确浮点利息（41.67 分）小于月供（42 分），即使四舍五入后等于 42 也应判定可还清
      final borderline = forecastPayoff(10000, 42, aprPercent: 5);
      expect(borderline.feasible, isTrue);
      expect(borderline.months, isNotNull);

      // 极端非有限 APR 不抛异常
      final inf = forecastPayoff(10000, 1000, aprPercent: double.infinity);
      expect(inf.feasible, isFalse);

      // 已还清负债优先返回 months = 0
      final paid = forecastPayoff(0, 0, aprPercent: double.nan);
      expect(paid.feasible, isTrue);
      expect(paid.months, 0);

      // 极小正 APR（1e-14）不发生 0/0 NaN
      final suggested = suggestPayment(
        120000,
        '2027-04',
        1e-14,
        from: '2026-04',
      );
      expect(suggested, 10000);
    });

    test('nextRecurringDate 按年闰年 2 月 29 日通过 anchorDay 在下一个闰年恢复', () {
      const rule = RecurringRule(
        id: 'r-leap',
        name: '闰年纪念',
        type: MoneyType.expense,
        amount: 1000,
        categoryId: 'c-food',
        accountId: 'a-cash',
        note: '',
        rule: RecurrenceRule.yearly,
        interval: 1,
        nextDate: '2024-02-29',
        anchorDay: 29,
        auto: false,
        enabled: true,
        createdAt: 1,
      );
      final d2025 = nextRecurringDate(
        '2024-02-29',
        RecurrenceRule.yearly,
        1,
        anchorDay: 29,
      );
      expect(d2025, '2025-02-28');
      final d2026 = nextRecurringDate(
        d2025,
        RecurrenceRule.yearly,
        1,
        anchorDay: 29,
      );
      expect(d2026, '2026-02-28');
      final d2027 = nextRecurringDate(
        d2026,
        RecurrenceRule.yearly,
        1,
        anchorDay: 29,
      );
      expect(d2027, '2027-02-28');
      final d2028 = nextRecurringDate(
        d2027,
        RecurrenceRule.yearly,
        1,
        anchorDay: 29,
      );
      expect(d2028, '2028-02-29');

      // 空字符串 endDate 视为无结束日期
      final dues = dueInstances(
        rule.copyWith(nextDate: '2026-01-01', endDate: ''),
        today: '2026-06-01',
      );
      expect(dues.dates, <String>['2026-01-01']);
    });

    test('parseQuickAdd 收入模式匹配收入分类；buildRecap 零预算不产生 NaN', () {
      final data = seedData();
      final parsed = parseQuickAdd(
        '工资 8500.5',
        data.categories,
        type: MoneyType.income,
      );
      expect(parsed, isNotNull);
      expect(parsed!.amount, 850050);
      expect(parsed.categoryId, 'i-salary');

      final zeroBudgetData = data.copyWith(
        transactions: const <LedgerTransaction>[
          LedgerTransaction(
            id: 't1',
            type: TxType.expense,
            amount: 5000,
            categoryId: 'c-food',
            accountId: 'a-cash',
            note: '午饭',
            date: '2026-04-02',
            createdAt: 1,
            updatedAt: 1,
          ),
        ],
        budgets: const <Budget>[
          Budget(id: 'b0', month: '2026-04', categoryId: 'all', amount: 0),
        ],
      );
      final recap = buildRecap(zeroBudgetData, '2026-04');
      expect(recap, isNotNull);
      expect(recap!.budget, isNotNull);
      expect(recap.budget!.ratio, 0.0);
      expect(recap.budget!.ratio.isFinite, isTrue);
    });
  });

  /* ================================================================== */
  /* 3. 通用组件与图表（Critical 0px 进度条、Toast、DashedBorder、溢出）  */
  /* ================================================================== */

  group('通用组件与图表回归', () {
    testWidgets('AppProgressBar 填充条高度非零且 danger 优先于自定义 color', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    AppProgressBar(
                      key: Key('normal-bar'),
                      value: 50,
                      height: 8,
                    ),
                    SizedBox(height: 12),
                    AppProgressBar(
                      key: Key('danger-bar'),
                      value: 120,
                      height: 10,
                      danger: true,
                      color: Colors.blue,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final normalFill = find.descendant(
        of: find.descendant(
          of: find.byKey(const Key('normal-bar')),
          matching: find.byType(FractionallySizedBox),
        ),
        matching: find.byType(DecoratedBox),
      );
      final Size normalSize = tester.getSize(normalFill);
      expect(normalSize.height, 8.0);
      expect(normalSize.width, closeTo(100.0, 0.5));

      final dangerFillFinder = find.descendant(
        of: find.descendant(
          of: find.byKey(const Key('danger-bar')),
          matching: find.byType(FractionallySizedBox),
        ),
        matching: find.byType(DecoratedBox),
      );
      expect(tester.getSize(dangerFillFinder).height, 10.0);
      final DecoratedBox dangerFill = tester.widget<DecoratedBox>(
        dangerFillFinder,
      );
      final BoxDecoration dec = dangerFill.decoration as BoxDecoration;
      expect(dec.color, isNull);
      expect(dec.gradient, AppGradients.progressDanger);
    });

    testWidgets('showAppToast 同帧连续调用与淡出期间替换均无叠层、无异常', (
      tester,
    ) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) {
                ctx = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      // 同帧同步连发 3 条，只展示最后一条且不触发 OverlayEntry 断言
      showAppToast(ctx, '第一条');
      showAppToast(ctx, '第二条');
      showAppToast(ctx, '第三条');
      await tester.pump();
      expect(find.text('第一条'), findsNothing);
      expect(find.text('第二条'), findsNothing);
      expect(find.text('第三条'), findsOneWidget);

      // 淡出动画中途再次触发新 toast
      await tester.pump(const Duration(milliseconds: 2250));
      showAppToast(ctx, '第四条');
      await tester.pump();
      expect(find.text('第三条'), findsNothing);
      expect(find.text('第四条'), findsOneWidget);

      await _settleToasts(tester);
      expect(find.text('第四条'), findsNothing);
    });

    test('DashedBorder.scale(0).paint 安全返回不死循环', () {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      const border = DashedBorder(
        side: BorderSide(color: Colors.grey),
      );
      border.scale(0).paint(canvas, const Rect.fromLTWH(0, 0, 100, 40));
      recorder.endRecording().dispose();
    });

    testWidgets('AppChip 超长文案在窄 Wrap 下省略不溢出；CategoryTrendBars 1.5x 字号不溢出', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.5),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: SizedBox(
              width: 160,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    children: <Widget>[
                      AppChip(
                        label: '一个非常非常非常长的分类名称用来验证窄屏不会溢出',
                        icon: 'food',
                        onTap: () {},
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const CategoryTrendBars(
                    data: <CategoryTrendPoint>[
                      CategoryTrendPoint(month: '2026-01', amount: 12000),
                      CategoryTrendPoint(month: '2026-02', amount: 34000),
                      CategoryTrendPoint(month: '2026-03', amount: 25000),
                    ],
                    color: Colors.orange,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  /* ================================================================== */
  /* 4. 统计 / 负债 / 记一笔 / 预算 / 设置 / App 壳回归                    */
  /* ================================================================== */

  group('业务页面与 App 壳回归', () {
    testWidgets('BalanceView 净资产变化百分比显示 20.0% 而非 0.2%', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final thisMonth = currentMonth();
      final lastMonth = addMonths(thisMonth, -1);
      final base = seedData();
      final data = base.copyWith(
        accounts: const <Account>[
          Account(
            id: 'a-cash',
            name: '现金',
            kind: AccountKind.cash,
            nature: AccountNature.asset,
            initialBalance: 100000, // 上月末净资产 ¥1,000
          ),
        ],
        transactions: <LedgerTransaction>[
          LedgerTransaction(
            id: 't-inc',
            type: TxType.income,
            amount: 20000, // 本月 +¥200 -> 净资产 ¥1,200（较上月 +20.0%）
            categoryId: 'c-salary',
            accountId: 'a-cash',
            note: '奖金',
            date: '$thisMonth-01',
            createdAt: 1,
            updatedAt: 1,
          ),
          // 确认上月有时间点但不改变 ¥1,000 基线
          LedgerTransaction(
            id: 't-noop',
            type: TxType.adjust,
            amount: 0,
            categoryId: '',
            accountId: 'a-cash',
            note: '',
            date: '$lastMonth-01',
            createdAt: 0,
            updatedAt: 0,
          ),
        ],
      );
      final adapter = InMemoryStorageAdapter();
      saveData(adapter, data);
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          StatsPage(
            month: thisMonth,
            onMonthChange: (_) {},
            view: StatsView.balance,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('20.0%'), findsNWidgets(2));
      expect(find.textContaining('0.2%'), findsNothing);
    });

    testWidgets('DebtPage 还款进度条内部填充高度非零（修复 0px 隐藏缺陷）', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final base = seedData();
      final data = base.copyWith(
        accounts: <Account>[
          ...base.accounts,
          const Account(
            id: 'a-cc',
            name: '招商信用卡',
            kind: AccountKind.credit,
            nature: AccountNature.liability,
            initialBalance: -50000,
            dueDay: 10,
          ),
        ],
        debts: const <DebtPlan>[
          DebtPlan(
            id: 'dp-1',
            accountId: 'a-cc',
            principal: 100000, // 已还 50%
            monthlyPayment: 10000,
            apr: 0,
            createdAt: 1,
          ),
        ],
      );
      final adapter = InMemoryStorageAdapter();
      saveData(adapter, data);
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          StatsPage(
            month: currentMonth(),
            onMonthChange: (_) {},
            view: StatsView.debt,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 找到所有 FractionallySizedBox，其中总览进度条与单卡进度条填充高度均应 > 0
      final fills = find.descendant(
        of: find.byType(FractionallySizedBox),
        matching: find.byType(DecoratedBox),
      );
      expect(fills, findsWidgets);
      for (final element in fills.evaluate()) {
        final box = element.renderObject! as RenderBox;
        expect(box.size.height, greaterThan(0));
        expect(box.size.width, greaterThan(0));
      }
    });

    testWidgets('QuickAdd 编辑含已归档账户的转账保留账户选择器；320px 宽无溢出', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const transferTx = LedgerTransaction(
        id: 't-tr',
        type: TxType.transfer,
        amount: 5000,
        categoryId: '',
        accountId: 'a-active',
        toAccountId: 'a-old',
        note: '转给旧卡',
        date: '2026-04-02',
        createdAt: 1,
        updatedAt: 1,
      );
      final base = seedData();
      final data = base.copyWith(
        accounts: const <Account>[
          Account(
            id: 'a-active',
            name: '现金',
            kind: AccountKind.cash,
            nature: AccountNature.asset,
            initialBalance: 0,
          ),
          Account(
            id: 'a-old',
            name: '旧银行卡',
            kind: AccountKind.bank,
            nature: AccountNature.asset,
            initialBalance: 0,
            archived: true,
          ),
        ],
        transactions: const <LedgerTransaction>[transferTx],
      );
      final adapter = InMemoryStorageAdapter();
      saveData(adapter, data);
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          Builder(
            builder: (BuildContext context) => ElevatedButton(
              onPressed: () => showQuickAddSheet(context, draft: transferTx),
              child: const Text('编辑转账'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('编辑转账'));
      await tester.pumpAndSettle();

      // 尽管活跃账户只有 1 个，但编辑历史转账仍显示已归档账户并允许直接保存，不出现「至少需要 2 个账户」空态
      expect(find.textContaining('至少需要 2 个账户'), findsNothing);
      expect(find.text('旧银行卡（已归档）'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('确认转账'));
      await tester.pumpAndSettle();
      await _settleToasts(tester);
      final saved = store.data.transactions.firstWhere((t) => t.id == 't-tr');
      expect(saved.accountId, 'a-active');
      expect(saved.toAccountId, 'a-old');
    });

    testWidgets('BudgetPage 编辑 2 月 28 日的 31 号锚定规则不丢失 anchorDay，超支标签为 danger 色', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final thisMonth = currentMonth();
      final base = seedData();
      final data = base.copyWith(
        transactions: <LedgerTransaction>[
          LedgerTransaction(
            id: 't-over',
            type: TxType.expense,
            amount: 20000,
            categoryId: 'c-food',
            accountId: 'a-cash',
            note: '聚餐',
            date: '$thisMonth-02',
            createdAt: 1,
            updatedAt: 1,
          ),
        ],
        budgets: <Budget>[
          Budget(
            id: 'b-food',
            month: thisMonth,
            categoryId: 'c-food',
            amount: 10000, // 超支
          ),
        ],
        recurring: const <RecurringRule>[
          RecurringRule(
            id: 'r-31',
            name: '月底房租',
            type: MoneyType.expense,
            amount: 300000,
            categoryId: 'c-housing',
            accountId: 'a-bank',
            note: '',
            rule: RecurrenceRule.monthly,
            interval: 1,
            nextDate: '2027-02-28',
            anchorDay: 31,
            auto: false,
            enabled: true,
            createdAt: 1,
          ),
        ],
      );
      final adapter = InMemoryStorageAdapter();
      saveData(adapter, data);
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          BudgetPage(month: thisMonth, onMonthChange: (_) {}),
        ),
      );
      await tester.pumpAndSettle();

      // 超支标签必须显式传入 colors.danger
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.widgetWithText(AppTag, '超支'),
        200,
        scrollable: scrollable,
      );
      final AppTag overTag = tester.widget<AppTag>(
        find.widgetWithText(AppTag, '超支'),
      );
      expect(overTag.color, AppTheme.light().extension<AppColors>()!.danger);

      // 打开周期账单编辑，仅改名称不改日期 -> anchorDay 保持 31
      await tester.scrollUntilVisible(
        find.text('月底房租'),
        200,
        scrollable: scrollable,
      );
      await tester.tap(find.text('月底房租'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '月底房租改名');
      await tester.tap(find.text('保存修改'));
      await tester.pumpAndSettle();
      await _settleToasts(tester);

      final updated = store.data.recurring.firstWhere((r) => r.id == 'r-31');
      expect(updated.name, '月底房租改名');
      expect(updated.nextDate, '2027-02-28');
      expect(updated.anchorDay, 31);
    });

    testWidgets('SettingsPage 禁止删除最后一个可用分类；余额校准保留透支与溢缴方向', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final base = seedData();
      final data = base.copyWith(
        accounts: const <Account>[
          Account(
            id: 'a-overdraft',
            name: '透支储蓄卡',
            kind: AccountKind.bank,
            nature: AccountNature.asset,
            initialBalance: -50000, // 透支 ¥500
          ),
          Account(
            id: 'a-overpaid',
            name: '溢缴信用卡',
            kind: AccountKind.credit,
            nature: AccountNature.liability,
            initialBalance: 20000, // 溢缴 ¥200
          ),
        ],
        categories: const <LedgerCategory>[
          LedgerCategory(
            id: 'c-food',
            name: '餐饮',
            icon: 'food',
            color: '#f97316',
            type: MoneyType.expense,
          ),
          LedgerCategory(
            id: 'c-only-inc',
            name: '唯一收入',
            icon: 'money',
            color: '#10b981',
            type: MoneyType.income,
          ),
        ],
      );
      final adapter = InMemoryStorageAdapter();
      saveData(adapter, data);
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      // 1) 余额校准：透支资产与溢缴负债打开时均保持 diff == 0
      await tester.pumpWidget(
        _wrapWithStore(
          store,
          Builder(
            builder: (BuildContext context) => Column(
              children: <Widget>[
                ElevatedButton(
                  onPressed: () => showReconcileSheet(
                    context,
                    initialAccountId: 'a-overdraft',
                  ),
                  child: const Text('校准透支'),
                ),
                ElevatedButton(
                  onPressed: () => showReconcileSheet(
                    context,
                    initialAccountId: 'a-overpaid',
                  ),
                  child: const Text('校准溢缴'),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.text('校准透支'));
      await tester.pumpAndSettle();
      expect(find.text('余额一致，保存后不会产生记录'), findsOneWidget);
      expect(find.text('实际透支'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('校准溢缴'));
      await tester.pumpAndSettle();
      expect(find.text('余额一致，保存后不会产生记录'), findsOneWidget);
      expect(find.text('实际溢缴'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      // 2) SettingsPage 删除最后一个可用收入分类被拦截
      await tester.pumpWidget(
        _wrapWithStore(
          store,
          SettingsPage(onOpenAchievements: () {}, fileIo: _NoopFileIo()),
        ),
      );
      await tester.pumpAndSettle();

      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('收入分类'),
        200,
        scrollable: scrollable,
      );
      await tester.tap(find.text('收入分类'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('唯一收入'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除分类'));
      await tester.pumpAndSettle();
      expect(find.text('至少保留一个可用分类'), findsOneWidget);
      expect(
        store.data.categories.any((c) => c.id == 'c-only-inc'),
        isTrue,
      );
      await _settleToasts(tester);
    });

    testWidgets('JizhangApp: didRequestAppExit 立即落盘、返回键切回明细页、只读模式拦截记账', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 1) didRequestAppExit 落盘 + 非首页返回键切回明细页
      final adapter = InMemoryStorageAdapter();
      final base = seedData();
      saveData(
        adapter,
        base.copyWith(
          settings: base.settings.copyWith(seenBadges: const <String>['first-tx']),
        ),
      );
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(seconds: 30), // 故意拉长防抖窗口
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(JizhangApp(store: store, fileIo: _NoopFileIo()));
      await tester.pumpAndSettle();

      // 写入一笔账单，此时仍在 30s 防抖窗口内尚未写盘
      final beforeRaw = adapter.store[storageKey];
      store.addTransaction(
        type: TxType.expense,
        amount: 4200,
        categoryId: 'c-food',
        accountId: 'a-cash',
        note: '退出落盘测试',
        date: todayKey(),
      );
      expect(adapter.store[storageKey], beforeRaw);

      // 触发桌面退出回调 -> 立即 flushSave 落盘
      await tester.binding.handleRequestAppExit();
      expect(adapter.store[storageKey], contains('退出落盘测试'));

      // 切到「我的」页后模拟系统返回 -> 切回「明细」页
      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      expect(find.text('数据在本机'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('退出落盘测试'), findsOneWidget);

      // 2) 只读保护模式下点击 FAB 记账保存会被告警拦截且不改数据
      final corruptAdapter = InMemoryStorageAdapter();
      corruptAdapter.store[storageKey] = '{broken';
      final corruptStore = AppStore(
        adapter: corruptAdapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(corruptStore.dispose);

      await tester.pumpWidget(
        JizhangApp(store: corruptStore, fileIo: _NoopFileIo()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('记一笔'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5'));
      await tester.pump();
      await tester.tap(find.text('记一笔支出'));
      await tester.pumpAndSettle();
      expect(find.text('当前处于只读保护模式，请先恢复备份或重置数据'), findsOneWidget);
      expect(corruptStore.data.transactions, isEmpty);
      expect(corruptAdapter.store[storageKey], '{broken');
      await _settleToasts(tester);
    });
  });

  group('主题对比度、图表、导航栏与业务表单新回归测试', () {
    double channelLuminance(double channel) => channel <= 0.03928
        ? channel / 12.92
        : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();

    double luminance(Color c) =>
        0.2126 * channelLuminance(c.r) +
        0.7152 * channelLuminance(c.g) +
        0.0722 * channelLuminance(c.b);

    double contrast(Color a, Color b) {
      final la = luminance(a);
      final lb = luminance(b);
      final hi = math.max(la, lb);
      final lo = math.min(la, lb);
      return (hi + 0.05) / (lo + 0.05);
    }

    test('AppTheme 浅/深色核心前景色与背景满足 WCAG AA (>= 4.5:1)', () {
      const light = AppColors.light;
      const dark = AppColors.dark;
      final darkScheme = AppTheme.dark().colorScheme;

      for (final fg in [
        light.primary,
        light.income,
        light.expense,
        light.danger,
        light.warn,
        light.text3,
      ]) {
        expect(contrast(fg, light.surface), greaterThanOrEqualTo(4.5));
        expect(contrast(fg, light.surface2), greaterThanOrEqualTo(4.5));
      }
      for (final stop in AppGradients.primary.colors) {
        expect(contrast(Colors.white, stop), greaterThanOrEqualTo(4.5));
      }

      expect(contrast(dark.text3, dark.surface), greaterThanOrEqualTo(4.5));
      expect(contrast(dark.text3, dark.surface2), greaterThanOrEqualTo(4.5));
      expect(
        contrast(darkScheme.onPrimary, darkScheme.primary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(darkScheme.onError, darkScheme.error),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('AppTabBar 在 1.8x 字体放大下不溢出、禁用态 AppToggle 与极小切片 DonutChart 正常', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var toggled = false;
      final store = AppStore(adapter: InMemoryStorageAdapter());
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          Column(
            children: [
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const DonutChart(
                        total: 1000001,
                        items: [
                          BreakdownItem(
                            id: 'c1',
                            name: '大项',
                            icon: 'food',
                            color: '#4c6fff',
                            amount: 1000000,
                            count: 1,
                            share: 0.999999,
                          ),
                          BreakdownItem(
                            id: 'c2',
                            name: '极小项',
                            icon: 'box',
                            color: '#ef4b5f',
                            amount: 1,
                            count: 1,
                            share: 0.000001,
                          ),
                        ],
                      ),
                      AppToggle(
                        value: true,
                        semanticLabel: '禁用开关',
                        onChanged: null,
                      ),
                    ],
                  ),
                ),
              ),
              AppTabBar(
                tab: TabKey.home,
                onChange: (_) {},
                onAdd: ([QuickMode mode = QuickMode.expense]) {},
                dueCount: 12,
              ),
            ],
          ),
          textScale: 1.8,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('9+'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('分类占比图')), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('禁用开关'));
      await tester.pump();
      expect(toggled, isFalse);
      final toggleSem = tester.getSemantics(find.bySemanticsLabel('禁用开关'));
      expect(toggleSem.flagsCollection.isEnabled, ui.Tristate.isFalse);
    });

    testWidgets('QuickAddSheet 保留 TxType.adjust 调账、关闭键 Enter 不误提交、点金额收回备注焦点', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = InMemoryStorageAdapter();
      final base = seedData();
      saveData(
        adapter,
        base.copyWith(
          transactions: [
            LedgerTransaction(
              id: 'tx-adj',
              type: TxType.adjust,
              amount: -5000,
              categoryId: '',
              accountId: 'a-bank',
              note: '对账调减',
              date: todayKey(),
              createdAt: 10,
              updatedAt: 10,
            ),
          ],
        ),
      );
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showQuickAddSheet(
                ctx,
                draft: store.data.transactions.single,
              ),
              child: const Text('打开调账'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开调账'));
      await tester.pumpAndSettle();

      expect(find.text('调账'), findsOneWidget);
      expect(find.text('减少余额'), findsOneWidget);
      expect(find.text('保存调账'), findsOneWidget);

      // 焦点进备注后，点击金额展示区应收回备注焦点
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isTrue,
      );
      await tester.tap(find.text('−¥'));
      await tester.pump();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isFalse,
      );

      // 聚焦关闭按钮按 Enter 应关闭弹窗而不是保存覆盖
      final closeBtn = find.byTooltip('关闭');
      final closeCtx = tester.element(closeBtn);
      Focus.of(closeCtx).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('保存调账'), findsNothing);
      expect(store.data.transactions.single.amount, -5000);
      expect(store.data.transactions.single.type, TxType.adjust);

      // 再次打开并改方向保存，类型仍为 TxType.adjust
      await tester.tap(find.text('打开调账'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('增加余额'));
      await tester.pump();
      await tester.tap(find.text('保存调账'));
      await tester.pumpAndSettle();
      await _settleToasts(tester);

      final updated = store.data.transactions.single;
      expect(updated.type, TxType.adjust);
      expect(updated.amount, 5000);
      expect(updated.accountId, 'a-bank');
    });

    testWidgets('HomePage 账户筛选含转入转账，且被筛选账户归档后自动恢复全部显示', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final today = todayKey();
      final month = currentMonth();
      final adapter = InMemoryStorageAdapter();
      saveData(
        adapter,
        seedData().copyWith(
          transactions: [
            LedgerTransaction(
              id: 't-tr',
              type: TxType.transfer,
              amount: 8800,
              categoryId: '',
              accountId: 'a-cash',
              toAccountId: 'a-bank',
              note: '转给银行卡',
              date: today,
              createdAt: 20,
              updatedAt: 20,
            ),
            LedgerTransaction(
              id: 't-cash',
              type: TxType.expense,
              amount: 1200,
              categoryId: 'c-food',
              accountId: 'a-cash',
              note: '现金消费',
              date: today,
              createdAt: 10,
              updatedAt: 10,
            ),
          ],
        ),
      );
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          HomePage(
            month: month,
            onMonthChange: (_) {},
            onEdit: (_) {},
            onAdd: ([QuickMode mode = QuickMode.expense]) {},
            onQuickAdd: (_) {},
            onManageTemplates: () {},
            onOpenAchievements: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bankChip = find.widgetWithText(AppChip, '银行卡');
      await tester.ensureVisible(bankChip);
      await tester.pumpAndSettle();
      await tester.tap(bankChip);
      await tester.pumpAndSettle();
      expect(find.text('转给银行卡'), findsOneWidget);
      expect(find.text('现金消费'), findsNothing);

      // 归档银行卡后，列表自动退出已不存在的筛选而不卡死空状态
      store.updateAccount('a-bank', archived: true);
      store.flushSave();
      await tester.pumpAndSettle();
      expect(find.text('转给银行卡'), findsOneWidget);
      expect(find.text('现金消费'), findsOneWidget);
    });

    testWidgets('ReconcileSheet 空输入禁止清零，输入 0 可正常校准', (tester) async {
      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = InMemoryStorageAdapter();
      saveData(
        adapter,
        seedData().copyWith(
          transactions: [
            LedgerTransaction(
              id: 't-in',
              type: TxType.income,
              amount: 10000,
              categoryId: 'i-salary',
              accountId: 'a-cash',
              note: '底薪',
              date: todayKey(),
              createdAt: 1,
              updatedAt: 1,
            ),
          ],
        ),
      );
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showReconcileSheet(ctx, initialAccountId: 'a-cash'),
              child: const Text('校准'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('校准'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tester.tap(find.text('保存校准'));
      await tester.pumpAndSettle();
      expect(find.text('请填写实际金额'), findsOneWidget);
      expect(store.data.transactions, hasLength(1));

      await tester.enterText(find.byType(TextField), '0');
      await tester.pump();
      await tester.tap(find.text('保存校准'));
      await tester.pumpAndSettle();
      await _settleToasts(tester);
      expect(find.text('保存校准'), findsNothing);
      final cash = store.data.accounts.firstWhere((a) => a.id == 'a-cash');
      expect(accountBalance(store.data.transactions, cash), 0);
    });

    testWidgets('SettingsPage 编辑负债账户切换图标保留负债与负期初欠款，删除分类时编辑保存安全拦截', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = InMemoryStorageAdapter();
      final base = seedData();
      saveData(
        adapter,
        base.copyWith(
          accounts: [
            ...base.accounts,
            const Account(
              id: 'a-debt',
              name: '个人借条',
              kind: AccountKind.other,
              nature: AccountNature.liability,
              initialBalance: -12000,
            ),
          ],
          categories: [
            ...base.categories,
            const LedgerCategory(
              id: 'c-temp',
              name: '临时分类',
              icon: 'box',
              color: '#64748b',
              type: MoneyType.expense,
            ),
          ],
        ),
      );
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          SettingsPage(onOpenAchievements: () {}, fileIo: _NoopFileIo()),
        ),
      );
      await tester.pumpAndSettle();

      // 1) 编辑负债账户并换类型图标
      await tester.tap(find.text('个人借条'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('银行卡').last);
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      await _settleToasts(tester);

      final savedAcc = store.data.accounts.firstWhere((a) => a.id == 'a-debt');
      expect(savedAcc.kind, AccountKind.bank);
      expect(savedAcc.nature, AccountNature.liability);
      expect(savedAcc.initialBalance, -12000);

      // 2) 打开分类编辑弹窗后并发删除该分类，点击保存弹出提示且安全关闭
      await tester.scrollUntilVisible(
        find.text('支出分类'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('支出分类'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('临时分类'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('临时分类'));
      await tester.pumpAndSettle();

      store.deleteCategory('c-temp');
      await tester.pump();
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      expect(find.text('该分类已不存在'), findsOneWidget);
      await _settleToasts(tester);
    });

    testWidgets('BalanceView 纯负债显示 >100% 负债率；DebtPage 已有还款日未填本金点击保存给提示', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = InMemoryStorageAdapter();
      saveData(
        adapter,
        seedData().copyWith(
          accounts: const [
            Account(
              id: 'a-card',
              name: '招行信用卡',
              kind: AccountKind.credit,
              nature: AccountNature.liability,
              initialBalance: -50000,
              dueDay: 15,
            ),
          ],
        ),
      );
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          SingleChildScrollView(child: BalanceView(month: currentMonth())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('资产负债率 >100%'), findsOneWidget);

      await tester.pumpWidget(
        _wrapWithStore(store, const SingleChildScrollView(child: DebtPage())),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('招行信用卡').last,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('招行信用卡').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存计划'));
      await tester.pumpAndSettle();
      expect(find.text('还款日已保存'), findsNothing);
      expect(find.textContaining('请修改还款日'), findsOneWidget);
      await _settleToasts(tester);
    });
  });

  group('v1.3.9 优化回归测试', () {
    testWidgets('负资产与负结余不再显示 ¥-26，空图表刻度不再显示 ¥0.01', (tester) async {
      expect(computeChartScale(0).maxLabel, '¥0');
      expect(computeChartScale(-2550).maxLabel, '¥0');
      expect(computeChartScale(1).maxLabel, '¥0.01');

      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final month = currentMonth();
      final adapter = InMemoryStorageAdapter();
      saveData(
        adapter,
        seedData().copyWith(
          accounts: const [
            Account(
              id: 'a-cash',
              name: '现金',
              kind: AccountKind.cash,
              nature: AccountNature.asset,
              initialBalance: 0,
            ),
          ],
          transactions: [
            LedgerTransaction(
              id: 't-neg',
              type: TxType.expense,
              amount: 2550,
              categoryId: 'c-food',
              accountId: 'a-cash',
              note: '咖啡',
              date: '$month-05',
              createdAt: 100,
              updatedAt: 100,
            ),
          ],
        ),
      );
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          SingleChildScrollView(child: BalanceView(month: month)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('¥-'), findsNothing);
      expect(find.text('-¥26'), findsNothing);
      expect(find.text('-¥25.50'), findsAtLeastNWidgets(3));
      expect(find.textContaining('净资产 -¥25.50'), findsOneWidget);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          SettingsPage(onOpenAchievements: () {}, fileIo: _NoopFileIo()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('¥-'), findsNothing);
      expect(find.text('总资产 -¥25.50', findRichText: true), findsOneWidget);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          SingleChildScrollView(
            child: FlowView(
              month: month,
              onOpenRecap: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('¥-'), findsNothing);
      expect(find.text('1 笔记录 · 净支出 ¥26'), findsOneWidget);
      expect(find.text('-¥25.50'), findsAtLeastNWidgets(1));

      // 设总预算 20 元，25.50 元支出超过预算后显示“超支”
      store.setBudget(month, 'all', 2000);
      store.flushSave();
      await tester.pumpAndSettle();
      expect(find.text('1 笔记录 · 超支 ¥6'), findsOneWidget);
    });

    testWidgets('HomePage 跨月搜索开关可切换至全部月份并查出历史记录', (tester) async {
      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = InMemoryStorageAdapter();
      saveData(
        adapter,
        seedData().copyWith(
          transactions: const [
            LedgerTransaction(
              id: 't-cur',
              type: TxType.expense,
              amount: 1800,
              categoryId: 'c-food',
              accountId: 'a-cash',
              note: '本月拿铁',
              date: '2026-03-10',
              createdAt: 200,
              updatedAt: 200,
            ),
            LedgerTransaction(
              id: 't-old',
              type: TxType.expense,
              amount: 32000,
              categoryId: 'c-food',
              accountId: 'a-cash',
              note: '跨月体检',
              date: '2026-01-15',
              createdAt: 100,
              updatedAt: 100,
            ),
          ],
        ),
      );
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        _wrapWithStore(
          store,
          HomePage(
            month: '2026-03',
            onMonthChange: (_) {},
            onEdit: (_) {},
            onAdd: ([QuickMode mode = QuickMode.expense]) {},
            onQuickAdd: (_) {},
            onManageTemplates: () {},
            onOpenAchievements: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      expect(find.text('仅本月'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '体检');
      await tester.pumpAndSettle();
      expect(find.text('跨月体检'), findsNothing);
      expect(find.text('没有找到匹配的记录'), findsOneWidget);

      await tester.tap(find.text('仅本月'));
      await tester.pumpAndSettle();
      expect(find.text('全部月份'), findsOneWidget);
      expect(find.text('跨月体检'), findsOneWidget);
    });

    testWidgets('QuickAddSheet 备注提示随桌面与移动平台区分，暗黑模式系统栏对比度正确', (
      tester,
    ) async {
      final darkOverlay = systemUiOverlayStyleFor(Brightness.dark);
      expect(darkOverlay.statusBarIconBrightness, Brightness.light);
      expect(darkOverlay.systemNavigationBarIconBrightness, Brightness.light);
      expect(
        AppTheme.dark().appBarTheme.systemOverlayStyle,
        darkOverlay,
      );

      tester.view.physicalSize = const Size(500, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = InMemoryStorageAdapter();
      saveData(adapter, seedData());
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      Widget quickAddHost(TargetPlatform platform) {
        return StoreScope(
          store: store,
          child: MaterialApp(
            theme: AppTheme.light().copyWith(platform: platform),
            locale: const Locale('zh', 'CN'),
            supportedLocales: const <Locale>[Locale('zh', 'CN')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showQuickAddSheet(context),
                  child: const Text('打开记账'),
                ),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(quickAddHost(TargetPlatform.android));
      await tester.tap(find.text('打开记账'));
      await tester.pumpAndSettle();
      expect(find.text('备注，如“早餐 12”点 ⚡ 解析'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(quickAddHost(TargetPlatform.windows));
      await tester.tap(find.text('打开记账'));
      await tester.pumpAndSettle();
      expect(find.text('备注，也可输入“早餐 12”后回车'), findsOneWidget);
    });
  });
}
