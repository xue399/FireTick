import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/timer_controller.dart';
import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';
import 'digit_roll.dart';
import 'ft_button.dart';
import 'glass_card.dart';

/// 可拖动的计时小窗：玻璃拟态、圆角 18，拖动时轻微倾斜。
class FtMiniTimer extends StatefulWidget {
  const FtMiniTimer({
    super.key,
    required this.controller,
    required this.onOpen,
    required this.onClose,
    this.visible = true,
  });

  final TimerController controller;

  /// 点开：[origin] 是这一次点击的全局坐标，坞会从那里圆形扩散出来。
  final void Function(Offset? origin) onOpen;
  final VoidCallback onClose;

  /// 是否显示（面板打开或被用户收起时为 false，但 State 保留，位置不丢）。
  final bool visible;

  @override
  State<FtMiniTimer> createState() => _MiniTimerState();
}

class _MiniTimerState extends State<FtMiniTimer> {
  Offset? _position;
  double _tilt = 0;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (BuildContext context, Widget? _) {
        if (!widget.controller.running) {
          return const SizedBox.shrink();
        }
        return _buildWindow(context);
      },
    );
  }

  Widget _buildWindow(BuildContext context) {
    final t = FtTheme.of(context);
    final Size screen = MediaQuery.sizeOf(context);
    final double safeTop = MediaQuery.paddingOf(context).top;
    final double minTop = safeTop + FtSpace.sm;
    final double maxLeft = math.max(FtSpace.sm, screen.width - 152);
    final double maxTop = math.max(minTop + 40, screen.height - 180);
    final Offset pos = _position ?? Offset(maxLeft, maxTop);

    return Positioned(
      left: pos.dx.clamp(FtSpace.sm, maxLeft).toDouble(),
      top: pos.dy.clamp(minTop, maxTop).toDouble(),
      child: IgnorePointer(
        ignoring: !widget.visible,
        child: AnimatedOpacity(
          // 打开面板时小窗不是"瞬间消失"，而是淡出（面板从它那儿扩散出来）
          duration: FtMotion.of(context, FtMotion.exit),
          curve: FtMotion.exitCurve,
          opacity: widget.visible ? 1 : 0,
          child: GestureDetector(
            onPanStart: (_) => setState(() => _dragging = true),
            onPanUpdate: (DragUpdateDetails details) {
              final Offset next = Offset(
                (pos.dx + details.delta.dx).clamp(FtSpace.sm, maxLeft).toDouble(),
                (pos.dy + details.delta.dy).clamp(minTop, maxTop).toDouble(),
              );
              setState(() {
                _position = next;
                _tilt = (details.delta.dx / 140).clamp(-0.012, 0.012).toDouble();
              });
            },
            onPanEnd: (_) => setState(() {
              _dragging = false;
              _tilt = 0;
            }),
            onTapUp: (TapUpDetails details) => widget.onOpen(details.globalPosition),
            child: AnimatedRotation(
              turns: _dragging ? _tilt : 0,
              duration: FtMotion.of(context, FtMotion.press),
              curve: FtMotion.pressCurve,
              child: AnimatedScale(
                scale: _dragging ? 1.03 : 1,
                duration: FtMotion.of(context, FtMotion.press),
                curve: FtMotion.enterCurve,
                child: FtGlassCard(
                  radius: 18,
                  blur: 16,
                  shadow: true,
                  padding: const EdgeInsets.fromLTRB(
                    FtSpace.md,
                    FtSpace.sm,
                    FtSpace.xs,
                    FtSpace.sm,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: t.accentSoft,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          widget.controller.running ? Icons.timer : Icons.timer_off_outlined,
                          size: 14,
                          color: t.accent,
                        ),
                      ),
                      const SizedBox(width: FtSpace.sm),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          FtDigitRoll(
                            text: widget.controller.label,
                            style: FtType.mono(t.ink, size: 16, letterSpacing: 0.4),
                            duration: FtMotion.quick,
                          ),
                          if (widget.controller.needsDate)
                            Text(
                              widget.controller.dateBadge,
                              style: FtType.caption(t.inkFaint),
                            ),
                        ],
                      ),
                      const SizedBox(width: FtSpace.xs),
                      FtIconButton(
                        icon: Icons.close,
                        size: 26,
                        iconSize: 15,
                        tooltip: '收起',
                        color: t.inkFaint,
                        onTap: widget.onClose,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
