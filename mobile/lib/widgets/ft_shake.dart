import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 拒绝时的抖动：左右各晃一下，用于「空着就想加任务」这种输入不成立的情况。
///
/// 参数照桌面版 `ShakeAddBox()`：280ms，0 → −7 → +6 → −4 → 0 像素。
///
/// 用法：给个 `GlobalKey<FtShakeState>`，在需要时 `key.currentState?.shake()`。
class FtShake extends StatefulWidget {
  const FtShake({super.key, required this.child});

  final Widget child;

  @override
  State<FtShake> createState() => FtShakeState();
}

class FtShakeState extends State<FtShake> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );

  late final Animation<double> _offset = TweenSequence<double>(<TweenSequenceItem<double>>[
    TweenSequenceItem<double>(
      tween: Tween<double>(begin: 0, end: -7).chain(CurveTween(curve: Curves.easeOut)),
      weight: 25,
    ),
    TweenSequenceItem<double>(
      tween: Tween<double>(begin: -7, end: 6).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 25,
    ),
    TweenSequenceItem<double>(
      tween: Tween<double>(begin: 6, end: -4).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 25,
    ),
    TweenSequenceItem<double>(
      tween: Tween<double>(begin: -4, end: 0).chain(CurveTween(curve: Curves.easeOut)),
      weight: 25,
    ),
  ]).animate(_controller);

  /// 抖一下；已经在抖就从头再来。
  void shake() {
    if (!mounted) {
      return;
    }
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (FtMotion.reduced(context)) {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: _offset,
      builder: (BuildContext context, Widget? child) {
        return Transform.translate(offset: Offset(_offset.value, 0), child: child);
      },
      child: widget.child,
    );
  }
}
