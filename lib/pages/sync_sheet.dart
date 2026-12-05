import 'package:flutter/material.dart';

import '../core/turso_client.dart';
import '../core/turso_sync.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common_ui.dart';

String formatSyncTime(int timestampMs) {
  if (timestampMs <= 0) return '从未同步';
  final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs);
  final now = DateTime.now();
  final diff = now.difference(dt);
  if (diff.inSeconds < 45) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '今天 $hh:$mm';
  }
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$m-$d $hh:$mm';
}

Future<void> showTursoSyncSheet(
  BuildContext context, {
  TursoSyncService? syncService,
}) {
  final service = syncService ?? SyncScope.of(context);
  return showAppSheet<void>(
    context: context,
    isTall: true,
    title: 'Turso 云同步',
    subtitle: '私有云端 SQLite 同步 · 数据仅凭你的 Token 读写',
    builder: (sheetCtx) => _TursoSyncForm(service: service),
  );
}

Future<SyncConflictResolution?> showSyncConflictSheet(
  BuildContext context,
  SyncConflictInfo info,
) {
  return showAppSheet<SyncConflictResolution>(
    context: context,
    title: '检测到双端均有修改',
    subtitle: '本地与云端在同一基准版本后分别产生了新改动',
    builder: (sheetCtx) => _ConflictChoiceView(info: info),
  );
}

/// 统一执行一次手动同步：若遇到冲突，弹出冲突处理底部弹层让用户决定合并或覆盖
Future<void> runInteractiveTursoSync(
  BuildContext context,
  TursoSyncService service,
) async {
  final outcome = await service.syncNow();
  if (!context.mounted) return;
  if (outcome.kind == SyncOutcomeKind.conflict && outcome.conflict != null) {
    final choice = await showSyncConflictSheet(context, outcome.conflict!);
    if (choice == null || !context.mounted) return;
    final resolved = await service.syncNow(conflictResolution: choice);
    if (!context.mounted) return;
    showAppToast(
      context,
      resolved.message,
      tone:
          resolved.kind == SyncOutcomeKind.error ||
              resolved.kind == SyncOutcomeKind.corrupted
          ? ToastTone.warn
          : ToastTone.ok,
    );
    return;
  }
  showAppToast(
    context,
    outcome.message,
    tone:
        outcome.kind == SyncOutcomeKind.error ||
            outcome.kind == SyncOutcomeKind.corrupted
        ? ToastTone.warn
        : ToastTone.ok,
  );
}

class _TursoSyncForm extends StatefulWidget {
  const _TursoSyncForm({required this.service});

  final TursoSyncService service;

  @override
  State<_TursoSyncForm> createState() => _TursoSyncFormState();
}

