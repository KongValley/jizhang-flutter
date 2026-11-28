import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jizhang_app/theme/app_theme.dart';
import 'package:jizhang_app/widgets/common_ui.dart';

void main() {
  testWidgets('showAppSheet 渲染标题、内容与无障碍标签并支持关闭', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                ElevatedButton(
                  onPressed: () => showAppSheet<void>(
                    context: context,
                    title: '测试弹层',
                    builder: (_) => const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('弹层正文'),
                    ),
                  ),
                  child: const Text('打开有标题弹层'),
                ),
                ElevatedButton(
                  onPressed: () => showAppSheet<void>(
                    context: context,
                    hideClose: true,
                    semanticsLabel: '记一笔',
                    builder: (_) => const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('无标题内容'),
                    ),
                  ),
                  child: const Text('打开无标题弹层'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开有标题弹层'));
    await tester.pumpAndSettle();
    expect(find.text('测试弹层'), findsOneWidget);
    expect(find.text('弹层正文'), findsOneWidget);
    expect(find.bySemanticsLabel('测试弹层'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('弹层正文'), findsNothing);

    await tester.tap(find.text('打开无标题弹层'));
    await tester.pumpAndSettle();
    expect(find.text('无标题内容'), findsOneWidget);
    expect(find.bySemanticsLabel('记一笔'), findsOneWidget);
  });

  testWidgets('showAppConfirm 返回确认与取消结果', (tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showAppConfirm(
                  context,
                  title: '删除账单？',
                  message: '删除后无法恢复',
                  confirmText: '删除',
                  danger: true,
                );
              },
              child: const Text('触发确认'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('触发确认'));
    await tester.pumpAndSettle();
    expect(find.text('删除账单？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isFalse);

    await tester.tap(find.text('触发确认'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
