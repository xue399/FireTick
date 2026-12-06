import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 进度条：先等一拍再长。
///
/// 勾选那一瞬间，环、对勾、划线先动；进度条晚 120ms 才走，读起来就是
/// 「勾上了 → 于是总数变了」的因果关系，而不是四件事同时抽搐。
class FtProgressBar extends StatefulWidget {
  const FtProgressBar({
    super.key,
    required this.ratio,
    this.height = 4,
    this.color,
    this.trackColor,
    this.delay = const Duration(milliseconds: 120),
    this.duration = FtMotion.enter,
  });

  final double ratio;
  final double height;
  final Color? color;
  final Color? trackColor;
  final Duration delay;
  final Duration duration;

  @override
  State<FtProgressBar> createState() => _FtProgressBarState();
}

class _FtProgressBarState extends State<FtProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);

  double _from = 0;
  double _to = 0;

  Duration get _total => widget.delay + widget.duration;

  @override
  void initState() {
    super.initState();
    _from = 0;
    _to = widget.ratio.clamp(0.0, 1.0);
    _controller.duration = _total;
    _controller.forward();
  }

  @override
  void didUpdateWidget(covariant FtProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final double next = widget.ratio.clamp(0.0, 1.0);
    if (next == _to) {
      return;
    }
    _from = _current(_controller.value);
    _to = next;
    _controller.duration = _total;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 把 0..1 的 controller 值换算成进度：前段是等待，后段才涨。
  double _current(double value) {
    final int totalMs = _total.inMilliseconds;
    if (totalMs <= 0) {
      return _to;
    }
    final double begin = widget.delay.inMilliseconds / totalMs;
    final double t = ((value - begin) / (1 - begin)).clamp(0.0, 1.0);
    return _from + (_to - _from) * FtMotion.enterCurve.transform(t);
  }

  @override
  Widget build(BuildContext context) {
    final Color color = widget.color ?? Theme.of(context).colorScheme.primary;
    final Color track = widget.trackColor ?? color.withValues(alpha: 0.16);

    if (FtMotion.reduced(context)) {
      return _buildBar(_to, color, track);
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, _) => _buildBar(_current(_controller.value), color, track),
    );
  }

  Widget _buildBar(double value, Color color, Color track) {
    final double ratio = value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(FtRadius.full),
      child: Stack(
        children: <Widget>[
          Container(height: widget.height, color: track),
          FractionallySizedBox(
            widthFactor: ratio,
            alignment: Alignment.centerLeft,
            child: Container(height: widget.height, color: color),
          ),
        ],
      ),
    );
  }
}
