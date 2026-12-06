import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 逐字刻写：文字一个字一个字显现，像激光头从左往右划过。
///
/// 实现要点：不拆成多个 Text（那样会破坏排版与换行），
/// 而是用 RichText 拆成多个 TextSpan，每帧只改各字的颜色透明度。
///
/// 时间来源有两种：
/// - 传了 [animation]（一般是页面级 `FtTimelineScope` 切出来的一段槽），
///   进度完全由外部给，这样它和其它元素共用一条时间轴；
/// - 没传就自己跑一次，延迟做在 controller 的时长里（不再用 `Future.delayed`）。
class FtCarveText extends StatefulWidget {
  const FtCarveText(
    this.text, {
    super.key,
    required this.style,
    this.delay = Duration.zero,
    this.charDuration = const Duration(milliseconds: 42),
    this.glowColor,
    this.textAlign = TextAlign.start,
    this.animation,
  });

  final String text;
  final TextStyle style;
  final Duration delay;

  /// 每写一个字花多久。
  final Duration charDuration;

  /// 正在刻的那个字的余晖色，默认用主色。
  final Color? glowColor;

  final TextAlign textAlign;

  /// 外部时间轴（0..1）；传了以后 [delay] / [charDuration] 不生效。
  final Animation<double>? animation;

  @override
  State<FtCarveText> createState() => _CarveTextState();
}

class _CarveTextState extends State<FtCarveText> with SingleTickerProviderStateMixin {
  // 不能是 late final：文案变了要重设时长再重播
  late AnimationController _controller;

  /// 字写完之后的冷却尾巴。
  static const Duration _coolDown = Duration(milliseconds: 120);

  int get _charCount {
    final int runes = widget.text.runes.length;
    return runes == 0 ? 1 : runes;
  }

  Duration get _carveSpan => widget.charDuration * _charCount + _coolDown;

  Duration get _total => widget.delay + _carveSpan;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _total);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.animation != null) {
      return;
    }
    if (FtMotion.reduced(context)) {
      _controller.value = 1;
      return;
    }
    if (_controller.value == 0 && !_controller.isAnimating) {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(covariant FtCarveText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text && oldWidget.charDuration == widget.charDuration) {
      return;
    }
    _controller.duration = _total;
    if (widget.animation == null && !FtMotion.reduced(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 当前整体刻写进度（0..1）：外部槽优先，其次自己算（扣掉前置延迟）。
  double get _progress {
    final Animation<double>? external = widget.animation;
    if (external != null) {
      return external.value.clamp(0.0, 1.0);
    }
    final int totalMs = _total.inMilliseconds;
    if (totalMs <= 0) {
      return 1;
    }
    final double raw = _controller.value * totalMs;
    final double delayMs = widget.delay.inMilliseconds.toDouble();
    final double carveMs = (totalMs - delayMs).toDouble();
    if (carveMs <= 0) {
      return 1;
    }
    return ((raw - delayMs) / carveMs).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final List<String> chars = widget.text.runes.map(String.fromCharCode).toList();
    if (chars.isEmpty) {
      return const SizedBox.shrink();
    }

    final Animation<double>? external = widget.animation;
    final Widget text = external == null
        ? AnimatedBuilder(
            animation: _controller,
            builder: (BuildContext context, _) => _buildText(context, chars),
          )
        : AnimatedBuilder(
            animation: external,
            builder: (BuildContext context, _) => _buildText(context, chars),
          );

    return text;
  }

  Widget _buildText(BuildContext context, List<String> chars) {
    final Color glow = widget.glowColor ?? Theme.of(context).colorScheme.primary;
    final Color base = widget.style.color ?? const Color(0xFF1F1E1D);
    final int length = chars.length;
    final double progress = FtMotion.reduced(context) ? 1 : _progress;

    final List<InlineSpan> spans = <InlineSpan>[];
    for (int i = 0; i < length; i++) {
      // 每个字占一个时间槽，最后 20% 用来做余晖冷却
      final double slotStart = i / length;
      final double slotEnd = (i + 1) / length;
      final double local = progress <= slotStart
          ? 0.0
          : progress >= slotEnd
              ? 1.0
              : (progress - slotStart) / (slotEnd - slotStart);

      final double alpha = local.clamp(0.0, 1.0);
      final double cooling = ((local - 0.6) / 0.4).clamp(0.0, 1.0);
      final Color color = Color.lerp(glow, base, cooling)!;

      spans.add(TextSpan(
        text: chars[i],
        style: TextStyle(
          color: color.withValues(alpha: alpha),
          shadows: local > 0 && local < 1
              ? <Shadow>[
                  Shadow(
                    color: glow.withValues(alpha: (1 - local) * 0.55),
                    blurRadius: 6,
                  ),
                ]
              : null,
        ),
      ));
    }

    return RichText(
      textAlign: widget.textAlign,
      text: TextSpan(style: widget.style, children: spans),
    );
  }
}
