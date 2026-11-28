import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// 跨平台文件导入/导出封装（Windows / Android SAF 均走 file_picker v13 静态 API）
abstract interface class FileIo {
  Future<bool> saveTextFile({
    required String fileName,
    required String content,
    required String mimeType,
    String? dialogTitle,
  });

  Future<String?> pickJsonText({String? dialogTitle});
}

class NativeFileIo implements FileIo {
  const NativeFileIo();

  static const WindowsOptions _windowsOptions = WindowsOptions(
    lockParentWindow: true,
  );

  @override
  Future<bool> saveTextFile({
    required String fileName,
    required String content,
    required String mimeType,
    String? dialogTitle,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: mimeType,
      dialogTitle: dialogTitle,
      windowsOptions: _windowsOptions,
    );
    return uri != null;
  }

  @override
  Future<String?> pickJsonText({String? dialogTitle}) async {
    // Android SAF 环境下部分应用保存的 .json MIME 为 application/octet-stream 或 text/plain，
    // 使用 FileType.custom(['json']) 会被系统文件选择器灰选；在 Android 上放开类型、交由后续 JSON 校验。
    final bool useAny = Platform.isAndroid;
    final picked = await FilePicker.pickFile(
      dialogTitle: dialogTitle ?? '选择备份 JSON 文件',
      type: useAny ? FileType.any : FileType.custom,
      allowedExtensions: useAny ? null : const ['json'],
      windowsOptions: _windowsOptions,
    );
    if (picked == null) return null;
    final bytes = await picked.readAsBytes();
    final text = utf8.decode(bytes);
    // 兼容 Windows 记事本等编辑器带 UTF-8 BOM 保存的备份文件
    return text.startsWith('\uFEFF') ? text.substring(1) : text;
  }
}
