import 'package:firetick_mobile/theme/ft_theme.dart';
import 'package:firetick_mobile/theme/tokens.dart';
import 'package:firetick_mobile/widgets/ft_button.dart';
import 'package:firetick_mobile/widgets/ft_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 回归：搜索时顶栏的"标题"换成了 TextField。
///
/// 以前的坑：TextField 直接作为 Row 的非 flex 子节点，会去抢无限宽，
/// 把右侧的「N 条」和「✕」顶出屏幕——看上去位置不对，点也没反应。
Widget _host(Widget child) {
  return MaterialApp(
    home: FtTheme(
      tint: Tint.light,
      child: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(width: 400, child: child),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('自定义标题（搜索框）不会把右侧按钮挤出屏幕，且点得到', (WidgetTester tester) async {
    bool closed = false;

    await tester.pumpWidget(
      _host(
        FtHeader(
          title: 'FireTick',
          titleWidget: const TextField(
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: '搜索标题或备注',
            ),
          ),
          actions: <Widget>[
            const Text('0 条'),
            FtIconButton(
              key: const Key('close'),
              icon: Icons.close,
              tooltip: '退出搜索',
              onTap: () => closed = true,
            ),
          ],
        ),
      ),
    );

    final Rect header = tester.getRect(find.byType(FtHeader));
    final Rect close = tester.getRect(find.byKey(const Key('close')));

    expect(close.left, greaterThan(0), reason: '关闭按钮跑到了屏幕左边');
    expect(
      close.right,
      lessThanOrEqualTo(header.right),
      reason: '关闭按钮被搜索框顶出屏幕了',
    );

    await tester.tap(find.byKey(const Key('close')));
    expect(closed, isTrue, reason: '关闭按钮点不到');
  });

  testWidgets('普通标题时右侧按钮同样在屏内', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(
        FtHeader(
          title: 'FireTick',
          subtitle: '任务清单',
          actions: <Widget>[
            FtIconButton(
              key: const Key('close2'),
              icon: Icons.close,
              tooltip: '退出',
              onTap: () {},
            ),
          ],
        ),
      ),
    );

    final Rect header = tester.getRect(find.byType(FtHeader));
    final Rect close = tester.getRect(find.byKey(const Key('close2')));

    expect(close.right, lessThanOrEqualTo(header.right));
  });
}
