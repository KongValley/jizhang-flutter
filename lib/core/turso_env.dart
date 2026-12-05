import 'dart:io';

import 'utils.dart';

/// 预置默认 Turso 数据库地址（不含密钥）。
const String defaultTursoDatabaseUrl =
    'libsql://jizhang-kongvalley.aws-ap-northeast-1.turso.io';

/// 从本地 `.env`、进程环境变量或 `--dart-define-from-file` 读取的 Turso 同步配置。
class TursoEnvConfig {
  const TursoEnvConfig({
    this.databaseUrl = '',
    this.authToken = '',
    this.autoSync,
    this.sourceDescription,
  });

  const TursoEnvConfig.empty()
    : databaseUrl = '',
      authToken = '',
      autoSync = null,
      sourceDescription = null;

  final String databaseUrl;
  final String authToken;
  final bool? autoSync;
  final String? sourceDescription;

  bool get hasToken => authToken.trim().isNotEmpty;
  bool get hasDatabaseUrl => databaseUrl.trim().isNotEmpty;

  /// 将敏感 Token 脱敏为便于日志输出的前后缀形式。
  String get maskedToken {
    final trimmed = authToken.trim();
    if (trimmed.isEmpty) return '(未设置)';
    if (trimmed.length <= 4) return '***';
    if (trimmed.length <= 10) return '${trimmed.substring(0, 2)}***';
    return '${trimmed.substring(0, 6)}...${trimmed.substring(trimmed.length - 4)}';
  }
}

/// 解析标准 `.env` 文本为键值对（支持 `#` 注释、`export ` 前缀、单双引号及 BOM）。
Map<String, String> parseDotEnvContent(String content) {
  final normalized = stripUtf8Bom(content);
  final result = <String, String>{};
  for (final rawLine in normalized.split(RegExp(r'\r?\n'))) {
    var line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('export ') || line.startsWith('export\t')) {
      line = line.substring(6).trimLeft();
    }
    final eqIndex = line.indexOf('=');
    if (eqIndex <= 0) continue;
    final key = line.substring(0, eqIndex).trim();
    if (key.isEmpty) continue;
    final rawValue = line.substring(eqIndex + 1);
    result[key] = _parseDotEnvValue(rawValue);
  }
  return result;
}

String _parseDotEnvValue(String rawValue) {
  final trimmed = rawValue.trim();
  if (trimmed.isEmpty) return '';
  final first = trimmed[0];
  if (first == '"' || first == "'") {
    final buffer = StringBuffer();
    var escaped = false;
    for (var i = 1; i < trimmed.length; i++) {
      final ch = trimmed[i];
      if (first == '"' && !escaped && ch == r'\') {
        escaped = true;
        continue;
      }
      if (!escaped && ch == first) {
        return buffer.toString();
      }
      if (escaped) {
        buffer.write(ch == 'n' ? '\n' : ch);
        escaped = false;
      } else {
        buffer.write(ch);
      }
    }
    return buffer.toString();
  }
  // 仅去除未加引号值中由空白分隔的行内 # 注释，保留 URL/Token 中的合法字符。
  final commentMatch = RegExp(r'\s#').firstMatch(trimmed);
  final withoutComment = commentMatch == null
      ? trimmed
      : trimmed.substring(0, commentMatch.start);
  return withoutComment.trim();
}

/// 按“编译时 dart-define > 进程环境变量 > `.env.local` > `.env`”顺序读取配置。
class TursoEnvLoader {
  const TursoEnvLoader._();

  static const String _compileDatabaseUrl = String.fromEnvironment(
    'TURSO_DATABASE_URL',
  );
  static const String _compileAuthToken = String.fromEnvironment(
    'TURSO_AUTH_TOKEN',
  );
  static const String _compileAutoSync = String.fromEnvironment(
    'TURSO_AUTO_SYNC',
  );