class _TursoSyncFormState extends State<_TursoSyncForm> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _tokenCtrl;
  late bool _autoSync;
  bool _obscureToken = true;
  bool _busy = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final cfg = widget.service.config;
    _urlCtrl = TextEditingController(text: cfg.databaseUrl);
    _tokenCtrl = TextEditingController(text: cfg.authToken);
    _autoSync = cfg.autoSync;
    widget.service.addListener(_onServiceChanged);
  }

  @override
  void didUpdateWidget(covariant _TursoSyncForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      oldWidget.service.removeListener(_onServiceChanged);
      widget.service.addListener(_onServiceChanged);
    }
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.service.removeListener(_onServiceChanged);
    _urlCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAndSync() async {
    if (_busy || widget.service.isSyncing) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final env = widget.service.envConfig;
      final tokenTrimmed = _tokenCtrl.text.trim();
      final matchesEnv =
          env.hasToken &&
          tokenTrimmed == env.authToken.trim() &&
          (!env.hasDatabaseUrl ||
              _urlCtrl.text.trim() == env.databaseUrl.trim());
      await widget.service.saveAndVerifyConfig(
        databaseUrl: _urlCtrl.text,
        authToken: _tokenCtrl.text,
        autoSync: _autoSync,
        tokenSource: matchesEnv ? 'env' : 'manual',
      );
      if (!mounted) return;
      final navigator = Navigator.of(context);
      final outcome = await widget.service.syncNow();
      if (!mounted) return;
      if (outcome.kind == SyncOutcomeKind.conflict &&
          outcome.conflict != null) {
        final choice = await showSyncConflictSheet(context, outcome.conflict!);
        if (choice == null || !mounted) return;
        final resolved = await widget.service.syncNow(
          conflictResolution: choice,
        );
        if (!mounted) return;
        final resolvedBad =
            resolved.kind == SyncOutcomeKind.error ||
            resolved.kind == SyncOutcomeKind.corrupted;
        showAppToast(
          context,
          resolved.message,
          tone: resolvedBad ? ToastTone.warn : ToastTone.ok,
        );
        if (!resolvedBad) {
          navigator.pop();
        } else {
          setState(() => _errorText = resolved.message);
        }
        return;
      }
      if (outcome.kind == SyncOutcomeKind.error ||
          outcome.kind == SyncOutcomeKind.corrupted) {
        setState(() => _errorText = outcome.message);
        return;
      }
      showAppToast(context, outcome.message);
      navigator.pop();
    } on FormatException catch (e) {
      if (mounted) setState(() => _errorText = e.message);
    } on TursoException catch (e) {
      if (mounted) setState(() => _errorText = e.message);
    } catch (_) {
      if (mounted) setState(() => _errorText = '保存或连接云端失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _fillFromEnv() {
    final env = widget.service.envConfig;
    if (!env.hasToken) return;
    setState(() {
      if (env.hasDatabaseUrl) {
        _urlCtrl.text = env.databaseUrl.trim();
      }
      _tokenCtrl.text = env.authToken.trim();
      if (env.autoSync != null) {
        _autoSync = env.autoSync!;
      }
      _errorText = null;
    });
    showAppToast(context, '已从本地 .env 配置填入');
  }

  Future<void> _clearSync() async {
    if (_busy || widget.service.isSyncing) return;
    final ok = await showAppConfirm(
      context,
      title: '停用并清除云同步配置？',
      message: '只会清除本机保存的 Token 与同步记录，本地账单和云端已有数据都不会被删除。',
      confirmText: '清除配置',
      danger: true,
    );
    if (!ok || !mounted || _busy || widget.service.isSyncing) return;
    widget.service.clearConfig();
    showAppToast(context, '已清除 Turso 同步配置');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final cfg = widget.service.config;
    final bool busy = _busy || widget.service.isSyncing;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, 4, 18, 18 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _FieldLabel(text: 'Database URL'),
          const SizedBox(height: 6),
          TextField(
            controller: _urlCtrl,
            enabled: !busy,
            keyboardType: TextInputType.url,
            style: TextStyle(color: colors.text, fontSize: 13.5),
            decoration: const InputDecoration(
              hintText: defaultTursoDatabaseUrl,
            ),
          ),
          const SizedBox(height: 12),
          _FieldLabel(text: 'Auth Token（Read & Write）'),
          const SizedBox(height: 6),
          TextField(
            controller: _tokenCtrl,
            enabled: !busy,
            obscureText: _obscureToken,
            maxLines: 1,
            style: TextStyle(color: colors.text, fontSize: 13.5),
            decoration: InputDecoration(
              hintText: '粘贴在 Turso 控制台生成的数据库 Token',
              suffixIcon: IconButton(
                tooltip: _obscureToken ? '显示 Token' : '隐藏 Token',
                onPressed: () =>
                    setState(() => _obscureToken = !_obscureToken),
                icon: Text(
                  _obscureToken ? '显示' : '隐藏',
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Token 仅保存在本机隔离配置中，导出 JSON 备份时不会包含。',
            style: TextStyle(color: colors.text3, fontSize: 11.5, height: 1.45),
          ),
          if (widget.service.envConfig.hasToken) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colors.primary.withValues(alpha: 0.22),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '检测到本地环境变量/.env（${widget.service.envConfig.maskedToken}）',
                      style: TextStyle(
                        color: colors.text2,
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: busy ? null : _fillFromEnv,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Text(
                        '从 .env 填入',
                        style: TextStyle(
                          color: colors.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '自动同步',
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '记账、编辑后及回到前台时自动同步',
                        style: TextStyle(color: colors.text3, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                AppToggle(
                  value: _autoSync,
                  semanticLabel: '自动同步',
                  onChanged: busy
                      ? null
                      : (v) => setState(() => _autoSync = v),
                ),
              ],
            ),
          ),
          if (cfg.isConfigured) ...[
            const SizedBox(height: 10),
            Text(
              '上次同步：${formatSyncTime(cfg.lastSyncAt)} · 云端版本 v${cfg.lastSyncRev}${cfg.dirty ? ' · 有本地待上传改动' : ''}',
              style: TextStyle(color: colors.text3, fontSize: 11.5),
            ),
          ],
          if (_errorText != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colors.danger.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _errorText!,
                style: TextStyle(
                  color: colors.danger,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            label: busy ? '正在连接并同步...' : '保存并立即同步',
            block: true,
            tall: true,
            onPressed: busy ? null : _saveAndSync,
          ),
          if (cfg.isConfigured) ...[
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: busy ? null : _clearSync,
                child: Text(
                  '清除云同步配置',
                  style: TextStyle(
                    color: colors.danger,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ConflictChoiceView extends StatelessWidget {
  const _ConflictChoiceView({required this.info});

  final SyncConflictInfo info;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '本机当前：${info.localTxCount} 笔账单',
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '云端版本 v${info.remoteSnapshot.rev}：${info.remoteTxCount} 笔账单（更新于 ${formatSyncTime(info.remoteSnapshot.updatedAt)}）',
                  style: TextStyle(color: colors.text2, fontSize: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AppButton(
            label: '智能合并（保留双方新增与修改）',
            block: true,
            tall: true,
            onPressed: () =>
                Navigator.of(context).pop(SyncConflictResolution.smartMerge),
          ),
          const SizedBox(height: 8),
          AppButton(
            label: '使用云端覆盖本机',
            variant: AppButtonVariant.ghost,
            block: true,
            onPressed: () =>
                Navigator.of(context).pop(SyncConflictResolution.keepRemote),
          ),
          const SizedBox(height: 8),
          AppButton(
            label: '使用本机覆盖云端',
            variant: AppButtonVariant.ghost,
            block: true,
            onPressed: () =>
                Navigator.of(context).pop(SyncConflictResolution.keepLocal),
          ),
        ],
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: context.colors.text2,
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// 生成「我的」页云同步状态文案与色调
({String title, String subtitle, Color? accent}) describeSyncState(
  TursoSyncService service,
  AppColors colors,
) {
  final cfg = service.config;
  if (!cfg.isConfigured) {
    return (
      title: 'Turso 云同步',
      subtitle: '未配置 · 点击填入 Auth Token 即可三端同步',
      accent: null,
    );
  }
  switch (service.status) {
    case SyncStatus.syncing:
      return (
        title: 'Turso 云同步',
        subtitle: '正在同步...',
        accent: colors.primary,
      );
    case SyncStatus.conflict:
      return (
        title: 'Turso 云同步（需处理冲突）',
        subtitle: '本地与云端均有改动，点击立即同步进行合并',
        accent: colors.warn,
      );
    case SyncStatus.error:
      return (
        title: 'Turso 云同步（待重试）',
        subtitle: service.lastError ?? '上次同步失败，本地改动已保存',
        accent: colors.danger,
      );
    case SyncStatus.synced:
      return (
        title: 'Turso 云同步',
        subtitle: '已同步（${formatSyncTime(cfg.lastSyncAt)}）· v${cfg.lastSyncRev}',
        accent: colors.income,
      );
    case SyncStatus.idle:
    case SyncStatus.unconfigured:
      return (
        title: 'Turso 云同步',
        subtitle: cfg.dirty
            ? '有本地待上传改动 · 上次 ${formatSyncTime(cfg.lastSyncAt)}'
            : '已启用 · 上次 ${formatSyncTime(cfg.lastSyncAt)}',
        accent: cfg.dirty ? colors.warn : colors.primary,
      );
  }
}

/// 辅助展示云同步行的小徽标
Widget buildSyncTrailingBadge(
  TursoSyncService service,
  AppColors colors,
) {
  final info = describeSyncState(service, colors);
  final String label = switch (service.status) {
    SyncStatus.unconfigured => '未配置',
    SyncStatus.syncing => '同步中',
    SyncStatus.conflict => '有冲突',
    SyncStatus.error => '失败',
    SyncStatus.synced => '已同步',
    SyncStatus.idle => service.config.dirty ? '待上传' : '就绪',
  };
  final Color fg = info.accent ?? colors.text3;
  final Color bg = info.accent != null
      ? info.accent!.withValues(alpha: 0.12)
      : colors.surface2;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: fg,
        fontSize: 11,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// 冲突快速提示横幅（当后台自动同步检测到冲突时在设置行内可一键处理）
class SyncConflictNotice extends StatelessWidget {
  const SyncConflictNotice({super.key, required this.onResolve});

  final VoidCallback onResolve;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      onTap: onResolve,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        color: colors.warn.withValues(alpha: 0.1),
        child: Row(
          children: [
            AppIcon('alert', size: 15, color: colors.warn),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '本地与云端存在并发改动，点此选择合并或覆盖',
                style: TextStyle(
                  color: colors.warn,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            AppIcon('chevron-right', size: 14, color: colors.warn),
          ],
        ),
      ),
    );
  }
}
