import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'ft_cascade.dart';

/// 列表入场。
///
/// 外层有 [FtCascadeScope] 时用它那条共享时间轴（一个 Ticker 驱动整组）；
/// 没有时自己跑一次 [FtDropIn]。两种情况下都不再出现 `Future.delayed`：
/// 延迟做在 controller 的时长里，重建和热重载都不会让各行漂移。
class FtFlowIn extends StatelessWidget {
  const FtFlowIn({
    super.key,
    required this.child,
    this.index = 0,
    this.step = FtMotion.stagger,
    this.offset = FtMotion.rise,
    this.duration = FtMotion.enter,
  });

  final Widget child;
  final int index;

  /// 没有级联时不用它；留着是为了老调用点的参数不变。
  final Duration step;

  final double offset;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (FtCascadeScope.maybeOf(context) != null) {
      return FtCascadeItem(index: index, offset: offset, child: child);
    }
    return FtDropIn(offset: -offset, duration: duration, child: child);
  }
}
