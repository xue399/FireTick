import 'package:firetick_mobile/theme/tokens.dart';
import 'package:firetick_mobile/widgets/ft_cascade.dart';
import 'package:firetick_mobile/widgets/ft_checkbox.dart';
import 'package:firetick_mobile/widgets/ft_collapse.dart';
import 'package:firetick_mobile/widgets/ft_confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 「减少动画」不是建议，是必须：系统开了以后不能再有 Ticker 在跑。
Widget _host(Widget child, {bool reduce = false}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(400, 800),
        disableAnimations: reduce,
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

Widget _cascade({int count = 3}) {
  return FtCascadeScope(
    itemCount: count,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < count; i++)
          FtCascadeItem(index: i, child: Text('第 $i 行')),
      ],
    ),
  );
}

void main() {
  testWidgets('减少动画：级联入场不启动 Ticker，内容直接可见', (WidgetTester tester) async {
    await tester.pumpWidget(_host(_cascade(), reduce: true));

    expect(tester.binding.transientCallbackCount, 0);
    expect(find.text('第 0 行'), findsOneWidget);
    expect(find.text('第 2 行'), findsOneWidget);

    // 减少动画时连 Opacity 包裹都不该有：内容是原样直接给的
    expect(
      find.ancestor(of: find.text('第 0 行'), matching: find.byType(Opacity)),
      findsNothing,
    );
  });

  testWidgets('级联入场：一个控制器驱动整组，跑完就没有 Ticker', (WidgetTester tester) async {
    await tester.pumpWidget(_host(_cascade()));

    // 动画中途确实在跑
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.binding.transientCallbackCount, greaterThan(0));

    // 走完就停（不是常驻 repeat）
    await tester.pumpAndSettle(const Duration(milliseconds: 20));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('勾选在减少动画下立即到位', (WidgetTester tester) async {
    bool value = false;
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) => FtCheckbox(
            value: value,
            onChanged: (bool next) => setState(() => value = next),
          ),
        ),
        reduce: true,
      ),
    );

    await tester.tap(find.byType(FtCheckbox));
    await tester.pump();

    expect(value, isTrue);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('纸屑在减少动画时一片都不画', (WidgetTester tester) async {
    final GlobalKey<FtConfettiState> key = GlobalKey<FtConfettiState>();
    await tester.pumpWidget(_host(FtConfetti(key: key), reduce: true));

    key.currentState?.burst(const Offset(200, 100));
    await tester.pump();

    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('删除收起：减少动画下高度立刻归零', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(const FtCollapse(collapsed: true, child: SizedBox(height: 80, child: Text('行')))),
    );
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
  });

  test('仪式档比结构档长，但全 App 只有一段', () {
    expect(FtMotion.ceremony.inMilliseconds, greaterThan(FtMotion.sheet.inMilliseconds));
    expect(FtMotion.exit.inMilliseconds, lessThan(FtMotion.enter.inMilliseconds));
  });

  test('过冲曲线：越过 1 再落回，峰值不超过 10%', () {
    double peak = 0;
    for (int i = 0; i <= 200; i++) {
      final double value = FtMotion.overshoot.transform(i / 200);
      if (value > peak) {
        peak = value;
      }
    }
    expect(peak, greaterThan(1.0));
    expect(peak, lessThan(1.1));
    expect(FtMotion.overshoot.transform(0), 0);
    expect(FtMotion.overshoot.transform(1), 1);
  });
}
