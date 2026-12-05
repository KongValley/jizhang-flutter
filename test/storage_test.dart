import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/core/file_storage.dart';
import 'package:jizhang_app/core/models.dart';
import 'package:jizhang_app/core/storage.dart';
import 'package:jizhang_app/core/utils.dart';

void main() {
  group('seedData', () {
    test('版本号正确且字段齐全', () {
      final d = seedData();
      expect(d.version, dataVersion);
      expect(d.transactions, isEmpty);
      expect(d.categories, isNotEmpty);
      expect(d.accounts, isNotEmpty);
      expect(d.settings.theme, ThemeModeSetting.auto);
      expect(d.settings.seenBadges, isEmpty);
    });

    test('每次返回独立副本（避免共享引用被改坏）', () {
      final a = seedData();
      final b = seedData();
      a.categories[0] = a.categories[0].copyWith(name: '被修改');
      expect(b.categories[0].name, isNot('被修改'));
    });
  });

  group('normalizeData', () {
    test('非对象输入抛错', () {
      expect(() => normalizeData(null), throwsFormatException);
      expect(() => normalizeData([]), throwsFormatException);
      expect(() => normalizeData('字符串'), throwsFormatException);
    });

    test('缺少关键字段时抛错', () {
      expect(() => normalizeData({'foo': 1}), throwsFormatException);
    });

    test('丢弃非法账单但保留合法账单', () {
      final d = normalizeData({
        'version': 4,
        'transactions': [
          {
            'type': 'expense',
            'amount': 1000,
            'categoryId': 'c1',
            'accountId': 'a1',
            'date': '2026-03-01',
          },
          {
            'type': 'expense',
            'amount': -5,
            'categoryId': 'c1',
            'accountId': 'a1',
            'date': '2026-03-01',
          },
          {
            'type': 'expense',
            'amount': 1000,
            'categoryId': 'c1',
            'accountId': 'a1',
            'date': '不是日期',
          },
          {'type': 'expense', 'amount': 1000, 'date': '2026-03-01'},
          'garbage',
        ],
        'accounts': [
          {'id': 'a1', 'name': '现金', 'kind': 'cash'},
        ],
        'categories': [
          {'id': 'c1', 'name': '餐饮', 'icon': 'food'},
        ],
      });
      expect(d.transactions, hasLength(1));
    });

    test('余额调整允许负数但不允许 0', () {
      final d = normalizeData({
        'version': 4,
        'accounts': [
          {'id': 'a1', 'name': '现金', 'kind': 'cash'},
        ],
        'categories': [
          {'id': 'c1', 'name': '餐饮', 'icon': 'food'},
        ],
        'transactions': [
          {
            'type': 'adjust',
            'amount': -500,
            'categoryId': '',
            'accountId': 'a1',
            'date': '2026-03-01',
          },
          {
            'type': 'adjust',
            'amount': 0,
            'categoryId': '',
            'accountId': 'a1',
            'date': '2026-03-01',
          },
        ],
      });
      expect(d.transactions, hasLength(1));
      expect(d.transactions[0].amount, -500);
    });

    test('旧 emoji 分类图标会迁移成 SVG 图标名', () {
      final d = normalizeData({
        'version': 1,
        'categories': [
          {'id': 'c1', 'name': '餐饮', 'emoji': '🍜'},
        ],
        'accounts': [
          {'id': 'a1', 'name': '现金', 'kind': 'cash'},
        ],
      });
      expect(d.categories[0].icon, 'food');
    });

    test('信用卡默认是负债账户', () {
      final d = normalizeData({
        'version': 4,
        'accounts': [
          {'id': 'a1', 'name': '信用卡', 'kind': 'credit'},
        ],
      });
      expect(d.accounts[0].nature, AccountNature.liability);
    });

    test('负债账户保留合法的每月还款日，资产账户与非法值被忽略', () {
      final d = normalizeData({
        'version': 4,
        'accounts': [
          {
            'id': 'a1',
            'name': '招行',
            'kind': 'credit',
            'nature': 'liability',
            'dueDay': 15,
          },
          {
            'id': 'a2',
            'name': '花呗',
            'kind': 'other',
            'nature': 'liability',
            'dueDay': 35,
          },
          {
            'id': 'a3',
            'name': '白条',
            'kind': 'other',
            'nature': 'liability',
            'dueDay': 0,
          },
          {
            'id': 'a4',
            'name': '现金',
            'kind': 'cash',
            'nature': 'asset',
            'dueDay': 10,
          },
        ],
      });
      expect(d.accounts.firstWhere((a) => a.id == 'a1').dueDay, 15);
      expect(d.accounts.firstWhere((a) => a.id == 'a2').dueDay, isNull);
      expect(d.accounts.firstWhere((a) => a.id == 'a3').dueDay, isNull);
      expect(d.accounts.firstWhere((a) => a.id == 'a4').dueDay, isNull);
    });

    test('周期账单缺少 anchorDay 时按 nextDate 补齐', () {
      final d = normalizeData({
        'version': 4,
        'accounts': [
          {'id': 'a1', 'name': '现金', 'kind': 'cash'},
        ],
        'categories': [
          {'id': 'c1', 'name': '居家', 'icon': 'home'},
        ],
        'recurring': [
          {
            'id': 'r1',
            'name': '房租',
            'type': 'expense',
            'amount': 300000,
            'categoryId': 'c1',
            'accountId': 'a1',
            'rule': 'monthly',
            'interval': 1,
            'nextDate': '2026-01-31',
          },
        ],
      });
      expect(d.recurring[0].anchorDay, 31);
    });

    test('孤儿待确认项（规则已不存在）会被清掉', () {
      final d = normalizeData({
        'version': 4,
        'accounts': [
          {'id': 'a1', 'name': '现金', 'kind': 'cash'},
        ],
        'categories': [
          {'id': 'c1', 'name': '居家', 'icon': 'home'},
        ],
        'recurring': [],
        'recurringDues': [
          {'id': 'd1', 'ruleId': 'ghost', 'date': '2026-01-01'},
        ],
      });
      expect(d.recurringDues, isEmpty);
    });

    test('孤儿还款计划（账户已不存在）会被清掉', () {
      final d = normalizeData({
        'version': 4,
        'accounts': [
          {'id': 'a1', 'name': '现金', 'kind': 'cash'},
        ],
        'debts': [
          {
            'accountId': 'ghost',
            'principal': 100,
            'monthlyPayment': 10,
            'apr': 0,
          },
        ],
      });
      expect(d.debts, isEmpty);
    });

    test('categories / accounts 为空时回退到种子数据', () {
      final d = normalizeData({
        'version': 4,
        'categories': [],
        'accounts': [],
      });
      expect(d.categories, isNotEmpty);
      expect(d.accounts, isNotEmpty);
    });
  });

  group('loadData / saveData 损坏保护', () {
    test('没有数据时返回种子数据', () {
      final adapter = InMemoryStorageAdapter();
      expect(loadData(adapter).version, dataVersion);
    });

    test('正常数据能完整往返', () {
      final adapter = InMemoryStorageAdapter();
      final d = seedData().copyWith(
        transactions: [
          LedgerTransaction(
            id: 't1',
            type: TxType.expense,
            amount: 500,
            categoryId: 'c-food',
            accountId: 'a-cash',
            note: '测试',
            date: '2026-03-01',
            createdAt: 1,
            updatedAt: 1,
          ),
        ],
      );
      expect(saveData(adapter, d), isTrue);
      expect(loadData(adapter).transactions, hasLength(1));
    });

    test('数据损坏时抛 DataCorruptedException 并备份原文，绝不覆盖原始数据', () {
      final adapter = InMemoryStorageAdapter();
      const raw = '{ 这不是合法 JSON';
      adapter.store[storageKey] = raw;
      expect(() => loadData(adapter), throwsA(isA<DataCorruptedException>()));
      expect(adapter.store['$storageKey.corrupt'], raw);
      expect(adapter.store[storageKey], raw);
    });

    test('写入失败时返回 false 而不是抛错', () {
      final adapter = InMemoryStorageAdapter(failWrites: true);
      expect(saveData(adapter, seedData()), isFalse);
    });
  });

  group('toCsv / toBackup', () {
    AppData buildSample() {
      final d = seedData();
      return d.copyWith(
        transactions: [
          LedgerTransaction(
            id: 't1',
            type: TxType.transfer,
            amount: 5000,
            categoryId: '',
            accountId: d.accounts[0].id,
            toAccountId: d.accounts[1].id,
            note: '转出',
            date: '2026-03-01',
            createdAt: 1,
            updatedAt: 1,
          ),
          LedgerTransaction(
            id: 't2',
            type: TxType.adjust,
            amount: -300,
            categoryId: '',
            accountId: d.accounts[0].id,
            note: '调减',
            date: '2026-03-02',
            createdAt: 2,
            updatedAt: 2,
          ),
          LedgerTransaction(
            id: 't3',
            type: TxType.expense,
            amount: 1200,
            categoryId: d.categories[0].id,
            accountId: d.accounts[0].id,
            note: '含,逗号',
            date: '2026-03-03',
            createdAt: 3,
            updatedAt: 3,
          ),
        ],
      );
    }

    test('带 UTF-8 BOM、标注转账/余额调整、转义逗号、按月筛选', () {
      final csv = toCsv(buildSample());
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, contains('转账'));
      expect(csv, contains('不计收支'));
      expect(csv, contains('余额调整'));
      expect(csv, contains('"含,逗号"'));
      expect(csv, contains('12.00'));

      final filtered = toCsv(buildSample(), month: '2026-04');
      expect(filtered.split('\r\n'), hasLength(1));
    });

    test('toBackup 输出与旧版 v4 JSON 完全互通', () {
      final d = buildSample();
      final jsonStr = toBackup(d);
      final parsed = jsonDecode(jsonStr) as Map<String, dynamic>;
      expect(parsed['version'], dataVersion);
      final restored = normalizeData(parsed);
      expect(restored.transactions, hasLength(3));
      expect(restored.transactions[0].toAccountId, d.accounts[1].id);
    });

    test('toCsv 转义公式注入前缀但保留数值列纯数字', () {
      final d = seedData();
      final unsafe = d.copyWith(
        transactions: [
          LedgerTransaction(
            id: 'f1',
            type: TxType.expense,
            amount: 1200,
            categoryId: d.categories[0].id,
            accountId: d.accounts[0].id,
            note: '=CMD|calc',
            date: '2026-03-01',
            createdAt: 1,
            updatedAt: 1,
          ),
          LedgerTransaction(
            id: 'f2',
            type: TxType.adjust,
            amount: -300,
            categoryId: '',
            accountId: d.accounts[0].id,
            note: '+100',
            date: '2026-03-02',
            createdAt: 2,
            updatedAt: 2,
          ),
        ],
      );
      final csv = toCsv(unsafe);
      expect(csv, contains("'=CMD|calc"));
      expect(csv, contains("'+100"));
      // 金额列保持纯数值（不被加前导单引号）
      expect(csv, contains(',-3.00,'));
    });
  });

  group('金额四舍五入与边界校验', () {
    test('formatMoney / signedYuan 在微小负数下不会出现 -0.00，整数元四舍五入准确', () {
      expect(formatMoney(-0.4), '0.00');
      expect(signedYuan(-0.4), '¥0.00');
      expect(formatMoney(149, decimals: 0), '1');
      expect(formatMoney(150, decimals: 0), '2');
      expect(formatMoney(-150, decimals: 0), '-2');
      expect(signedYuan(-2550, decimals: 0), '-¥26');
      expect(signedYuan(-40, decimals: 0), '¥0');
      expect(signedYuan(-50, decimals: 0), '-¥1');
      expect(signedSmartYuan(-2550), '-¥25.50');
      expect(signedSmartYuan(-150000), '-¥1,500');
      expect(signedSmartYuan(150000), '¥1,500');
    });

    test('normalizeData 拒绝缺少转入账户或转出等于转入的转账记录，并钳制超大金额', () {
      final validAcc = seedData().accounts[0].id;
      final normalized = normalizeData({
        'version': dataVersion,
        'transactions': [
          {
            'id': 'bad-no-to',
            'type': 'transfer',
            'amount': 100,
            'categoryId': '',
            'accountId': validAcc,
            'date': '2026-03-01',
            'createdAt': 1,
            'updatedAt': 1,
          },
          {
            'id': 'bad-self',
            'type': 'transfer',
            'amount': 100,
            'categoryId': '',
            'accountId': validAcc,
            'toAccountId': validAcc,
            'date': '2026-03-01',
            'createdAt': 2,
            'updatedAt': 2,
          },
          {
            'id': 'huge-ok',
            'type': 'expense',
            'amount': 1e30,
            'categoryId': 'c-food',
            'accountId': validAcc,
            'date': '2026-03-01',
            'createdAt': 3,
            'updatedAt': 3,
          },
        ],
        'categories': const [],
        'accounts': const [],
        'budgets': const [],
      });
      expect(normalized.transactions, hasLength(1));
      expect(normalized.transactions.single.id, 'huge-ok');
      expect(normalized.transactions.single.amount, maxSafeCents);
    });

    test('FileStorageAdapter 原子写入无残留 .tmp、主文件丢失时可从 .bak 恢复，0 字节触发损坏异常', () async {
      final dir = await Directory.systemTemp.createTemp('jizhang_fs_test_');
      try {
        final adapter = FileStorageAdapter(dir);
        final d1 = seedData().copyWith(
          transactions: [
            LedgerTransaction(
              id: 't1',
              type: TxType.expense,
              amount: 100,
              categoryId: 'c-food',
              accountId: 'a-cash',
              note: '第一版',
              date: '2026-03-01',
              createdAt: 1,
              updatedAt: 1,
            ),
          ],
        );
        final d2 = d1.copyWith(
          transactions: [
            d1.transactions.first.copyWith(note: '第二版'),
          ],
        );
        expect(saveData(adapter, d1), isTrue);
        expect(saveData(adapter, d2), isTrue);

        final mainFile = File('${dir.path}${Platform.pathSeparator}$storageKey');
        final bakFile = File('${mainFile.path}.bak');
        expect(mainFile.existsSync(), isTrue);
        expect(mainFile.readAsStringSync(), contains('第二版'));
        expect(
          dir.listSync().where((e) => e.path.contains('.tmp')),
          isEmpty,
        );

        // 模拟换名中断（主文件缺失但保留有 .bak）：应自动从 .bak 恢复读取
        mainFile.deleteSync();
        bakFile.writeAsStringSync(toBackup(d1), flush: true);
        expect(loadData(adapter).transactions.single.note, '第一版');

        // 0 字节主文件必须触发损坏保护，不误当作全新空账本
        mainFile.writeAsStringSync('');
        expect(
          () => loadData(adapter),
          throwsA(
            isA<DataCorruptedException>().having(
              (e) => e.raw,
              'raw',
              '<empty-file>',
            ),
          ),
        );
      } finally {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
    });
  });
}
