import 'package:firetick_mobile/models/task.dart';
import 'package:firetick_mobile/theme/ft_theme.dart';
import 'package:firetick_mobile/theme/tokens.dart';
import 'package:firetick_mobile/widgets/swipe_row.dart';
import 'package:firetick_mobile/widgets/task_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 回归用：行内空白处也必须能左滑/右滑/长按拖起。
///
/// 以前的坑：`FtSwipeRow` 的拖拽层是 `HitTestBehavior.deferToChild`，只有压在
/// 文字、星标、计时按钮这些有 render 对象的子控件上才算命中；点在标题两侧或
/// 行的上下留白处，手势根本进不了竞技场，于是"只能在字上滑"。
Widget _host(Widget child) {
  return MaterialApp(
    home: FtTheme(
      tint: Tint.light,
      child: Scaffold(
        body: Center(
          child: SizedBox(width: 360, child: child),
        ),
      ),
    ),
  );
}

Task _task() => Task(
      id: 't1',
      title: '写周报',
      createdAt: DateTime(2026, 12, 1),
    );

void main() {
  testWidgets('行内空白处左滑也能露出删除，并且点得到', (WidgetTester tester) async {
    bool deleted = false;

    await tester.pumpWidget(
      _host(
        FtSwipeRow(
          onDelete: () => deleted = true,
          child: FtTaskRow(task: _task(), index: 0),
        ),
      ),
    );

    final Rect row = tester.getRect(find.byType(FtTaskRow));
    // 行的上沿留白：任何子控件都不在这里，只有 opaque 的拖拽层能接住
    final Offset blank = Offset(row.right - 120, row.top + 2);

    await tester.dragFrom(blank, const Offset(-140, 0));
    await tester.pumpAndSettle();

    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    expect(deleted, isTrue, reason: '空白处左滑没露出删除，或露出了但点不到');
  });

  testWidgets('行内空白处长按也能拖起（不是只有字上能拖）', (WidgetTester tester) async {
    bool started = false;

    await tester.pumpWidget(
      _host(
        FtSwipeRow(
          child: FtTaskRow(
            task: _task(),
            index: 0,
            onDragStart: () => started = true,
          ),
        ),
      ),
    );

    final Rect row = tester.getRect(find.byType(FtTaskRow));
    final Offset blank = Offset(row.right - 120, row.top + 2);

    final TestGesture gesture = await tester.startGesture(blank);
    await tester.pump(const Duration(milliseconds: 600));
    expect(started, isTrue, reason: '空白处长按没有进入拖拽（LongPressDraggable 没被命中）');
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('点勾选圆圈仍然是勾选，不会被整行的滑动层抢走', (WidgetTester tester) async {
    bool toggled = false;

    await tester.pumpWidget(
      _host(
        FtSwipeRow(
          child: FtTaskRow(
            task: _task(),
            index: 0,
            onToggleDone: () => toggled = true,
          ),
        ),
      ),
    );

    final Rect row = tester.getRect(find.byType(FtTaskRow));
    await tester.tapAt(Offset(row.left + 16, row.center.dy));
    await tester.pumpAndSettle();

    expect(toggled, isTrue, reason: '整行变 opaque 以后，勾选按钮的手势被抢了');
  });
}
