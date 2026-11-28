import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/core/models.dart';
import 'package:jizhang_app/core/storage.dart';
import 'package:jizhang_app/core/store.dart';
import 'package:jizhang_app/pages/quick_add_sheet.dart';
import 'package:jizhang_app/theme/app_theme.dart';

AppData _seedArchivedData(LedgerTransaction current) {
  return AppData(
    version: 4,
    transactions: [current],
    categories: const [
      LedgerCategory(
        id: 'c-active',
        name: '餐饮',
        icon: 'food',
        color: '#f97316',
        type: MoneyType.expense,
      ),
      LedgerCategory(
        id: 'c-old',
        name: '旧分类',
        icon: 'box',
        color: '#999999',
        type: MoneyType.expense,
        archived: true,
      ),
      LedgerCategory(
        id: 'i-salary',
        name: '工资',
        icon: 'money',
        color: '#10b981',
        type: MoneyType.income,
      ),
    ],
    accounts: const [
      Account(
        id: 'a-active',
        name: '现金',
        kind: AccountKind.cash,
        nature: AccountNature.asset,
        initialBalance: 0,
      ),
      Account(
        id: 'a-old',
        name: '旧账户',
        kind: AccountKind.bank,
        nature: AccountNature.asset,
        initialBalance: 0,
        archived: true,
      ),
    ],
    budgets: const [],
    recurring: const [],
    recurringDues: const [],
    templates: const [],
    debts: const [],
    settings: const AppSettings(
      theme: ThemeModeSetting.light,
      budgetReminder: true,
      overspendAlert: true,
      seenBadges: [],
    ),
    updatedAt: 1,
  );
}

const LedgerTransaction _historicalTx = LedgerTransaction(
  id: 't-old',
  type: TxType.expense,
  amount: 12345,
  categoryId: 'c-old',
  accountId: 'a-old',
  note: '历史账单',
  date: '2026-01-15',
  createdAt: 1,
  updatedAt: 1,
);

void main() {
  testWidgets('编辑历史账单时保留已归档分类与已归档账户，改备注保存不静默覆盖', (tester) async {
    tester.view.physicalSize = const Size(500, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final adapter = InMemoryStorageAdapter();
    saveData(adapter, _seedArchivedData(_historicalTx));
    final store = AppStore(
      adapter: adapter,
      debounceDuration: const Duration(milliseconds: 10),
    );
    addTearDown(store.dispose);

    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () =>
                    showQuickAddSheet(context, draft: _historicalTx),
                child: const Text('打开编辑'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开编辑'));
    await tester.pumpAndSettle();

    expect(find.text('123.45'), findsOneWidget);
    expect(find.text('旧分类（已归档）'), findsOneWidget);
    expect(find.text('旧账户（已归档）'), findsOneWidget);

    // 仅修改备注并保存
    await tester.enterText(find.byType(TextField), '改个备注');
    await tester.pump();
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();
    // 清理 toast 定时
    await tester.pump(const Duration(seconds: 3));

    final updated = store.data.transactions.firstWhere(
      (t) => t.id == _historicalTx.id,
    );
    expect(updated.note, '改个备注');
    expect(updated.categoryId, 'c-old');
    expect(updated.accountId, 'a-old');
    expect(updated.amount, 12345);
  });

  testWidgets('新建支出通过数字键盘输入并保存，且支持快捷解析', (tester) async {
    tester.view.physicalSize = const Size(500, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final adapter = InMemoryStorageAdapter();
    final store = AppStore(
      adapter: adapter,
      debounceDuration: const Duration(milliseconds: 10),
    );
    addTearDown(store.dispose);

    await tester.pumpWidget(
      StoreScope(
        store: store,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showQuickAddSheet(context),
                child: const Text('记一笔'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('记一笔'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '早餐 12.5');
    await tester.tap(find.byTooltip('快速解析'));
    await tester.pump();
    expect(find.text('12.5'), findsOneWidget);

    await tester.tap(find.text('记一笔支出'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    expect(store.data.transactions, hasLength(1));
    expect(store.data.transactions.first.amount, 1250);
    expect(store.data.transactions.first.categoryId, 'c-food');
    expect(store.data.transactions.first.note, '早餐');
  });
}
