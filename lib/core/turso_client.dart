import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 将 `libsql://`、`turso://`、裸域名或 `https://` 规范化为标准 Turso HTTPS 基地址（仅本地环回允许 http）。
String normalizeTursoBaseUrl(String raw) {
  var value = raw.trim();
  if (value.isEmpty) {
    throw const FormatException('请输入 Turso 数据库地址');
  }
  final lower = value.toLowerCase();
  if (lower.startsWith('libsql://')) {
    value = 'https://${value.substring('libsql://'.length)}';
  } else if (lower.startsWith('turso://')) {
    value = 'https://${value.substring('turso://'.length)}';
  } else if (!value.contains('://')) {
    value = 'https://$value';
  }
  final uri = Uri.tryParse(value);
  if (uri == null || uri.host.isEmpty) {
    throw const FormatException('Turso 数据库地址格式无效');
  }
  final hostLower = uri.host.toLowerCase();
  final isLoopback =
      hostLower == 'localhost' || hostLower == '127.0.0.1' || hostLower == '::1';
  if (uri.scheme == 'https' || (uri.scheme == 'http' && isLoopback)) {
    final cleanPath = uri.path.replaceAll(RegExp(r'/+$'), '');
    final clean = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: cleanPath,
    );
    return clean.toString();
  }
  if (uri.scheme == 'http') {
    throw const FormatException('为保护密钥与账本数据，仅支持 HTTPS 地址');
  }
  throw const FormatException('Turso 数据库地址格式无效');
}

/// 远端快照记录
class TursoRemoteSnapshot {
  const TursoRemoteSnapshot({
    required this.rev,
    required this.updatedAt,
    required this.deviceId,
    required this.payloadRaw,
  });

  final int rev;
  final int updatedAt;
  final String deviceId;
  final String payloadRaw;
}

