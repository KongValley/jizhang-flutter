import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'storage.dart';

/// 本地文件存储实现（支持 Windows / Android，采用临时文件原子替换降低断电损坏风险）
class FileStorageAdapter implements StorageAdapter {
  FileStorageAdapter(this.directory);

  final Directory directory;

  static Future<FileStorageAdapter> create() async {
    final dir = await getApplicationSupportDirectory();
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return FileStorageAdapter(dir);
  }

  File _fileFor(String key) {
    final safeName = key.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return File('${directory.path}${Platform.pathSeparator}$safeName');
  }

  @override
  String? readRaw(String key) {
    var file = _fileFor(key);
    final bak = _fileFor('$key.bak');
    if (!file.existsSync()) {
      if (bak.existsSync()) {
        // 若上次替换期间意外中断，尝试从 .bak 恢复读取
        file = bak;
      } else {
        return null;
      }
    }
    final List<int> bytes;
    try {
      bytes = file.readAsBytesSync();
    } catch (_) {
      throw const DataCorruptedException('<io-error>');
    }
    if (bytes.isEmpty) {
      throw const DataCorruptedException('<empty-file>');
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      // 文件存在但包含损坏的 UTF-8 字节（例如异常断电截断）：先按原始字节备份，再进入只读保护
      try {
        _fileFor('$key.corrupt').writeAsBytesSync(bytes, flush: true);
      } catch (_) {}
      throw const DataCorruptedException('<invalid-utf8>');
    }
  }

  @override
  bool writeRaw(String key, String value) {
    final target = _fileFor(key);
    final tmp = File(
      '${target.path}.tmp.${pid}_${DateTime.now().microsecondsSinceEpoch}',
    );
    final bak = _fileFor('$key.bak');
    try {
      if (!directory.existsSync()) {
        directory.createSync(recursive: true);
      }
      tmp.writeAsStringSync(value, encoding: utf8, flush: true);
      if (target.existsSync()) {
        // 优先直接原子重命名；若被文件系统拒绝再走 .bak 保护性换名，绝不原地截断主文件
        try {
          tmp.renameSync(target.path);
        } catch (_) {
          if (bak.existsSync()) {
            try {
              bak.deleteSync();
            } catch (_) {}
          }
          target.renameSync(bak.path);
          try {
            tmp.renameSync(target.path);
          } catch (_) {
            if (!target.existsSync() && bak.existsSync()) {
              try {
                bak.renameSync(target.path);
              } catch (_) {}
            }
            rethrow;
          }
          if (bak.existsSync()) {
            try {
              bak.deleteSync();
            } catch (_) {}
          }
        }
      } else {
        tmp.renameSync(target.path);
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      if (tmp.existsSync()) {
        try {
          tmp.deleteSync();
        } catch (_) {}
      }
    }
  }
}
