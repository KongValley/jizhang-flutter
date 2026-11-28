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
    final file = _fileFor(key);
    if (!file.existsSync()) return null;
    final List<int> bytes;
    try {
      bytes = file.readAsBytesSync();
    } catch (_) {
      throw const DataCorruptedException('<io-error>');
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
    try {
      if (!directory.existsSync()) {
        directory.createSync(recursive: true);
      }
      final target = _fileFor(key);
      final tmp = File('${target.path}.tmp');
      tmp.writeAsStringSync(value, encoding: utf8, flush: true);
      if (target.existsSync()) {
        // Windows 上 rename 到已存在文件在部分文件系统下需安全替换
        try {
          tmp.renameSync(target.path);
        } catch (_) {
          target.writeAsStringSync(value, encoding: utf8, flush: true);
          if (tmp.existsSync()) {
            try {
              tmp.deleteSync();
            } catch (_) {}
          }
        }
      } else {
        tmp.renameSync(target.path);
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
