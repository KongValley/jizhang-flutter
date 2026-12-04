import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/core/file_io.dart';
import 'package:jizhang_app/core/storage.dart';
import 'package:jizhang_app/core/store.dart';
import 'package:jizhang_app/core/version.dart';
import 'package:jizhang_app/pages/about_page.dart';
import 'package:jizhang_app/pages/settings_page.dart';
import 'package:jizhang_app/theme/app_theme.dart';

class _NoopFileIo implements FileIo {
  @override
  Future<bool> saveTextFile({
    required String fileName,
    required String content,
    required String mimeType,
    String? dialogTitle,
  }) async => true;

  @override
  Future<String?> pickJsonText({String? dialogTitle}) async => null;
}

void main() {
  group('AboutPage', () {
    testWidgets('SettingsPage 关于入口可跳转至 AboutPage 并通过 Esc 返回', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = AppStore(
        adapter: InMemoryStorageAdapter(),
        debounceDuration: const Duration(milliseconds: 10),
      );
      addTearDown(store.dispose);

      await tester.pumpWidget(
        StoreScope(
          store: store,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SettingsPage(
                onOpenAchievements: () {},
                fileIo: _NoopFileIo(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('btn_open_about')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('btn_open_about')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('img_github_avatar')), findsOneWidget);
      expect(find.text('大鹏'), findsOneWidget);
      expect(find.text('@KongValley'), findsOneWidget);
      expect(find.text("console.log('Hello World!');"), findsOneWidget);
      expect(find.text('Ningbo, Zhejiang, China'), findsOneWidget);
      expect(find.text('64 个公开仓库'), findsOneWidget);
      expect(find.text('https://github.com/KongValley'), findsWidgets);
      expect(
        find.text('https://github.com/KongValley/jizhang-flutter'),
        findsOneWidget,
      );
      expect(find.text('当前版本 v$appVersion'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(AboutPage), findsNothing);
      expect(find.byKey(const Key('btn_open_about')), findsOneWidget);
    });

    testWidgets('外链跳转、失败降级复制剪贴板与复制按钮交互正常', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<dynamic, dynamic>?;
              copiedText = args?['text'] as String?;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      Uri? launchedUri;
      var shouldLaunchSucceed = true;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AboutPage(
            onOpenUrl: (uri) async {
              launchedUri = uri;
              return shouldLaunchSucceed;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 直接打开 GitHub 主页成功
      await tester.tap(find.byKey(const Key('btn_open_github_profile')));
      await tester.pumpAndSettle();
      expect(launchedUri.toString(), 'https://github.com/KongValley');
      expect(copiedText, isNull);

      // 2. 打开失败时降级复制并提示
      shouldLaunchSucceed = false;
      await tester.tap(find.byKey(const Key('btn_open_github_profile')));
      await tester.pump();
      expect(copiedText, 'https://github.com/KongValley');
      expect(
        find.text('无法直接打开GitHub 主页，已复制链接：https://github.com/KongValley'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 3));

      // 3. 复制按钮与仓库条目点击
      copiedText = null;
      await tester.tap(find.byKey(const Key('btn_copy_repo')));
      await tester.pump();
      expect(copiedText, 'https://github.com/KongValley/jizhang-flutter');
      await tester.pump(const Duration(seconds: 3));

      shouldLaunchSucceed = true;
      await tester.tap(find.byKey(const Key('tile_repo')));
      await tester.pumpAndSettle();
      expect(
        launchedUri.toString(),
        'https://github.com/KongValley/jizhang-flutter',
      );
    });

    testWidgets('在窄屏、高分安全区与桌面深色模式下均无布局溢出', (tester) async {
      final scenarios = <({Size size, double dpr, EdgeInsets padding, ThemeData theme})>[
        (
          size: const Size(320, 640),
          dpr: 1.0,
          padding: EdgeInsets.zero,
          theme: AppTheme.light(),
        ),
        (
          size: const Size(1280, 2772),
          dpr: 3.0,
          padding: const EdgeInsets.only(top: 44, bottom: 24),
          theme: AppTheme.dark(),
        ),
        (
          size: const Size(1280, 800),
          dpr: 1.0,
          padding: EdgeInsets.zero,
          theme: AppTheme.dark(),
        ),
      ];

      for (final s in scenarios) {
        tester.view.physicalSize = s.size;
        tester.view.devicePixelRatio = s.dpr;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: s.size / s.dpr,
              devicePixelRatio: s.dpr,
              padding: s.padding,
            ),
            child: MaterialApp(
              theme: s.theme,
              home: const AboutPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      tester.view.reset();
    });
  });
}
