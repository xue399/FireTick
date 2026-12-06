import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// 把当前 [Tint] 放进 widget 树，组件统一用 `FtTheme.of(context)` 取色。
///
/// 这样组件不必再各自接收 `tint` 参数，页面换肤只需要换最外面这一层。
class FtTheme extends InheritedWidget {
  const FtTheme({super.key, required this.tint, required super.child});

  final Tint tint;

  static Tint of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<FtTheme>();
    return scope?.tint ?? Tint.light;
  }

  @override
  bool updateShouldNotify(FtTheme oldWidget) => oldWidget.tint != tint;
}
