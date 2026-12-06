import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 数字滚动（DotMatrix 思路）：计时数字变化时逐位上下滚动，而不是整串跳变。
///
/// 分隔符（冒号）保持静止；只有真正变化的位会动。
class FtDigitRoll extends StatelessWidget {
  const FtDigitRoll({
    super.key,
    required this.text,
    required this.style,
    this.duration = FtMotion.quick,
  });

  final String text;
  final TextStyle style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final List<Widget> chars = <Widget>[];
    for (int i = 0; i < text.length; i++) {
      final String char = text[i];
      final int code = char.codeUnitAt(0);
      final bool digit = code >= 0x30 && code <= 0x39;
      chars.add(
        digit
            ? _RollingChar(char: char, style: style, duration: duration)
            : Text(char, style: style),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: chars,
    );
  }
}

class _RollingChar extends StatelessWidget {
  const _RollingChar({
    required this.char,
    required this.style,
    required this.duration,
  });

  final String char;
  final TextStyle style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final ValueKey<String> key = ValueKey<String>(char);

    return ClipRect(
      child: AnimatedSwitcher(
        duration: FtMotion.of(context, duration),
        switchInCurve: FtMotion.glide,
        switchOutCurve: FtMotion.exitCurve,
        transitionBuilder: (Widget child, Animation<double> animation) {
          // 新字从下往上进；旧字往上走出，避免两位数字在同一位置重叠
          final bool incoming = child.key == key;
          final Offset begin = incoming ? const Offset(0, 0.9) : const Offset(0, -0.9);
          return SlideTransition(
            position: Tween<Offset>(begin: begin, end: Offset.zero).animate(animation),
            child: FadeTransition(opacity: animation, child: child),
          );
        },
        child: Text(
          char,
          key: key,
          style: style,
        ),
      ),
    );
  }
}
