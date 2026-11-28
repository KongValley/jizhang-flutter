import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/core/insights.dart';
import 'package:jizhang_app/core/models.dart';
import 'package:jizhang_app/core/storage.dart';
import 'package:jizhang_app/core/store.dart';

void main() {
  group('insights', () {
    test('连续记账天数计算（今天未记时从昨天往前数）', () {
      final txs = [
        const LedgerTransaction(
          id: 't1',
          type: TxType.expense,
          amount: 1000,
          categoryId: 'c-food',
          accountId: 'a-cash',
          note: '',
          date: '2026-03-09',
          createdAt: 1,
          updatedAt: 1,
        ),
        const LedgerTransaction(
          id: 't2',
          type: TxType.expense,
          amount: 1000,
          categoryId: 'c-food',
          accountId: 'a-cash',
          note: '',
          date: '2026-03-08',
          createdAt: 1,
          updatedAt: 1,
        ),
      ];
      final streak = recordStreak(txs, today: '2026-03-10');
      expect(streak.current, 2);
      expect(streak.best, 2);
      expect(streak.totalDays, 2);
    });

    test('成就共 15 枚且已解锁后不因断签收回', () {
      final base = seedData();
      final withSeen = base.copyWith(
        settings: base.settings.copyWith(seenBadges: ['streak-7']),
      );
      final badges = buildBadges(withSeen, today: '2026-03-10');
      expect(badges, hasLength(15));
      expect(badges.firstWhere((b) => b.id == 'streak-7').unlocked, isTrue);
    });

    test('buildRecap 无记录返回 null，有记录生成情绪化文案', () {
      final base = seedData();
      expect(buildRecap(base, '2026-03'), isNull);
      final withTx = base.copyWith(
        transactions: const [
          LedgerTransaction(
            id: 't1',
            type: TxType.income,
            amount: 500000,
            categoryId: 'i-salary',
            accountId: 'a-bank',
            note: '发薪',
            date: '2026-03-05',
            createdAt: 1,
            updatedAt: 1,
          ),
          LedgerTransaction(
            id: 't2',
            type: TxType.expense,
            amount: 100000,
            categoryId: 'c-food',
            accountId: 'a-wechat',
            note: '聚餐',
            date: '2026-03-06',
            createdAt: 2,
            updatedAt: 2,
          ),
        ],
        budgets: const [
          Budget(id: 'b1', month: '2026-03', categoryId: 'all', amount: 200000),
        ],
      );
      final recap = buildRecap(withTx, '2026-03');
      expect(recap, isNotNull);
      expect(recap!.title, '稳稳的一个月');
      expect(recap.budget?.kept, isTrue);
    });
  });

  group('AppStore 关键安全与周期幂等', () {
    test('数据损坏时进入只读保护且绝不回写覆盖原始数据', () {
      final adapter = InMemoryStorageAdapter();
      const corruptRaw = '{ broken json';
      adapter.store[storageKey] = corruptRaw;

      final store = AppStore(
        adapter: adapter,
        debounceDuration: const Duration(milliseconds: 10),
      );
      expect(store.corrupted, isTrue);
      store.addTransaction(
        type: TxType.expense,
        amount: 100,
        categoryId: 'c-food',
        accountId: 'a-cash',
        note: '尝试写入',
        date: '2026-03-10',
      );
      expect(store.flushSave(), isFalse);
      expect(adapter.store[storageKey], corruptRaw);
      expect(adapter.store['$storageKey.corrupt'], corruptRaw);

      // 恢复备份后解除只读保护
      store.replaceData(seedData());
      expect(store.corrupted, isFalse);
      expect(store.flushSave(), isTrue);
      expect(adapter.store[storageKey], isNot(corruptRaw));
      store.dispose();
    });

    test('两条相同参数的自动周期规则按 sourceRuleId+date 幂等，不互相吞掉', () {
      final adapter = InMemoryStorageAdapter();
      final d = seedData().copyWith(
        recurring: const [
          RecurringRule(
            id: 'r1',
            name: '视频会员A',
            type: MoneyType.expense,
            amount: 2500,
            categoryId: 'c-fun',
            accountId: 'a-wechat',
            note: '会员',
            rule: RecurrenceRule.monthly,
            interval: 1,
            nextDate: '2026-03-01',
            anchorDay: 1,
            auto: true,
            enabled: true,
            createdAt: 1,
          ),
          RecurringRule(
            id: 'r2',
            name: '视频会员B',
            type: MoneyType.expense,
            amount: 2500,
            categoryId: 'c-fun',
            accountId: 'a-wechat',
            note: '会员',
            rule: RecurrenceRule.monthly,
            interval: 1,
            nextDate: '2026-03-01',
            anchorDay: 1,
            auto: true,
            enabled: true,
            createdAt: 2,
          ),
        ],
      );
      saveData(adapter, d);

      final store = AppStore(
        adapter: adapter,
        todayProvider: () => '2026-03-05',
      );
      expect(store.data.transactions, hasLength(2));
      expect(
        store.data.transactions.map((t) => t.sourceRuleId).toSet(),
        {'r1', 'r2'},
      );
      store.dispose();
    });
  });
}
