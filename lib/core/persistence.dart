import 'dart:async';

import 'models.dart';

/// 写入本地存储的防抖间隔（毫秒）
const Duration saveDebounceDuration = Duration(milliseconds: 400);

/// 账本写入本地存储的节流器：
/// 连续改动合并成一次写盘，并在应用切后台/退出时强制落盘，保证不丢数据。
class DebouncedSaver {
  DebouncedSaver({
    required this._write,
    this._delay = saveDebounceDuration,
    this._onResult,
  });

  final bool Function(AppData data) _write;
  final Duration _delay;
  final void Function(bool ok)? _onResult;

  Timer? _timer;
  AppData? _latest;
  bool _dirty = false;
  bool? _lastWriteOk;

  bool get isDirty => _dirty;
  bool? get lastWriteOk => _lastWriteOk;

  void _clearTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _writeNow() {
    final payload = _latest;
    if (payload == null) return;
    _dirty = false;
    _lastWriteOk = _write(payload);
    _onResult?.call(_lastWriteOk!);
  }

  void schedule(AppData data) {
    _latest = data;
    _dirty = true;
    _clearTimer();
    _timer = Timer(_delay, () {
      _timer = null;
      if (!_dirty) return;
      _writeNow();
    });
  }

  /// 立即落盘；返回本次是否实际执行了写入
  bool flush() {
    _clearTimer();
    if (!_dirty) return false;
    _writeNow();
    return true;
  }

  /// 放弃待写入内容
  void cancel() {
    _clearTimer();
    _dirty = false;
    _latest = null;
  }

  void dispose() {
    flush();
    _clearTimer();
  }
}
