import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/app.dart';
import 'package:jizhang_app/core/file_io.dart';
import 'package:jizhang_app/core/models.dart';
import 'package:jizhang_app/core/storage.dart';
import 'package:jizhang_app/core/store.dart';
import 'package:jizhang_app/core/utils.dart';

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

void main() {
  testWidgets('完整 App 四标签导航（桌面 1024px 居中单栏 + 移动端 360px）无溢出', (
    tester,
  ) async {
    for (final size in const [Size(1024, 800), Size(360, 760)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      final adapter = InMemoryStorageAdapter();
      final today = todayKey();
      final todayDay = int.parse(today.substring(8, 10));
      final base = seedData();
      saveData(
        adapter,
        base.copyWith(
          accounts: [
            ...base.accounts,
            Account(
              id: 'a-cc',
              name: '招行信用卡',
              kind: AccountKind.credit,
              nature: AccountNature.liability,
              initialBalance: -120000,
              dueDay: todayDay,
            ),
          ],
          transactions: [
            LedgerTransaction(
              id: 't1',
              type: TxType.expense,
              amount: 3500,
              categoryId: 'c-food',
              accountId: 'a-wechat',
              note: '午饭',
              date: today,
              createdAt: 1,
              updatedAt: 1,
            ),
          ],
          settings: base.settings.copyWith(seenBadges: ['first-tx', 'template']),
        ),
      );
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );

      await tester.pumpWidget(
        JizhangApp(store: store, fileIo: _NoopFileIo()),
      );
      await tester.pumpAndSettle();

      // 首页展示账单与今日到期还款提醒条
      expect(find.text('午饭'), findsOneWidget);
      expect(find.textContaining('招行信用卡 今天到期'), findsOneWidget);

      // 点提醒条跳到「统计 → 还款」视图
      await tester.tap(find.textContaining('招行信用卡 今天到期'));
      await tester.pumpAndSettle();
      expect(find.text('还款日历'), findsOneWidget);

      // 切到预算页
      await tester.tap(find.text('预算'));
      await tester.pumpAndSettle();
      expect(find.text('总预算'), findsOneWidget);

      // 切到我的页
      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      expect(find.text('数据在本机'), findsOneWidget);

      // 切回明细页并打开记一笔弹层
      await tester.tap(find.text('明细'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('记一笔'));
      await tester.pumpAndSettle();
      expect(find.text('记一笔支出'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      store.dispose();
    }
    addTearDown(tester.view.reset);
  });

  testWidgets('数据损坏时显示只读保护告警，不覆盖原数据', (tester) async {
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final adapter = InMemoryStorageAdapter();
    adapter.store[storageKey] = '{not valid json';
    final store = AppStore(
      adapter: adapter,
      debounceDuration: const Duration(milliseconds: 10),
    );
    addTearDown(store.dispose);

    await tester.pumpWidget(JizhangApp(store: store, fileIo: _NoopFileIo()));
    await tester.pumpAndSettle();

    expect(find.textContaining('已进入只读保护'), findsOneWidget);
    expect(adapter.store[storageKey], '{not valid json');
    expect(adapter.store['$storageKey.corrupt'], '{not valid json');
  });

  testWidgets('存储写入失败时显示告警横幅', (tester) async {
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final adapter = InMemoryStorageAdapter(failWrites: true);
    final store = AppStore(
      adapter: adapter,
      debounceDuration: const Duration(milliseconds: 10),
    );
    addTearDown(store.dispose);

    await tester.pumpWidget(JizhangApp(store: store, fileIo: _NoopFileIo()));
    await tester.pumpAndSettle();

    store.addTransaction(
      type: TxType.expense,
      amount: 1000,
      categoryId: 'c-food',
      accountId: 'a-cash',
      note: '测试',
      date: todayKey(),
    );
    store.flushSave();
    await tester.pumpAndSettle();
    // 关闭首次记账成就弹窗（如有）
    if (find.text('收下这份成就').evaluate().isNotEmpty) {
      await tester.tap(find.text('收下这份成就'));
      await tester.pumpAndSettle();
    }

    expect(find.textContaining('本地存储写入失败'), findsOneWidget);
  });

  testWidgets('红米 Turbo 4 Pro / K90 Max (1280×2772) 与 HyperOS 安全区布局无溢出', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    // 6.83 英寸 1.5K 屏幕（1280×2772）：覆盖 480dpi(3.0x) 与大号显示 520dpi(3.25x)
    for (final dpr in const [3.0, 3.25]) {
      tester.view.physicalSize = const Size(1280, 2772);
      tester.view.devicePixelRatio = dpr;
      tester.view.padding = FakeViewPadding(top: 42 * dpr, bottom: 24 * dpr);
      tester.view.viewPadding = FakeViewPadding(
        top: 42 * dpr,
        bottom: 24 * dpr,
      );

      final adapter = InMemoryStorageAdapter();
      final today = todayKey();
      final base = seedData();
      saveData(
        adapter,
        base.copyWith(
          transactions: [
            LedgerTransaction(
              id: 't1',
              type: TxType.expense,
              amount: 3500,
              categoryId: 'c-food',
              accountId: 'a-wechat',
              note: '午饭',
              date: today,
              createdAt: 1,
              updatedAt: 1,
            ),
          ],
          templates: [
            QuickTemplate(
              id: 'tpl-1',
              label: '咖啡',
              type: MoneyType.expense,
              amount: 2800,
              categoryId: 'c-food',
              accountId: 'a-wechat',
              note: '拿铁',
              createdAt: 1,
            ),
          ],
          settings: base.settings.copyWith(seenBadges: ['first-tx', 'template']),
        ),
      );
      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );

      await tester.pumpWidget(
        JizhangApp(store: store, fileIo: _NoopFileIo()),
      );
      await tester.pumpAndSettle();

      // 主页切换四个标签与统计三个子视图均无溢出
      await tester.tap(find.text('统计'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('资产负债'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('还款'));
      await tester.pumpAndSettle();
      for (final label in const ['预算', '我的', '明细']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      // 打开记一笔弹层，确认日期栏在 480dpi 与 520dpi 下均完全可见（不被键盘遮挡）
      await tester.tap(find.bySemanticsLabel('记一笔'));
      await tester.pumpAndSettle();
      expect(find.text('记一笔支出'), findsOneWidget);
      final sheet = find.bySemanticsLabel('记一笔');
      final dateRect = tester.getRect(
        find.descendant(of: sheet, matching: find.text('今天')),
      );
      final keypadRect = tester.getRect(
        find.descendant(of: sheet, matching: find.text('1')),
      );
      expect(dateRect.bottom, lessThanOrEqualTo(keypadRect.top));
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      store.dispose();
    }
  });
}