class TursoException implements Exception {
  const TursoException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class TursoHttpResponse {
  const TursoHttpResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

/// 抽象 HTTP 传输层（生产环境走 dart:io HttpClient，测试可注入桩实现）
abstract interface class TursoHttpTransport {
  Future<TursoHttpResponse> postJson({
    required Uri url,
    required Map<String, String> headers,
    required String body,
    Duration timeout,
  });
}

class DartHttpTursoTransport implements TursoHttpTransport {
  const DartHttpTursoTransport();

  @override
  Future<TursoHttpResponse> postJson({
    required Uri url,
    required Map<String, String> headers,
    required String body,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.postUrl(url).timeout(timeout);
      headers.forEach(request.headers.set);
      final encoded = utf8.encode(body);
      request.contentLength = encoded.length;
      request.add(encoded);
      final response = await request.close().timeout(timeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      return TursoHttpResponse(statusCode: response.statusCode, body: text);
    } on FormatException {
      throw const TursoException('云端返回了无法解析的响应内容');
    } on TimeoutException {
      throw const TursoException('连接云端超时，请检查网络后重试');
    } on HandshakeException {
      throw const TursoException('TLS 握手失败，请检查系统时间或网络环境');
    } on SocketException {
      throw const TursoException('无法连接到 Turso 云端，当前改动已保存在本地');
    } finally {
      client.close(force: true);
    }
  }
}

class _SqlStatement {
  const _SqlStatement(this.sql, [this.args = const []]);

  final String sql;
  final List<Object?> args;

  Map<String, dynamic> toJson() => {
    'sql': sql,
    if (args.isNotEmpty) 'args': args.map(_encodeArg).toList(),
  };

  static Map<String, dynamic> _encodeArg(Object? arg) {
    if (arg == null) return const {'type': 'null'};
    if (arg is int) return {'type': 'integer', 'value': arg.toString()};
    if (arg is double) return {'type': 'float', 'value': arg};
    return {'type': 'text', 'value': arg.toString()};
  }
}

class _SqlResult {
  const _SqlResult({required this.rows, required this.affectedRowCount});

  final List<List<Object?>> rows;
  final int affectedRowCount;
}

/// 基于 Turso Hrana HTTP v2 (`/v2/pipeline`) 的零依赖轻量客户端
class TursoClient {
  TursoClient({
    required String databaseUrl,
    required this.authToken,
    TursoHttpTransport? transport,
  }) : baseUrl = normalizeTursoBaseUrl(databaseUrl),
       _transport = transport ?? const DartHttpTursoTransport();

  static const String _rowId = 'default';

  final String baseUrl;
  final String authToken;
  final TursoHttpTransport _transport;

  Uri get _pipelineUri => Uri.parse('$baseUrl/v2/pipeline');

  Future<List<_SqlResult>> _execute(List<_SqlStatement> statements) async {
    final token = authToken.trim();
    if (token.isEmpty) {
      throw const TursoException('请先填写 Turso Auth Token');
    }
    final payload = jsonEncode({
      'requests': [
        for (final stmt in statements) {'type': 'execute', 'stmt': stmt.toJson()},
        const {'type': 'close'},
      ],
    });
    final res = await _transport.postJson(
      url: _pipelineUri,
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: payload,
      timeout: const Duration(seconds: 12),
    );

    if (res.statusCode == 401 || res.statusCode == 403) {
      throw TursoException(
        'Auth Token 无效或权限不足，请检查读写 Token',
        statusCode: res.statusCode,
      );
    }
    if (res.statusCode == 404) {
      throw TursoException(
        'Turso 数据库地址不存在，请核对 Database URL',
        statusCode: res.statusCode,
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw TursoException(
        '云端请求失败（HTTP ${res.statusCode}）',
        statusCode: res.statusCode,
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(res.body);
    } catch (_) {
      throw const TursoException('云端返回了无法解析的响应格式');
    }
    if (decoded is! Map || decoded['results'] is! List) {
      throw const TursoException('云端响应缺少结果数据');
    }

    final rawResults = decoded['results'] as List;
    final parsed = <_SqlResult>[];
    for (var i = 0; i < statements.length; i++) {
      if (i >= rawResults.length || rawResults[i] is! Map) {
        throw const TursoException('云端响应结果数量不完整');
      }
      final item = rawResults[i] as Map;
      if (item['type'] == 'error') {
        final errMap = item['error'];
        final msg = errMap is Map && errMap['message'] is String
            ? errMap['message'] as String
            : 'SQL 执行失败';
        throw TursoException('云端执行错误：$msg');
      }
      final response = item['response'];
      final result = response is Map ? response['result'] : null;
      if (result is! Map) {
        parsed.add(const _SqlResult(rows: [], affectedRowCount: 0));
        continue;
      }
      final rawRows = result['rows'] is List ? result['rows'] as List : const [];
      final rows = <List<Object?>>[
        for (final row in rawRows)
          if (row is List) row.map(_decodeCell).toList(),
      ];
      final affected = result['affected_row_count'];
      final affectedInt = affected is num
          ? affected.toInt()
          : int.tryParse('$affected') ?? 0;
      parsed.add(_SqlResult(rows: rows, affectedRowCount: affectedInt));
    }
    return parsed;
  }

  static Object? _decodeCell(Object? cell) {
    if (cell is! Map) return cell;
    final type = cell['type'];
    final value = cell['value'];
    if (type == 'null') return null;
    if (type == 'integer') {
      if (value is int) return value;
      return int.tryParse('$value') ?? 0;
    }
    if (type == 'float') {
      if (value is num) return value.toDouble();
      return double.tryParse('$value') ?? 0.0;
    }
    return value?.toString();
  }

  /// 初始化同步表结构（幂等）并验证连通性
  Future<void> ensureSchema() async {
    await _execute(const [
      _SqlStatement('''
CREATE TABLE IF NOT EXISTS ledger_sync (
  id TEXT PRIMARY KEY,
  rev INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  device_id TEXT NOT NULL,
  payload TEXT NOT NULL
)
'''),
    ]);
  }

  Future<TursoRemoteSnapshot?> fetchSnapshot() async {
    final results = await _execute(const [
      _SqlStatement(
        'SELECT rev, updated_at, device_id, payload FROM ledger_sync WHERE id = ?',
        [_rowId],
      ),
    ]);
    final rows = results.first.rows;
    if (rows.isEmpty) return null;
    final r = rows.first;
    if (r.length < 4) return null;
    final rev = r[0] is int ? r[0] as int : int.tryParse('${r[0]}') ?? 0;
    final updatedAt = r[1] is int ? r[1] as int : int.tryParse('${r[1]}') ?? 0;
    final deviceId = r[2]?.toString() ?? '';
    final payloadRaw = r[3]?.toString() ?? '';
    if (rev <= 0 || payloadRaw.isEmpty) return null;
    return TursoRemoteSnapshot(
      rev: rev,
      updatedAt: updatedAt,
      deviceId: deviceId,
      payloadRaw: payloadRaw,
    );
  }

  /// 首次写入云端快照（rev = 1）；若同时有其他设备抢先写入则返回 false
  Future<bool> insertInitialSnapshot({
    required int updatedAt,
    required String deviceId,
    required String payloadRaw,
  }) async {
    final results = await _execute([
      _SqlStatement(
        'INSERT INTO ledger_sync (id, rev, updated_at, device_id, payload) '
        'VALUES (?, 1, ?, ?, ?) ON CONFLICT(id) DO NOTHING',
        [_rowId, updatedAt, deviceId, payloadRaw],
      ),
    ]);
    return results.first.affectedRowCount == 1;
  }

  /// 乐观锁更新云端快照；仅当云端 rev == expectedRev 时成功，避免静默覆盖他端改动
  Future<bool> compareAndSwapSnapshot({
    required int expectedRev,
    required int nextRev,
    required int updatedAt,
    required String deviceId,
    required String payloadRaw,
  }) async {
    final results = await _execute([
      _SqlStatement(
        'UPDATE ledger_sync SET rev = ?, updated_at = ?, device_id = ?, payload = ? '
        'WHERE id = ? AND rev = ?',
        [nextRev, updatedAt, deviceId, payloadRaw, _rowId, expectedRev],
      ),
    ]);
    return results.first.affectedRowCount == 1;
  }
}
