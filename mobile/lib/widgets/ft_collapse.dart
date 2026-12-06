import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 行被移除 / 插入时的连续收起。
///
/// `AnimatedSize` 每帧改自己的高度，外层列表跟着重排——于是下面的行是**连续**
/// 上移，而不是等删完再「啪」地跳一下。
///
/// 用法：先 `setState(() => removing = true)`，等 [duration] 后再真删数据。
class FtCollapse extends StatelessWidget {
  const FtCollapse({
    super.key,
    required this.collapsed,
    required this.child,
    this.duration = FtMotion.exit,
    this.axis = Axis.vertical,
  });

  final bool collapsed;
  final Widget child;
  final Duration duration;
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final Duration d = FtMotion.of(context, duration);
    final Widget body = collapsed
        ? SizedBox(
            width: axis == Axis.vertical ? double.infinity : 0,
            height: axis == Axis.vertical ? 0 : double.infinity,
          )
        : child;

    return ClipRect(
      child: AnimatedSize(
        duration: d,
        curve: FtMotion.exitCurve,
        alignment: Alignment.topCenter,
        child: body,
      ),
    );
  }
}
