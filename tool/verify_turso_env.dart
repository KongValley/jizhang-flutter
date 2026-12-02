import 'dart:convert';
import 'dart:io';

import 'package:jizhang_app/core/storage.dart';
import 'package:jizhang_app/core/turso_client.dart';
import 'package:jizhang_app/core/turso_env.dart';

/// 本地 `.env` 与 Turso 云端连通性快速自检脚本：
/// 运行方式：`dart run tool/verify_turso_env.dart`
Future<void> main() async {
  stdout.writeln('=== 记账本 Turso .env 连通性检查 ===');
  final env = await TursoEnvLoader.load();
  final rawUrl = env.hasDatabaseUrl
      ? env.databaseUrl
      : defaultTursoDatabaseUrl;

  stdout.writeln('配置来源: ${env.sourceDescription ?? '未检测到 .env / 环境变量'}');
  stdout.writeln('数据库 URL: $rawUrl');
  stdout.writeln('Auth Token: ${env.maskedToken}');
  if (env.autoSync != null) {
    stdout.writeln('自动同步开关: ${env.autoSync}');
  }

  if (!env.hasToken) {
    stderr.writeln(
      '\n[未就绪] 未读取到 TURSO_AUTH_TOKEN。请打开项目根目录 .env 文件，'
      '在 TURSO_AUTH_TOKEN= 后填入你在 Turso 控制台生成的 Read & Write Token 后重试。',
    );
    exitCode = 2;
    return;
  }

  final String normalizedUrl;
  try {
    normalizedUrl = normalizeTursoBaseUrl(rawUrl);
  } on FormatException catch (e) {
    stderr.writeln('\n[错误] 数据库地址格式无效：${e.message}');
    exitCode = 1;
    return;
  }

  final client = TursoClient(
    databaseUrl: normalizedUrl,
    authToken: env.authToken,
  );

  stdout.writeln('\n正在验证 HTTPS / Hrana 接口连通性与读写权限...');
  try {
    await client.ensureSchema();
    final snapshot = await client.fetchSnapshot();
    stdout.writeln('[通过] Turso 连接正常，表结构已就绪。');
    if (snapshot == null) {
      stdout.writeln('云端快照: 暂无数据（首次在 App 内打开同步会自动初始化上传）。');
    } else {
      final data = normalizeData(jsonDecode(snapshot.payloadRaw));
      final updatedAt = DateTime.fromMillisecondsSinceEpoch(
        snapshot.updatedAt,
      ).toLocal();
      stdout.writeln(
        '云端快照: v${snapshot.rev} · 更新设备 ${snapshot.deviceId} · '
        '流水 ${data.transactions.length} 条 · 账户 ${data.accounts.length} 个 · '
        '更新时间 $updatedAt',
      );
    }
  } on TursoException catch (e) {
    stderr.writeln('\n[失败] ${e.message}');
    exitCode = 1;
  } catch (e) {
    stderr.writeln('\n[异常] 连接失败：$e');
    exitCode = 1;
  }
}
