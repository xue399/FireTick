import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 轻微晃动：手指按在元素上时，元素朝手指那侧歪一点、挪一点，松手弹性归位。
///
/// 桌面版是鼠标悬停（`UI/Wobble.cs`：旋转 nx×0.9°、位移 nx×3.5 / ny×1.8，
/// 移动 120ms 缓出、离开 480ms 弹性）。手机没有悬停，所以改成「按住即歪」，
/// 参数保持一致，[strength] 与桌面一样在 0.45–0.55 之间。
///
/// 用 [Listener] 而不是 GestureDetector：只旁观指针，不参与手势竞技场，
/// 里面的按钮、输入框该收到什么还收到什么。
class FtWobble extends StatefulWidget {
  const FtWobble({
    super.key,
    required this.child,
    this.strength = 0.5,
    this.enabled = true,
  });

  final Widget child;

  /// 幅度：0 关闭，桌面版用的是 0.45（添加区）/ 0.5（分段）/ 0.55（时钟按钮）。
  final double strength;

  final bool enabled;

  @override
  State<FtWobble> createState() => _FtWobbleState();
}

class _FtWobbleState extends State<FtWobble> {
  /// 目标位置（-1..1 的归一化坐标）。
  Offset _target = Offset.zero;

  /// 归位的弹性曲线：阻尼比 0.44，回弹约 20%，像桌面版的 ElasticEase。
  static final FtSpringCurve _elastic = FtSpringCurve(stiffness: 220, damping: 13);
  static final Duration _elasticDuration = _elastic.duration;

  int? _pointer;

  void _update(Offset local) {
    final Size? size = context.size;
    if (size == null || size.isEmpty) {
      return;
    }
    final double nx = ((local.dx / size.width - 0.5) * 2).clamp(-1.0, 1.0);
    final double ny = ((local.dy / size.height - 0.5) * 2).clamp(-1.0, 1.0);
    final Offset next = Offset(nx, ny);
    if (next == _target) {
      return;
    }
    setState(() => _target = next);
  }

  void _release() {
    if (_target == Offset.zero) {
      return;
    }
    setState(() => _target = Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || widget.strength <= 0 || FtMotion.reduced(context)) {
      return widget.child;
    }

    final double strength = widget.strength;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (PointerDownEvent event) {
        if (_pointer != null) {
          return;
        }
        _pointer = event.pointer;
        _update(event.localPosition);
      },
      onPointerMove: (PointerMoveEvent event) {
        if (event.pointer != _pointer) {
          return;
        }
        _update(event.localPosition);
      },
      onPointerUp: (PointerUpEvent event) {
        if (event.pointer != _pointer) {
          return;
        }
        _pointer = null;
        _release();
      },
      onPointerCancel: (PointerCancelEvent event) {
        if (event.pointer != _pointer) {
          return;
        }
        _pointer = null;
        _release();
      },
      child: TweenAnimationBuilder<Offset>(
        // 按住跟手走 120ms 缓出；松手用弹性曲线（时长取自弹簧本身）
        tween: Tween<Offset>(end: _target),
        duration: _target == Offset.zero ? _elasticDuration : const Duration(milliseconds: 120),
        curve: _target == Offset.zero ? _elastic : Curves.easeOut,
        builder: (BuildContext context, Offset value, Widget? child) {
          final double angle = value.dx * 0.9 * strength * math.pi / 180;
          final Offset shift = Offset(value.dx * 3.5, value.dy * 1.8) * strength;
          return Transform.translate(
            offset: shift,
            child: Transform.rotate(angle: angle, child: child),
          );
        },
        child: widget.child,
      ),
    );
  }
}
