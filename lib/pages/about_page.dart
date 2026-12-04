import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/version.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common_ui.dart';

/// 外部链接打开回调签名（便于测试环境注入桩实现）。
typedef ExternalUrlLauncher = Future<bool> Function(Uri uri);

/// 「关于」详情页：展示作者 GitHub 名片、开源仓库链接与当前应用版本信息。
class AboutPage extends StatelessWidget {
  const AboutPage({
    super.key,
    this.onOpenUrl,
  });

  /// 可选外部链接打开器；未传入时使用 `url_launcher` 打开外部浏览器。
  final ExternalUrlLauncher? onOpenUrl;

  static const String appName = '记账本';
  static const String githubName = '大鹏';
  static const String githubUsername = 'KongValley';
  static const String githubAvatarAsset = 'assets/images/github_avatar.jpg';
  static const String githubBio = "console.log('Hello World!');";
  static const String githubLocation = 'Ningbo, Zhejiang, China';
  static const int githubPublicRepos = 64;
  static const String githubProfileUrl = 'https://github.com/KongValley';
  static const String repoUrl = 'https://github.com/KongValley/jizhang-flutter';

  /// 构造带轻微滑入渐现转场的路由，供各入口统一跳转至「关于」页。
  static Route<void> route({ExternalUrlLauncher? onOpenUrl}) {
    return PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 240),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) => AboutPage(onOpenUrl: onOpenUrl),
      transitionsBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.05, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  Future<void> _openExternalUrl(
    BuildContext context, {
    required String url,
    required String label,
  }) async {
    final uri = Uri.parse(url);
    var launched = false;
    try {
      launched = onOpenUrl != null
          ? await onOpenUrl!(uri)
          : await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }

    if (launched || !context.mounted) return;

    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    showAppToast(context, '无法直接打开$label，已复制链接：$url');
  }

  Future<void> _copyLink(
    BuildContext context, {
    required String url,
    required String label,
  }) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    showAppToast(context, '已复制$label：$url');
  }

  KeyEventResult _handleKeyEvent(BuildContext context, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (Tooltip.dismissAllToolTips()) {
      return KeyEventResult.handled;
    }
    Navigator.of(context).maybePop();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isWide = MediaQuery.sizeOf(context).width >= 640;

    return FocusScope(
      autofocus: true,
      onKeyEvent: (_, event) => _handleKeyEvent(context, event),
      child: ColoredBox(
        color: isWide ? colors.bgOuter : colors.bg,
        child: Center(
          child: Container(
            constraints: const BoxConstraints(
              maxWidth: AppTheme.contentMaxWidth,
            ),
            decoration: BoxDecoration(
              color: colors.bg,
              boxShadow: isWide
                  ? <BoxShadow>[
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: colors.isDark ? 0.45 : 0.14,
                        ),
                        blurRadius: 48,
                        spreadRadius: -16,
                      ),
                    ]
                  : null,
            ),
            child: Scaffold(
              backgroundColor: colors.bg,
              appBar: AppBar(
                backgroundColor: colors.bg,
                foregroundColor: colors.text,
                elevation: 0,
                scrolledUnderElevation: 0,
                surfaceTintColor: Colors.transparent,
                leading: IconButton(
                  tooltip: '返回',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: AppIcon('left', size: 20, color: colors.text),
                ),
                title: Text(
                  '关于',
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              body: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  28 + MediaQuery.paddingOf(context).bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _AnimatedEntrance(
                      child: _ProfileCard(
                        onOpenProfile: () => _openExternalUrl(
                          context,
                          url: githubProfileUrl,
                          label: 'GitHub 主页',
                        ),
                        onCopyProfile: () => _copyLink(
                          context,
                          url: githubProfileUrl,
                          label: 'GitHub 链接',
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _AnimatedEntrance(
                      delay: const Duration(milliseconds: 60),
                      child: _LinksCard(
                        onOpenProfile: () => _openExternalUrl(
                          context,
                          url: githubProfileUrl,
                          label: 'GitHub 主页',
                        ),
                        onCopyProfile: () => _copyLink(
                          context,
                          url: githubProfileUrl,
                          label: 'GitHub 链接',
                        ),
                        onOpenRepo: () => _openExternalUrl(
                          context,
                          url: repoUrl,
                          label: '项目仓库',
                        ),
                        onCopyRepo: () => _copyLink(
                          context,
                          url: repoUrl,
                          label: '仓库链接',
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const _AnimatedEntrance(
                      delay: Duration(milliseconds: 120),
                      child: _AppInfoCard(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.onOpenProfile,
    required this.onCopyProfile,
  });

  final VoidCallback onOpenProfile;
  final VoidCallback onCopyProfile;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: <Widget>[
          _BouncyPress(
            pressedScale: 0.94,
            child: GestureDetector(
              onTap: onOpenProfile,
              child: Container(
                width: 82,
                height: 82,
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(
                  gradient: AppGradients.primary,
                  shape: BoxShape.circle,
                ),
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    shape: BoxShape.circle,
                  ),
                  child: ClipOval(
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        Container(
                          color: colors.primarySoft,
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.person_rounded,
                            size: 32,
                            color: colors.primary,
                          ),
                        ),
                        Image.asset(
                          AboutPage.githubAvatarAsset,
                          key: const Key('img_github_avatar'),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          frameBuilder: (
                            context,
                            child,
                            frame,
                            wasSynchronouslyLoaded,
                          ) {
                            if (wasSynchronouslyLoaded) return child;
                            return AnimatedOpacity(
                              opacity: frame == null ? 0.0 : 1.0,
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              child: child,
                            );
                          },
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                AboutPage.githubName,
                style: TextStyle(
                  color: colors.text,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.primarySoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '@${AboutPage.githubUsername}',
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.line),
            ),
            child: Text(
              AboutPage.githubBio,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'monospace',
                fontFamilyFallback: const <String>['Consolas', 'Courier New'],
                color: colors.text,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: <Widget>[
              _ProfileMetaChip(
                icon: Icons.location_on_outlined,
                label: AboutPage.githubLocation,
              ),
              _ProfileMetaChip(
                icon: Icons.folder_copy_outlined,
                label: '${AboutPage.githubPublicRepos} 个公开仓库',
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              Expanded(
                child: AppButton(
                  key: const Key('btn_open_github_profile'),
                  variant: AppButtonVariant.primary,
                  block: true,
                  onPressed: onOpenProfile,
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.open_in_new_rounded, size: 17),
                        SizedBox(width: 6),
                        Text('访问 GitHub 主页'),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              AppButton(
                key: const Key('btn_copy_github_profile'),
                variant: AppButtonVariant.soft,
                onPressed: onCopyProfile,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.copy_rounded, size: 16),
                    SizedBox(width: 6),
                    Text('复制'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LinksCard extends StatelessWidget {
  const _LinksCard({
    required this.onOpenProfile,
    required this.onCopyProfile,
    required this.onOpenRepo,
    required this.onCopyRepo,
  });

  final VoidCallback onOpenProfile;
  final VoidCallback onCopyProfile;
  final VoidCallback onOpenRepo;
  final VoidCallback onCopyRepo;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'GitHub 相关链接',
            style: TextStyle(
              color: colors.text,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          _LinkItemTile(
            key: const Key('tile_github_profile'),
            icon: Icons.person_outline_rounded,
            title: '个人 GitHub 主页',
            subtitle: AboutPage.githubProfileUrl,
            copyButtonKey: const Key('btn_copy_github_profile_tile'),
            onOpen: onOpenProfile,
            onCopy: onCopyProfile,
          ),
          Divider(height: 10, color: colors.line),
          _LinkItemTile(
            key: const Key('tile_repo'),
            icon: Icons.source_outlined,
            title: '本项目仓库 · jizhang-flutter',
            subtitle: AboutPage.repoUrl,
            copyButtonKey: const Key('btn_copy_repo'),
            onOpen: onOpenRepo,
            onCopy: onCopyRepo,
          ),
        ],
      ),
    );
  }
}

class _AppInfoCard extends StatelessWidget {
  const _AppInfoCard();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const versionTag = 'v$appVersion';

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: AppIcon('receipt', size: 20, color: colors.primary),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      AboutPage.appName,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '当前版本 $versionTag',
                      style: TextStyle(color: colors.text2, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.primarySoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  versionTag,
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '基于 Flutter 开发的极简个人记账应用，支持 Windows 桌面端与 Android 移动端本地持久化记账，并提供可选 Turso 私有云端同步。',
            style: TextStyle(
              color: colors.text2,
              fontSize: 12.5,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 10),
          const Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              _TechBadge(label: 'Flutter'),
              _TechBadge(label: 'Turso Sync'),
              _TechBadge(label: 'Windows'),
              _TechBadge(label: 'Android'),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfileMetaChip extends StatelessWidget {
  const _ProfileMetaChip({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: colors.primary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.text2,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkItemTile extends StatelessWidget {
  const _LinkItemTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onOpen,
    required this.onCopy,
    this.copyButtonKey,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onOpen;
  final VoidCallback onCopy;
  final Key? copyButtonKey;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return _BouncyPress(
      pressedScale: 0.985,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: colors.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 20, color: colors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.primary, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: copyButtonKey,
                tooltip: '复制$title',
                visualDensity: VisualDensity.compact,
                onPressed: onCopy,
                icon: Icon(
                  Icons.copy_rounded,
                  size: 18,
                  color: colors.text2,
                ),
              ),
              Icon(Icons.open_in_new_rounded, size: 17, color: colors.text3),
            ],
          ),
        ),
      ),
    );
  }
}

class _TechBadge extends StatelessWidget {
  const _TechBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: colors.primarySoft,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: colors.primary,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _AnimatedEntrance extends StatefulWidget {
  const _AnimatedEntrance({
    required this.child,
    this.delay = Duration.zero,
  });

  final Widget child;
  final Duration delay;

  @override
  State<_AnimatedEntrance> createState() => _AnimatedEntranceState();
}

class _AnimatedEntranceState extends State<_AnimatedEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _opacity = curved;
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(curved);

    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      _delayTimer = Timer(widget.delay, () {
        if (mounted) {
          _controller.forward();
        }
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: _slide,
        child: widget.child,
      ),
    );
  }
}

class _BouncyPress extends StatefulWidget {
  const _BouncyPress({
    required this.child,
    this.pressedScale = 0.97,
  });

  final Widget child;
  final double pressedScale;

  @override
  State<_BouncyPress> createState() => _BouncyPressState();
}

class _BouncyPressState extends State<_BouncyPress> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