  static Future<TursoEnvConfig> load({
    List<Directory>? searchDirectories,
    Map<String, String>? processEnvironment,
    bool includeDartDefines = true,
  }) async {
    final sources = <({String label, Map<String, String> values})>[
      if (includeDartDefines)
        (
          label: 'dart-define',
          values: {
            if (_compileDatabaseUrl.trim().isNotEmpty)
              'TURSO_DATABASE_URL': _compileDatabaseUrl.trim(),
            if (_compileAuthToken.trim().isNotEmpty)
              'TURSO_AUTH_TOKEN': _compileAuthToken.trim(),
            if (_compileAutoSync.trim().isNotEmpty)
              'TURSO_AUTO_SYNC': _compileAutoSync.trim(),
          },
        ),
      (
        label: '环境变量',
        values: processEnvironment ?? Platform.environment,
      ),
    ];

    final dirs = _resolveSearchDirectories(searchDirectories);
    for (final fileName in const ['.env.local', '.env']) {
      for (final dir in dirs) {
        final file = File('${dir.path}${Platform.pathSeparator}$fileName');
        try {
          if (!await file.exists()) continue;
          final text = await file.readAsString();
          final parsed = parseDotEnvContent(text);
          if (parsed.isNotEmpty) {
            sources.add((label: file.path, values: parsed));
            break;
          }
        } catch (_) {
          // 忽略不可读或沙盒目录中的环境文件。
        }
      }
    }

    return resolveFromSources(sources);
  }

  /// 从显式传入的多个环境文件按优先级解析（主要供测试与诊断脚本使用）。
  static Future<TursoEnvConfig> loadFromFiles(
    List<File> files, {
    Map<String, String> overrides = const {},
  }) async {
    final sources = <({String label, Map<String, String> values})>[
      if (overrides.isNotEmpty) (label: 'overrides', values: overrides),
    ];
    for (final file in files) {
      if (!await file.exists()) continue;
      final parsed = parseDotEnvContent(await file.readAsString());
      if (parsed.isNotEmpty) {
        sources.add((label: file.path, values: parsed));
      }
    }
    return resolveFromSources(sources);
  }

  /// 按优先级合并多个键值源，空字符串不会覆盖低优先级源的非空值。
  static TursoEnvConfig resolveFromSources(
    List<({String label, Map<String, String> values})> sources,
  ) {
    final urlEntry = _pickNonEmpty(sources, 'TURSO_DATABASE_URL');
    final tokenEntry = _pickNonEmpty(sources, 'TURSO_AUTH_TOKEN');
    final autoSyncEntry = _pickNonEmpty(sources, 'TURSO_AUTO_SYNC');

    return TursoEnvConfig(
      databaseUrl: urlEntry?.value ?? '',
      authToken: tokenEntry?.value ?? '',
      autoSync: _parseOptionalBool(autoSyncEntry?.value),
      sourceDescription: tokenEntry?.label ?? urlEntry?.label,
    );
  }

  static ({String label, String value})? _pickNonEmpty(
    List<({String label, Map<String, String> values})> sources,
    String key,
  ) {
    for (final source in sources) {
      final raw = source.values[key];
      if (raw != null && raw.trim().isNotEmpty) {
        return (label: source.label, value: raw.trim());
      }
    }
    return null;
  }

  static bool? _parseOptionalBool(String? raw) {
    if (raw == null) return null;
    switch (raw.toLowerCase()) {
      case '1':
      case 'true':
      case 'yes':
      case 'on':
        return true;
      case '0':
      case 'false':
      case 'no':
      case 'off':
        return false;
      default:
        return null;
    }
  }

  static List<Directory> _resolveSearchDirectories(
    List<Directory>? explicit,
  ) {
    final candidates = explicit ??
        <Directory>[
          Directory.current,
          File(Platform.resolvedExecutable).parent,
        ];
    final seen = <String>{};
    final result = <Directory>[];
    for (final dir in candidates) {
      final abs = dir.absolute.path;
      final key = Platform.isWindows ? abs.toLowerCase() : abs;
      if (seen.add(key)) {
        result.add(dir);
      }
    }
    return result;
  }
}
