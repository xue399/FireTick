import 'package:firetick_mobile/models/task.dart';
import 'package:firetick_mobile/services/timer_controller.dart';
import 'package:firetick_mobile/theme/ft_theme.dart';
import 'package:firetick_mobile/theme/tokens.dart';
import 'package:firetick_mobile/widgets/countdown_ring.dart';
import 'package:firetick_mobile/widgets/focus_clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) {
  return MaterialApp(
    home: FtTheme(
      tint: Tint.light,
      child: Scaffold(
        body: Center(
          child: SizedBox(width: 360, height: 680, child: child),
        ),
      ),
    ),
  );
}

Widget _clock(
  TimerController controller, {
  VoidCallback? onExit,
  VoidCallback? onToggleImmersive,
  Task? task,
  bool immersive = false,
}) {
  return FtFocusClock(
    controller: controller,
    onExit: onExit ?? () {},
    immersive: immersive,
    onToggleImmersive: onToggleImmersive ?? () {},
    task: task,
  );
}

Task _task({bool withNote = false}) {
  final DateTime now = DateTime.now();
  return Task(
    id: 't1',
    title: '写周报',
    createdAt: now,
    dueAt: now.add(const Duration(minutes: 5)),
    note: withNote ? '先列三件事' : '',
  );
}

void main() {
  testWidgets('专注态：整屏只有时钟和它关联的任务', (WidgetTester tester) async {
    final TimerController controller = TimerController();
    addTearDown(controller.dispose);
    controller.startCountdownTo(
      DateTime.now().add(const Duration(minutes: 5)),
      task: _task(),
    );

    await tester.pumpWidget(_host(_clock(controller)));

    expect(find.text('专注'), findsOneWidget);
    expect(find.text('写周报'), findsOneWidget);
    expect(find.text('专注中'), findsOneWidget);
    expect(find.text('暂停'), findsOneWidget);
    expect(find.text('重置'), findsOneWidget);
    // 列表 / 搜索 / 筛选都不该出现在专注态里
    expect(find.text('任务清单'), findsNothing);
    expect(find.text('全部'), findsNothing);

    controller.reset();
    await tester.pump();
  });

  testWidgets('没有关联任务时给出提示；一开跑提示就消失', (WidgetTester tester) async {
    final TimerController controller = TimerController();
    addTearDown(controller.dispose);
    controller.setDuration(const Duration(minutes: 10));

    await tester.pumpWidget(_host(_clock(controller)));
    expect(find.text('把任务拖到时钟上，专注时只显示它'), findsOneWidget);

    controller.toggle(); // 手动开始计时
    await tester.pump();
    expect(find.text('把任务拖到时钟上，专注时只显示它'), findsNothing);

    controller.reset();
    await tester.pump();
  });

  testWidgets('退出按钮能退回计时坞', (WidgetTester tester) async {
    final TimerController controller = TimerController();
    addTearDown(controller.dispose);
    controller.setDuration(const Duration(minutes: 5));
    bool exited = false;

    await tester.pumpWidget(_host(_clock(controller, onExit: () => exited = true)));

    await tester.tap(find.byTooltip('退出专注'));
    await tester.pump();

    expect(exited, isTrue);
    controller.reset();
    await tester.pump();
  });

  testWidgets('点表盘进入完全全屏', (WidgetTester tester) async {
    final TimerController controller = TimerController();
    addTearDown(controller.dispose);
    controller.startCountdownTo(
      DateTime.now().add(const Duration(minutes: 5)),
      task: _task(),
    );
    bool immersive = false;

    await tester.pumpWidget(
      _host(_clock(controller, onToggleImmersive: () => immersive = true)),
    );
    await tester.tap(find.byType(FtCountdownRing));
    await tester.pump();

    expect(immersive, isTrue);
    controller.reset();
    await tester.pump();
  });

  testWidgets('完全全屏只留时钟：任务、按钮、顶栏都不渲染', (WidgetTester tester) async {
    final TimerController controller = TimerController();
    addTearDown(controller.dispose);
    controller.startCountdownTo(
      DateTime.now().add(const Duration(minutes: 5)),
      task: _task(),
    );

    await tester.pumpWidget(
      _host(_clock(controller, immersive: true, task: _task())),
    );

    expect(find.byType(FtCountdownRing), findsOneWidget);
    expect(find.text('写周报'), findsNothing);
    expect(find.text('专注'), findsNothing);
    expect(find.byIcon(Icons.close), findsNothing);
    // 全屏里保留"暂停/继续"和"重置"，只是不显示任务内容
    expect(find.text('暂停'), findsOneWidget);
    expect(find.text('重置'), findsOneWidget);

    controller.reset();
    await tester.pump();
  });

  testWidgets('点任务标题能展开全文（表盘同时让位）', (WidgetTester tester) async {
    final TimerController controller = TimerController();
    addTearDown(controller.dispose);
    controller.startCountdownTo(
      DateTime.now().add(const Duration(minutes: 5)),
      task: _task(),
    );

    await tester.pumpWidget(_host(_clock(controller)));

    // 收起时是向下的小箭头，展开后换成向上
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
    await tester.tap(find.text('写周报'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byIcon(Icons.expand_less), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsNothing);

    controller.reset();
    await tester.pump();
  });

  testWidgets('手拨表盘（没有截止时间）不显示任务，即使页面传了 task', (WidgetTester tester) async {
    final TimerController controller = TimerController();
    addTearDown(controller.dispose);
    controller.setDuration(const Duration(minutes: 10));

    await tester.pumpWidget(_host(_clock(controller, task: _task())));

    expect(find.text('写周报'), findsNothing);
    expect(find.text('把任务拖到时钟上，专注时只显示它'), findsOneWidget);

    controller.reset();
    await tester.pump();
  });

  group('计时与任务的关联', () {
    test('按任务倒计时会记住任务，重置后清掉', () {
      final TimerController controller = TimerController();
      final Task task = _task();

      controller.startCountdownTo(DateTime.now().add(const Duration(minutes: 5)), task: task);
      expect(identical(controller.linkedTask, task), isTrue);

      controller.reset();
      expect(controller.linkedTask, isNull);
      controller.dispose();
    });

    test('手拨表盘不起关联', () {
      final TimerController controller = TimerController();
      controller.startCountdownTo(DateTime.now().add(const Duration(minutes: 5)), task: _task());
      controller.setDuration(const Duration(minutes: 15));
      expect(controller.linkedTask, isNull);
      controller.dispose();
    });
  });
}
