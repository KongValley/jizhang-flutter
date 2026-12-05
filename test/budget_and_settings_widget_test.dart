// 预算页、设置页、模板与成就弹层组件测试（覆盖 360px / 320px 宽度）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/core/file_io.dart';
import 'package:jizhang_app/core/insights.dart';
import 'package:jizhang_app/core/models.dart';
import 'package:jizhang_app/core/storage.dart';
import 'package:jizhang_app/core/store.dart';
import 'package:jizhang_app/core/utils.dart';
import 'package:jizhang_app/core/version.dart';
import 'package:jizhang_app/pages/achievements_sheets.dart';
import 'package:jizhang_app/pages/budget_page.dart';
import 'package:jizhang_app/pages/settings_page.dart';
import 'package:jizhang_app/pages/templates_sheets.dart';
import 'package:jizhang_app/theme/app_theme.dart';
import 'package:jizhang_app/widgets/common_ui.dart';

class _FakeFileIo implements FileIo {
  String? backup;
  final List<String> saved = [];

  @override
  Future<bool> saveTextFile({
    required String fileName,
    required String content,
    required String mimeType,
    String? dialogTitle,
  }) async {
    saved.add('$fileName|$mimeType|${content.length}');
    return true;
  }

  @override
  Future<String?> pickJsonText({String? dialogTitle}) async => backup;
}

AppData _seed() {
  final month = currentMonth();
  final lastMonth = addMonths(month, -1);
  final seed = seedData();
  final today = todayKey();
  return AppData(
    version: 4,
    transactions: [
      LedgerTransaction(
        id: 't1', type: TxType.expense, amount: 350000, categoryId: 'c-food',
        accountId: 'a-cash', note: '午饭和牛排大餐', date: today, createdAt: 1, updatedAt: 1,
      ),
      LedgerTransaction(
        id: 't2', type: TxType.income, amount: 8000000, categoryId: 'i-salary',
        accountId: 'a-bank', note: '', date: today, createdAt: 2, updatedAt: 2,
      ),
      LedgerTransaction(
        id: 't3', type: TxType.transfer, amount: 100000, categoryId: '',
        accountId: 'a-bank', toAccountId: 'a-credit', note: '', date: today, createdAt: 3, updatedAt: 3,
      ),
    ],
    categories: seed.categories,
    accounts: [
      ...seed.accounts,
      const Account(
        id: 'a-credit', name: '信用卡', kind: AccountKind.credit,
        nature: AccountNature.liability, initialBalance: -120000, dueDay: 5,
      ),
      const Account(
        id: 'a-old', name: '旧卡', kind: AccountKind.bank,
        nature: AccountNature.asset, initialBalance: 0, archived: true,
      ),
    ],
    budgets: [
      Budget(id: 'b-all', month: month, categoryId: 'all', amount: 500000),
      Budget(id: 'b-food', month: month, categoryId: 'c-food', amount: 300000),
      Budget(id: 'b-last', month: lastMonth, categoryId: 'all', amount: 400000),
    ],
    recurring: [
      RecurringRule(
        id: 'r1', name: '房租', type: MoneyType.expense, amount: 300000,
        categoryId: 'c-home', accountId: 'a-bank', note: '每月 1 号',
        rule: RecurrenceRule.monthly, interval: 1, nextDate: today,
        anchorDay: 1, auto: false, enabled: true, createdAt: 1,
      ),
      const RecurringRule(
        id: 'r2', name: '', type: MoneyType.income, amount: 8000000,
        categoryId: 'i-salary', accountId: 'a-bank', note: '工资',
        rule: RecurrenceRule.monthly, interval: 2, nextDate: '2026-06-15',
        anchorDay: 15, endDate: '2030-12-31', auto: true, enabled: false, createdAt: 2,
      ),
    ],
    recurringDues: [
      RecurringDue(id: 'd1', ruleId: 'r1', date: today, createdAt: 1),
    ],
    templates: const [
      QuickTemplate(
        id: 'q1', label: '午饭', type: MoneyType.expense, amount: 2500,
        categoryId: 'c-food', accountId: 'a-cash', note: '公司楼下', createdAt: 1,
      ),
    ],
    debts: const [],
    settings: const AppSettings(
      theme: ThemeModeSetting.light, budgetReminder: true, overspendAlert: true, seenBadges: [],
    ),
    updatedAt: 1,
  );
}

