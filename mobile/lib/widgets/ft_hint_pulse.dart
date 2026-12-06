import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 空状态下的"下一步"暗示：每隔 [period] 让一组控件依次亮一下。
///
/// 参数刻意保守：
/// - 一次只亮一个（不是一起闪），亮 260ms，然后静 4–5 秒；
/// - 亮度只到 0.55，用强调色的浅底，不改变布局；
/// - 系统要求减少动画时完全不启动 Ticker。
class FtHintPulse extends StatefulWidget {
  const FtHintPulse({
    super.key,
    required this.count,
    required this.builder,
    this.period = const Duration(seconds: 6),
    this.enabled = true,
  });

  final int count;

  /// (context, index, glow 0..1)
  final Widget Function(BuildContext context, int index, double glow) builder;

  final Duration period;
  final bool enabled;

  @override
  State<FtHintPulse> createState() => _FtHintPulseState();
}

class _FtHintPulseState extends State<FtHintPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.period,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    if (widget.enabled && !FtMotion.reduced(context)) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant FtHintPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.enabled && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || FtMotion.reduced(context)) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (int i = 0; i < widget.count; i++) widget.builder(context, i, 0),
        ],
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, _) {
        // 6s 周期：0–4% 起亮，4–8% 保持，8–12% 淡出，其余静默
        final double t = _controller.value;
        final int active = t < 0.12 ? 0 : (t < 0.24 ? 1 : -1);
        double glow = 0;
        if (active >= 0) {
          final double local = active == 0 ? t / 0.12 : (t - 0.12) / 0.12;
          final double rise = (local / 0.34).clamp(0.0, 1.0);
          final double fall = ((local - 0.66) / 0.34).clamp(0.0, 1.0);
          glow = (math.sin(rise * math.pi) * (1 - fall)).clamp(0.0, 1.0) * 0.55;
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int i = 0; i < widget.count; i++)
              widget.builder(context, i, i == active ? glow : 0),
          ],
        );
      },
    );
  }
}
