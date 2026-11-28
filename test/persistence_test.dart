import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/core/models.dart';
import 'package:jizhang_app/core/persistence.dart';
import 'package:jizhang_app/core/storage.dart';

void main() {
  group('DebouncedSaver', () {
    test('连续改动合并为一次写入且写入最后一次数据', () async {
      final writes = <AppData>[];
      final saver = DebouncedSaver(
        write: (d) {
          writes.add(d);
          return true;
        },
        delay: const Duration(milliseconds: 50),
      );
      final a = seedData().copyWith(version: 1);
      final b = seedData().copyWith(version: 2);
      saver.schedule(a);
      saver.schedule(b);
      expect(saver.isDirty, isTrue);
      expect(writes, isEmpty);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(writes, hasLength(1));
      expect(writes.first.version, 2);
      expect(saver.isDirty, isFalse);
      expect(saver.lastWriteOk, isTrue);
    });

    test('flush 立即落盘且取消定时器避免重复写', () async {
      final writes = <AppData>[];
      final results = <bool>[];
      final saver = DebouncedSaver(
        write: (d) {
          writes.add(d);
          return true;
        },
        delay: const Duration(milliseconds: 50),
        onResult: results.add,
      );
      expect(saver.flush(), isFalse);
      saver.schedule(seedData());
      expect(saver.flush(), isTrue);
      expect(writes, hasLength(1));
      expect(results, [true]);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(writes, hasLength(1));
      expect(saver.flush(), isFalse);
    });

    test('cancel 丢弃待写入内容', () async {
      final writes = <AppData>[];
      final saver = DebouncedSaver(
        write: (d) {
          writes.add(d);
          return true;
        },
        delay: const Duration(milliseconds: 50),
      );
      saver.schedule(seedData());
      saver.cancel();
      expect(saver.isDirty, isFalse);
      expect(saver.flush(), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(writes, isEmpty);
    });

    test('写入失败时回调 false 且记录 lastWriteOk', () async {
      var ok = true;
      final results = <bool>[];
      final saver = DebouncedSaver(
        write: (_) => ok,
        delay: const Duration(milliseconds: 30),
        onResult: results.add,
      );
      saver.schedule(seedData());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(saver.lastWriteOk, isTrue);

      ok = false;
      saver.schedule(seedData());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(saver.lastWriteOk, isFalse);
      expect(results, [true, false]);
    });
  });
}