Future<(AppStore, _FakeFileIo)> _pump(
  WidgetTester tester,
  Widget home, {
  double width = 360,
  _FakeFileIo? io,
  AppData? data,
}) async {
  tester.view.physicalSize = Size(width, 780);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final adapter = InMemoryStorageAdapter();
  saveData(adapter, data ?? _seed());
  final store = AppStore(adapter: adapter, debounceDuration: const Duration(milliseconds: 10));
  addTearDown(store.dispose);
  final fileIo = io ?? _FakeFileIo();
  await tester.pumpWidget(
    StoreScope(
      store: store,
      child: MaterialApp(theme: AppTheme.light(), home: Scaffold(body: home)),
    ),
  );
  await tester.pump();
  return (store, fileIo);
}

/// 等动画结束（toast 仍在屏幕上，可以断言）
Future<void> _settle(WidgetTester tester) => tester.pumpAndSettle();

/// 测试结束前把 toast 计时器走完，避免「Timer still pending」
Future<void> _drain(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

Widget _budgetHost() {
  return StatefulBuilder(
    builder: (BuildContext context, StateSetter setState) {
      return Builder(
        builder: (BuildContext context) {
          return BudgetPage(
            month: currentMonth(),
            onMonthChange: (_) => setState(() {}),
          );
        },
      );
    },
  );
}

void main() {
  group('BudgetPage', () {
    for (final width in [360.0, 320.0]) {
      testWidgets('渲染 + 总预算/分类预算/周期账单弹层 @$width', (tester) async {
        final (store, _) = await _pump(tester, _budgetHost(), width: width);
        expect(find.text('预算'), findsOneWidget);
        expect(find.text('总预算'), findsOneWidget);
        expect(find.text('待入账的周期账单'), findsOneWidget);
        expect(find.text('房租'), findsNWidgets(2));
        expect(find.text('周期账单'), findsNWidgets(2)); // 卡片标题 + 空名称规则被规范化为「周期账单」
        expect(find.text('分类预算'), findsOneWidget);
        expect(find.text('超支'), findsOneWidget);
        expect(find.text('添加分类预算'), findsOneWidget);
        expect(find.text('需确认'), findsOneWidget);
        expect(find.text('自动'), findsOneWidget);
        expect(find.textContaining('每 2 月'), findsOneWidget);
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.textContaining('剩余预算'),
          200,
          scrollable: scrollable,
        );
        expect(find.textContaining('剩余预算'), findsOneWidget);
        await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
        await _settle(tester);

        // 跳过
        await tester.tap(find.text('跳过'));
        await _settle(tester);
        expect(find.text('已跳过这次'), findsOneWidget);
        expect(store.data.recurringDues, isEmpty);

        // 编辑总预算
        await tester.tap(find.text('编辑'));
        await _settle(tester);
        expect(find.text('本月总预算'), findsOneWidget);
        expect(find.text('保存预算'), findsOneWidget);
        expect(find.text('删除该预算'), findsOneWidget);
        await tester.tap(find.text('¥1000'));
        await tester.tap(find.text('保存预算'));
        await _settle(tester);
        expect(find.text('预算已保存'), findsOneWidget);
        expect(find.textContaining('已用 350%'), findsOneWidget);
        expect(find.textContaining('本月已超支 ¥2,500'), findsOneWidget);
        expect(
          store.data.budgets
              .firstWhere(
                (b) => b.month == currentMonth() && b.categoryId == 'all',
              )
              .amount,
          100000,
        );

        // 分类预算 → 删除
        await tester.scrollUntilVisible(
          find.text('餐饮'),
          200,
          scrollable: scrollable,
        );
        await tester.tap(find.text('餐饮'));
        await _settle(tester);
        expect(find.text('餐饮预算'), findsOneWidget);
        expect(find.textContaining('该分类本月已支出'), findsOneWidget);
        await tester.tap(find.text('删除该预算'));
        await _settle(tester);
        expect(find.text('预算已删除'), findsOneWidget);
        expect(store.data.budgets.where((b) => b.categoryId == 'c-food'), isEmpty);

        // 编辑周期账单
        await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
        await _settle(tester);
        await tester.scrollUntilVisible(
          find.text('房租'),
          200,
          scrollable: scrollable,
        );
        await tester.tap(find.text('房租'));
        await _settle(tester);
        expect(find.text('编辑周期账单'), findsOneWidget);
        expect(find.text('删除该周期账单'), findsOneWidget);
        expect(find.text('每月'), findsNWidgets(2)); // 弹层副标题 + 频率分段按钮
        await tester.enterText(find.byType(TextField).first, '房租涨了');
        await tester.tap(find.text('保存修改'));
        await _settle(tester);
        expect(find.text('周期账单已更新'), findsOneWidget);
        final r1 = store.data.recurring.firstWhere((r) => r.id == 'r1');
        expect(r1.name, '房租涨了');
        expect(r1.anchorDay, 1);
        expect(r1.enabled, isTrue);

        // 新建周期账单：校验
        await tester.tap(find.text('添加'));
        await _settle(tester);
        expect(find.text('新建周期账单'), findsOneWidget);
        await tester.tap(find.text('添加周期账单'));
        await _settle(tester);
        expect(find.text('请输入金额'), findsOneWidget);
        await tester.enterText(find.byType(TextField).at(1), '66.6');
        await tester.tap(find.text('添加周期账单'));
        await _settle(tester);
        expect(find.text('给这条周期账单起个名字'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, '视频会员');
        await tester.tap(find.text('收入'));
        await tester.pump();
        await tester.tap(find.text('工资'));
        await tester.pump();
        await tester.tap(find.text('添加周期账单'));
        await _settle(tester);
        expect(find.text('周期账单已添加'), findsOneWidget);
        expect(store.data.recurring.length, 3);
        expect(store.data.recurring.last.type, MoneyType.income);
        expect(store.data.recurring.last.amount, 6660);
        expect(store.data.recurring.last.anchorDay, int.parse(todayKey().substring(8, 10)));

        // 新建且今天到期的周期账单（非自动）会立刻生成待入账项
        expect(store.data.recurringDues.length, 1);

        // 删除周期账单（定位可点击的 _RecurringRow，避免与顶部待入账卡片重名冲突）
        final ruleRowFinder = find.widgetWithText(InkWell, '视频会员');
        await tester.scrollUntilVisible(
          ruleRowFinder,
          200,
          scrollable: scrollable,
        );
        await tester.tap(ruleRowFinder);
        await _settle(tester);
        await tester.tap(find.text('删除该周期账单'));
        await _settle(tester);
        expect(find.text('删除这条周期账单？'), findsOneWidget);
        await tester.tap(find.text('删除').last);
        await _settle(tester);
        expect(store.data.recurring.length, 2);
        expect(find.text('周期账单已删除'), findsOneWidget);
        await _drain(tester);
      });
    }

    testWidgets('空状态 + 复制上月预算', (tester) async {
      final data = _seed();
      final month = currentMonth();
      final trimmed = data.copyWith(
        budgets: [data.budgets.firstWhere((b) => b.month != month)],
        recurring: const [],
        recurringDues: const [],
      );
      final (store, _) = await _pump(tester, _budgetHost(), data: trimmed);
      expect(find.text('还没有设置本月预算'), findsOneWidget);
      expect(find.text('设置总预算'), findsOneWidget);
      expect(find.text('还没有周期账单，房租、订阅、工资都可以自动记'), findsOneWidget);

      // 未设置时打开总预算弹层不应显示「删除该预算」
      await tester.tap(find.text('设置总预算'));
      await _settle(tester);
      expect(find.text('本月总预算'), findsOneWidget);
      expect(find.text('删除该预算'), findsNothing);
      await tester.tap(find.byTooltip('关闭'));
      await _settle(tester);

      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('给容易超支的分类单独设个额度，比如餐饮、购物。'), 200, scrollable: scrollable);
      await tester.scrollUntilVisible(find.text('复制上月预算（1 项）'), 200, scrollable: scrollable);
      await tester.tap(find.text('复制上月预算（1 项）'));
      await _settle(tester);
      expect(find.text('已复制上月预算'), findsOneWidget);
      expect(store.data.budgets.where((b) => b.month == month).length, 1);

      // 复制后回到顶部，总预算卡片变为已设置状态（「编辑」替代「设置总预算」）
      await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
      await _settle(tester);
      expect(find.text('设置总预算'), findsNothing);
      expect(find.text('编辑'), findsOneWidget);
      await tester.tap(find.text('编辑'));
      await _settle(tester);
      expect(find.text('本月总预算'), findsOneWidget);
      expect(find.text('删除该预算'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await _settle(tester);
      await _drain(tester);
    });
  });

  group('SettingsPage', () {
    for (final width in [360.0, 320.0]) {
      testWidgets('渲染 + 账户/分类/数据操作 @$width', (tester) async {
        final io = _FakeFileIo();
        final (store, fileIo) = await _pump(
          tester,
          SettingsPage(onOpenAchievements: () {}, fileIo: io),
          width: width,
          io: io,
        );
        expect(find.text('我的'), findsOneWidget);
        expect(find.text('数据在本机'), findsOneWidget);
        expect(find.text('净资产'), findsOneWidget);
        expect(find.text('负债'), findsOneWidget);
        expect(find.text('已归档'), findsOneWidget);
        expect(find.text('余额校准'), findsOneWidget);
        expect(find.textContaining('每月 5 日还款'), findsOneWidget);
        expect(find.text('总负债 ¥200.00', findRichText: true), findsOneWidget);

        // 账户编辑：信用卡 → 负债默认
        await tester.tap(find.text('添加'));
        await _settle(tester);
        expect(find.text('添加账户'), findsOneWidget);
        await tester.tap(find.text('信用卡').last);
        await tester.pump();
        expect(find.text('期初欠款'), findsOneWidget);
        expect(find.text('每月还款日（可选）'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, '新信用卡');
        await tester.enterText(find.byType(TextField).at(1), '1500');
        // 弹层底部固定了主操作栏，先将表单滚到底部再点选「月末」
        await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -300));
        await _settle(tester);
        await tester.tap(find.text('月末'));
        await tester.pump();
        expect(find.text('清除'), findsOneWidget);
        await tester.tap(find.text('保存'));
        await _settle(tester);
        expect(find.text('账户已添加'), findsOneWidget);
        final added = store.data.accounts.last;
        expect(added.kind, AccountKind.credit);
        expect(added.nature, AccountNature.liability);
        expect(added.initialBalance, -150000);
        expect(added.dueDay, 31);

        // 编辑账户：归档 → 确认
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(find.text('新信用卡'), 200, scrollable: scrollable);
        await tester.tap(find.text('新信用卡'));
        await _settle(tester);
        await tester.tap(find.text('归档账户'));
        await _settle(tester);
        expect(find.text('归档「新信用卡」？'), findsOneWidget);
        await tester.tap(find.text('归档').last);
        await _settle(tester);
        expect(find.widgetWithText(AppTag, '已归档'), findsNWidgets(2));
        expect(store.data.accounts.last.archived, isTrue);

        // 恢复 / 删除账户（无账单）→ 确认
        await tester.tap(find.text('新信用卡'));
        await _settle(tester);
        await tester.tap(find.text('恢复账户'));
        await _settle(tester);
        expect(find.text('已恢复'), findsOneWidget);
        await tester.tap(find.text('新信用卡'));
        await _settle(tester);
        await tester.tap(find.text('删除账户'));
        await _settle(tester);
        expect(find.text('删除账户「新信用卡」？'), findsOneWidget);
        await tester.tap(find.text('删除').last);
        await _settle(tester);
        expect(find.text('账户已删除'), findsOneWidget);
        expect(store.data.accounts.where((a) => a.name == '新信用卡'), isEmpty);

        // 余额校准（在账户卡片底部）：a-cash 账面为 -¥3,500（透支），打开时保留透支方向所以差额为 0
        await tester.scrollUntilVisible(find.text('余额校准'), 200, scrollable: scrollable);
        await tester.tap(find.text('余额校准'));
        await _settle(tester);
        expect(find.text('保存校准'), findsOneWidget);
        expect(find.text('账面余额'), findsOneWidget);
        expect(find.text('余额一致，保存后不会产生记录'), findsOneWidget);
        await tester.tap(find.widgetWithText(AppChip, '余额'));
        await tester.pump();
        expect(find.textContaining('将生成一笔 调增'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, '123.45');
        await tester.pump();
        expect(find.text('¥123.45'), findsOneWidget);
        await tester.tap(find.text('保存校准'));
        await _settle(tester);
        expect(find.text('已按真实余额校准'), findsOneWidget);
        expect(store.data.transactions.first.type, TxType.adjust);
        expect(store.data.transactions.first.amount, 362345);

        // 分类管理 → 新建
        await tester.scrollUntilVisible(find.text('支出分类'), 200, scrollable: scrollable);
        await tester.tap(find.text('支出分类'));
        await _settle(tester);
        expect(find.text('分类管理'), findsOneWidget);
        await tester.ensureVisible(find.text('新建'));
        await _settle(tester);
        await tester.tap(find.text('新建'));
        await _settle(tester);
        expect(find.text('新建分类'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('咖啡'));
        await tester.enterText(find.byType(TextField).first, '早餐');
        await tester.tap(find.text('保存'));
        await _settle(tester);
        expect(find.text('分类已添加'), findsOneWidget);
        expect(store.data.categories.last.name, '早餐');
        expect(store.data.categories.last.icon, 'coffee');
        expect(store.data.categories.last.type, MoneyType.expense);

        // 归档分类 / 删除分类
        await tester.ensureVisible(find.text('早餐'));
        await _settle(tester);
        await tester.tap(find.text('早餐'));
        await _settle(tester);
        await tester.tap(find.text('归档分类'));
        await _settle(tester);
        expect(find.text('已归档分类'), findsOneWidget);
        expect(find.text('恢复分类'), findsOneWidget);
        await tester.tap(find.text('删除分类'));
        await _settle(tester);
        expect(find.text('删除分类「早餐」？'), findsOneWidget);
        await tester.tap(find.text('删除').last);
        await _settle(tester);
        expect(find.text('分类已删除'), findsOneWidget);
        expect(store.data.categories.where((c) => c.name == '早餐'), isEmpty);
        await tester.tap(find.byTooltip('关闭'));
        await _settle(tester);

        // 提醒开关 / 外观
        await tester.scrollUntilVisible(find.text('今天还能花多少'), 200, scrollable: scrollable);
        final before = store.data.settings.budgetReminder;
        await tester.tap(find.bySemanticsLabel('今天还能花多少').last);
        await tester.pump();
        expect(store.data.settings.budgetReminder, !before);
        await tester.scrollUntilVisible(find.text('深色'), 200, scrollable: scrollable);
        await tester.tap(find.text('深色'));
        await tester.pump();
        expect(store.data.settings.theme, ThemeModeSetting.dark);

        // 数据导出
        await tester.scrollUntilVisible(find.text('导出 CSV（全部）'), 200, scrollable: scrollable);
        await tester.tap(find.text('导出 CSV（全部）'));
        await _settle(tester);
        expect(find.text('CSV 已导出'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('导出本月 CSV'), 200, scrollable: scrollable);
        await tester.tap(find.text('导出本月 CSV'));
        await _settle(tester);
        await tester.scrollUntilVisible(find.text('备份为 JSON'), 200, scrollable: scrollable);
        await tester.tap(find.text('备份为 JSON'));
        await _settle(tester);
        expect(fileIo.saved.length, 3);
        expect(fileIo.saved[0], startsWith('记账本-全部-'));
        expect(fileIo.saved[1], startsWith('记账本-${currentMonth()}.csv'));
        expect(fileIo.saved[2], startsWith('记账本备份-'));
        expect(find.text('备份文件已生成'), findsOneWidget);

        // 从备份恢复
        fileIo.backup = toBackup(_seed());
        await tester.scrollUntilVisible(find.text('从备份恢复'), 200, scrollable: scrollable);
        await tester.tap(find.text('从备份恢复'));
        await _settle(tester);
        expect(find.text('用备份覆盖当前数据？'), findsOneWidget);
        expect(find.textContaining('备份包含 3 笔账单、6 个账户、18 个分类'), findsOneWidget);
        await tester.tap(find.text('恢复'));
        await _settle(tester);
        expect(find.text('备份已恢复'), findsOneWidget);
        expect(store.data.transactions.length, 3);
        expect(store.data.budgets.length, 3);

        // 清空（取消）
        await tester.scrollUntilVisible(find.text('清空所有账单'), 200, scrollable: scrollable);
        await tester.tap(find.text('清空所有账单'));
        await _settle(tester);
        expect(find.text('清空所有账单？'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await _settle(tester);
        expect(find.text('清空所有账单？'), findsNothing);

        // 恢复默认数据
        await tester.scrollUntilVisible(find.text('恢复默认数据'), 200, scrollable: scrollable);
        await tester.tap(find.text('恢复默认数据'));
        await _settle(tester);
        await tester.tap(find.text('恢复默认').last);
        await _settle(tester);
        expect(find.text('已恢复默认数据'), findsOneWidget);
        expect(store.data.transactions, isEmpty);
        expect(store.data.budgets, isEmpty);

        // 关于
        await tester.scrollUntilVisible(find.text('本地数据保护'), 200, scrollable: scrollable);
        expect(find.text('版本 $appVersion · 无需登录，无广告'), findsOneWidget);
        await _drain(tester);
      });
    }

    testWidgets('删除有账单的账户被拒绝', (tester) async {
      final (store, _) = await _pump(tester, SettingsPage(onOpenAchievements: () {}));
      await tester.tap(find.text('现金'));
      await _settle(tester);
      await tester.tap(find.text('删除账户'));
      await _settle(tester);
      expect(find.text('该账户已有账单，只能归档'), findsOneWidget);
      expect(store.data.accounts.where((a) => a.id == 'a-cash'), isNotEmpty);
      await _drain(tester);
    });
  });

  group('模板 / 成就', () {
    testWidgets('模板管理：列表与删除确认', (tester) async {
      final (store, _) = await _pump(
        tester,
        Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => showTemplatesSheet(context),
            child: const Text('打开模板'),
          ),
        ),
      );
      await tester.tap(find.text('打开模板'));
      await _settle(tester);
      expect(find.text('快捷记账模板'), findsOneWidget);
      expect(find.text('午饭'), findsOneWidget);
      expect(find.text('−¥25.00'), findsOneWidget);
      expect(find.text('餐饮 · 现金 · 公司楼下'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('删除模板'));
      await _settle(tester);
      expect(find.text('删除模板「午饭」？'), findsOneWidget);
      await tester.tap(find.text('删除').last);
      await _settle(tester);
      expect(find.text('模板已删除'), findsOneWidget);
      expect(find.text('还没有模板'), findsOneWidget);
      expect(store.data.templates, isEmpty);
      await _drain(tester);
    });

    testWidgets('成就弹层与庆祝对话框', (tester) async {
      await _pump(
        tester,
        Builder(
          builder: (BuildContext context) => Column(
            children: [
              TextButton(onPressed: () => showAchievementsSheet(context), child: const Text('打开成就')),
              TextButton(
                onPressed: () => showBadgeCelebrationDialog(context, buildBadges(StoreScope.of(context).data)),
                child: const Text('打开庆祝'),
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.text('打开成就'));
      await _settle(tester);
      expect(find.text('我的成就'), findsOneWidget);
      expect(find.text('连续记账'), findsOneWidget);
      expect(find.text('最长连续'), findsOneWidget);
      expect(find.text('累计天数'), findsOneWidget);
      expect(find.text('第一笔'), findsOneWidget);
      expect(find.text('熟能生巧'), findsOneWidget);
      expect(find.text('已解锁 6 / 15', findRichText: true), findsOneWidget);
      expect(find.text('40%'), findsOneWidget);
      expect(find.text('成就一旦解锁就会保留，断签或余额变化都不会收回。'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await _settle(tester);
      expect(find.text('我的成就'), findsNothing);
      await tester.tap(find.text('打开庆祝'));
      await _settle(tester);
      expect(find.text('成就解锁'), findsOneWidget);
      expect(find.text('收下这份成就'), findsOneWidget);
      expect(find.text('每一次记录，都在让生活更清晰。'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.tap(find.text('收下这份成就'));
      await _settle(tester);
      expect(find.text('成就解锁'), findsNothing);
    });
  });
}
