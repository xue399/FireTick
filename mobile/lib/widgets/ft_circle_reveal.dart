import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 从某一点圆形扩散，把 [child] 揭出来（不是把旧画面擦掉）。
///
/// 和主题切换那套（`main.dart` 的 `_OldThemeClipper`）是同一手法，方向相反：
/// 这里裁的是**新内容**，圆心是触发它的那个点（比如计时小窗被点的地方）。
///
/// [origin] 是全局坐标，本层坐标在第一帧后换算；换算不出来时退回中心——
/// 宁可扩散位置略差，也不要闪一下。
class FtCircleReveal extends StatefulWidget {
  const FtCircleReveal({
    super.key,
    required this.progress,
    required this.child,
    this.origin,
    this.enabled = true,
  });

  /// 0 = 只露圆心一点，1 = 全露。
  final Animation<double> progress;

  final Offset? origin;

  /// false 时完全不裁（直接显示 child）。
  final bool enabled;

  final Widget child;

  @override
  State<FtCircleReveal> createState() => _FtCircleRevealState();
}

class _FtCircleRevealState extends State<FtCircleReveal> {
  Offset? _localOrigin;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(covariant FtCircleReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.origin != widget.origin) {
      _localOrigin = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
  }

  void _measure() {
    if (!mounted) {
      return;
    }
    final Offset? global = widget.origin;
    if (global == null) {
      return;
    }
    final RenderObject? object = context.findRenderObject();
    if (object is! RenderBox || !object.hasSize) {
      return;
    }
    final Offset local = object.globalToLocal(global);
    if (_localOrigin == local) {
      return;
    }
    setState(() => _localOrigin = local);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || FtMotion.reduced(context)) {
      return widget.child;
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size size = Size(
          constraints.maxWidth.isFinite ? constraints.maxWidth : 400,
          constraints.maxHeight.isFinite ? constraints.maxHeight : 400,
        );
        final Offset center = _localOrigin ?? size.center(Offset.zero);
        return AnimatedBuilder(
          animation: widget.progress,
          builder: (BuildContext context, Widget? child) {
            final double value = widget.progress.value.clamp(0.0, 1.0);
            if (value >= 1) {
              return child!;
            }
            return ClipPath(
              clipper: _CircleClipper(
                origin: center,
                progress: Curves.easeOutCubic.transform(value),
              ),
              child: child,
            );
          },
          child: widget.child,
        );
      },
    );
  }
}

class _CircleClipper extends CustomClipper<Path> {
  _CircleClipper({required this.origin, required this.progress});

  final Offset origin;
  final double progress;

  @override
  Path getClip(Size size) {
    if (progress <= 0) {
      return Path();
    }
    double maxRadius = 0;
    for (final Offset corner in <Offset>[
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ]) {
      final double distance = (corner - origin).distance;
      if (distance > maxRadius) {
        maxRadius = distance;
      }
    }
    return Path()
      ..addOval(
        Rect.fromCircle(center: origin, radius: math.max(1, maxRadius * progress)),
      );
  }

  @override
  bool shouldReclip(_CircleClipper oldClipper) =>
      oldClipper.progress != progress || oldClipper.origin != origin;
}
