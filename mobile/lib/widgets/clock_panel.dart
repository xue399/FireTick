import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/task.dart';
import '../services/haptics.dart';
import '../services/timer_controller.dart';
import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';
import 'digit_roll.dart';
import 'duration_dial.dart';
import 'ft_button.dart';
import 'ft_pill.dart';

/// 计时面板：一圈表盘，一次拨一个单位。
///
/// 交互（用户定的方案）：
/// - 第 1 次拖动拨「时」，松手后再拖拨「分」，第 3 次拨「秒」，然后循环；
/// - 按下时不跳变：手指角度与指针角度做差，指针跟着手转；
/// - 点中心数字仍然打开手动输入；下面的 时/分/秒 胶囊可以直接跳档。
///
/// 面板以「底部坞」的形式常驻页面里（不是模态路由），所以任务可以长按拖到表盘上。
class FtClockPanel extends StatefulWidget {
  const FtClockPanel({
    super.key,
    required this.controller,
    required this.onClose,
    this.onDropTask,
    this.armed = false,
    this.onToggleFocus,
  });

  final TimerController controller;
  final VoidCallback onClose;

  /// 把任务拖到表盘上时回调。
  final ValueChanged<Task>? onDropTask;

  /// 有任务正在被拖动（还没到表盘上）：表盘先亮一圈，告诉用户「丢这儿」。
  final bool armed;

  /// null 表示不提供专注入口（比如小窗形态）；点了会切到整屏专注视图。
  final VoidCallback? onToggleFocus;

  @override
  State<FtClockPanel> createState() => _FtClockPanelState();
}

class _FtClockPanelState extends State<FtClockPanel> {
  static const List<int> _presets = <int>[5, 15, 25, 45];
  static const Duration _rollDuration = FtMotion.quick;

  TimerController get timer => widget.controller;

  /// 按截止时间起的倒计时：时长由任务决定，表盘不允许再拨。
  /// 否则 30 小时的倒计时会被 24 取模成 6 小时，显示和实际对不上。
  bool get _locked => timer.deadline != null;

  /// 当前在拨哪一个单位（每次拖动结束后自动往后走一格）。
  FtDialUnit _unit = FtDialUnit.hour;

  /// 这一下手势是不是从圆环外圈起手的（中心数字区域不参与拨盘）。
  bool _armed = false;

  /// 起手时「手指角度 − 指针角度」的差，用来避免按下瞬间跳变。
  double _grabOffset = 0;

  static const double _tau = math.pi * 2;

  static String _unitName(FtDialUnit unit) => switch (unit) {
        FtDialUnit.hour => '时',
        FtDialUnit.minute => '分',
        FtDialUnit.second => '秒',
      };

  static FtDialUnit _next(FtDialUnit unit) => switch (unit) {
        FtDialUnit.hour => FtDialUnit.minute,
        FtDialUnit.minute => FtDialUnit.second,
        FtDialUnit.second => FtDialUnit.hour,
      };

  /// 手指相对圆心的角度（从 12 点方向顺时针，0..2π）。
  static double _angleOf(Offset local, double side) {
    final Offset delta = local - Offset(side / 2, side / 2);
    double angle = math.atan2(delta.dy, delta.dx) + math.pi / 2;
    if (angle < 0) {
      angle += _tau;
    }
    return angle % _tau;
  }

  static double _angleOfValue(FtDialUnit unit, int value) =>
      _tau * (value / FtDurationDial.maxOf(unit));

  static int _valueOfAngle(FtDialUnit unit, double angle) {
    final double turn = (angle % _tau) / _tau;
    final int max = FtDurationDial.maxOf(unit).toInt();
    final int value = (turn * max).round();
    return value >= max ? 0 : value;
  }

  int _unitValue(FtDialUnit unit) => switch (unit) {
        FtDialUnit.hour => timer.total.inHours % 24,
        FtDialUnit.minute => timer.total.inMinutes % 60,
        FtDialUnit.second => timer.total.inSeconds % 60,
      };

  void _applyUnitValue(FtDialUnit unit, int value) {
    final int hours = unit == FtDialUnit.hour ? value : timer.total.inHours;
    final int minutes =
        unit == FtDialUnit.minute ? value : timer.total.inMinutes % 60;
    final int seconds =
        unit == FtDialUnit.second ? value : timer.total.inSeconds % 60;

    final Duration next = Duration(hours: hours, minutes: minutes, seconds: seconds);
    if (next == timer.total) {
      return;
    }

    FtHaptics.light();
    timer.setDuration(next <= Duration.zero ? const Duration(seconds: 1) : next);
  }

  void _onPanStart(DragStartDetails details, double side) {
    if (_locked) {
      return;
    }
    final Offset center = Offset(side / 2, side / 2);
    final double distance = (details.localPosition - center).distance;
    _armed = distance > side * 0.24;
    if (!_armed) {
      return;
    }
    final double finger = _angleOf(details.localPosition, side);
    _grabOffset = finger - _angleOfValue(_unit, _unitValue(_unit));
  }

  void _onPanUpdate(DragUpdateDetails details, double side) {
    if (!_armed || timer.running) {
      return;
    }
    final double finger = _angleOf(details.localPosition, side);
    _applyUnitValue(_unit, _valueOfAngle(_unit, finger - _grabOffset));
  }

  void _onPanEnd() {
    if (!_armed) {
      return;
    }
    _armed = false;
    // 一次拖动 = 一个单位，松手后轮到下一个
    FtHaptics.light();
    setState(() => _unit = _next(_unit));
  }

  void _pickUnit(FtDialUnit unit) {
    if (timer.running || _locked || _unit == unit) {
      return;
    }
    FtHaptics.light();
    setState(() => _unit = unit);
  }

  Future<void> _editDigits() async {
    if (timer.running || _locked) {
      return;
    }

    final Tint t = FtTheme.of(context);
    final Duration? result = await showDialog<Duration>(
      context: context,
      builder: (_) => _DurationDialog(initial: timer.total, tint: t),
    );

    if (result != null && mounted) {
      setState(() => _unit = FtDialUnit.hour);
      timer.setDuration(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);

    // 宽度按父级实际可用宽度算，避免放进更窄的容器时表盘横向溢出
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double height = MediaQuery.sizeOf(context).height;
        final double side = math
            .min(math.min(constraints.maxWidth - 32, height * 0.24), 268.0)
            .clamp(120.0, 268.0)
            .toDouble();

        return AnimatedBuilder(
          animation: timer,
          builder: (BuildContext context, Widget? _) {
            final int totalMs = timer.total.inMilliseconds;
            final double ratio = totalMs <= 0
                ? 0
                : (timer.remaining.inMilliseconds / totalMs).clamp(0.0, 1.0).toDouble();
            final Duration shown = timer.running ? timer.remaining : timer.total;

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text('计时', style: FtType.title(t.ink)),
                    const SizedBox(width: FtSpace.sm),
                    Text(
                      timer.running ? '进行中' : '待开始',
                      style: FtType.caption(t.inkFaint),
                    ),
                    const Spacer(),
                    if (widget.onToggleFocus != null)
                      FtPill(
                        label: '专注',
                        dense: true,
                        icon: Icons.fullscreen,
                        onTap: widget.onToggleFocus,
                      ),
                    const SizedBox(width: FtSpace.xs),
                    FtIconButton(
                      icon: Icons.close,
                      tooltip: '收起',
                      onTap: widget.onClose,
                    ),
                  ],
                ),
                const SizedBox(height: FtSpace.xs),
                DragTarget<Task>(
                  onWillAcceptWithDetails: (DragTargetDetails<Task> details) => true,
                  onAcceptWithDetails: (DragTargetDetails<Task> details) =>
                      widget.onDropTask?.call(details.data),
                  builder: (
                    BuildContext context,
                    List<Task?> candidateData,
                    List<dynamic> rejectedData,
                  ) {
                    final bool hovering = candidateData.isNotEmpty;
                    final bool lit = hovering || widget.armed;
                    return AnimatedScale(
                      // 拖起就亮、悬停再大一点，不用等手指真的到表盘上
                      scale: hovering ? 1.05 : (widget.armed ? 1.02 : 1),
                      duration: FtMotion.of(context, FtMotion.quick),
                      curve: FtMotion.releaseCurve,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: lit
                              ? <BoxShadow>[
                                  BoxShadow(
                                    color: t.accent.withValues(alpha: hovering ? 0.28 : 0.16),
                                    blurRadius: hovering ? 32 : 22,
                                    spreadRadius: hovering ? 6 : 2,
                                  ),
                                ]
                              : null,
                        ),
                        child: GestureDetector(
                          onPanStart: (timer.running || _locked)
                              ? null
                              : (DragStartDetails details) =>
                                  _onPanStart(details, side),
                          onPanUpdate: (timer.running || _locked)
                              ? null
                              : (DragUpdateDetails details) =>
                                  _onPanUpdate(details, side),
                          onPanEnd: (timer.running || _locked) ? null : (_) => _onPanEnd(),
                          onPanCancel: () => _armed = false,
                          child: FtDurationDial(
                            size: side,
                            unit: _unit,
                            hours: timer.total.inHours % 24,
                            minutes: timer.total.inMinutes % 60,
                            seconds: timer.total.inSeconds % 60,
                            // 锁定时按"运行中"画：只画剩余弧，不画可拖的手柄
                            running: timer.running || _locked,
                            remainingRatio: ratio,
                            child: GestureDetector(
                              onTap: (timer.running || _locked) ? null : _editDigits,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: _DialDigits(
                                  hours: shown.inHours,
                                  minutes: shown.inMinutes % 60,
                                  seconds: shown.inSeconds % 60,
                                  unit: _unit,
                                  highlight: !timer.running,
                                  ink: t.ink,
                                  accent: t.accent,
                                  size: (side * 0.19).clamp(16.0, 34.0).toDouble(),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: FtSpace.sm),
                Row(
                  children: <Widget>[
                    for (final FtDialUnit unit in FtDialUnit.values) ...<Widget>[
                      FtPill(
                        label: _unitName(unit),
                        dense: true,
                        active: !timer.running && !_locked && _unit == unit,
                        onTap: (timer.running || _locked)
                            ? null
                            : () => _pickUnit(unit),
                      ),
                      const SizedBox(width: FtSpace.xs),
                    ],
                    const SizedBox(width: FtSpace.xs),
                    Expanded(
                      child: Text(
                        // 开始计时后操作提示就撤掉，别一直占着表盘上方
                        (timer.running || _locked || timer.remaining != timer.total)
                            ? ''
                            : '拖动圆环：时 → 分 → 秒 · 点数字输入',
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FtType.caption(t.inkFaint),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FtSpace.md),
                Wrap(
                  spacing: FtSpace.sm,
                  runSpacing: FtSpace.sm,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    for (final int minutes in _presets)
                      FtPill(
                        label: '$minutes 分钟',
                        dense: true,
                        active: !_locked && timer.total.inSeconds == minutes * 60,
                        onTap: _locked
                            ? null
                            : () {
                                setState(() => _unit = FtDialUnit.minute);
                                timer.setDuration(Duration(minutes: minutes));
                              },
                      ),
                  ],
                ),
                const SizedBox(height: FtSpace.lg),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: FtButton(
                        label: timer.running ? '暂停' : '开始',
                        icon: timer.running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        expand: true,
                        onPressed: timer.toggle,
                      ),
                    ),
                    const SizedBox(width: FtSpace.sm),
                    FtButton(
                      label: '重置',
                      tone: FtButtonTone.ghost,
                      onPressed: timer.reset,
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// 表盘中间的时间：时:分:秒，当前在拨的那一段是强调色。
class _DialDigits extends StatelessWidget {
  const _DialDigits({
    required this.hours,
    required this.minutes,
    required this.seconds,
    required this.unit,
    required this.highlight,
    required this.ink,
    required this.accent,
    required this.size,
  });

  final int hours;
  final int minutes;
  final int seconds;
  final FtDialUnit unit;
  final bool highlight;
  final Color ink;
  final Color accent;
  final double size;

  TextStyle _styleOf(FtDialUnit value) =>
      FtType.mono(highlight && unit == value ? accent : ink, size: size);

  @override
  Widget build(BuildContext context) {
    String two(int value) => value.toString().padLeft(2, '0');
    final TextStyle colon = FtType.mono(ink.withValues(alpha: 0.5), size: size);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        FtDigitRoll(
          text: two(hours),
          style: _styleOf(FtDialUnit.hour),
          duration: _FtClockPanelState._rollDuration,
        ),
        Text(':', style: colon),
        FtDigitRoll(
          text: two(minutes),
          style: _styleOf(FtDialUnit.minute),
          duration: _FtClockPanelState._rollDuration,
        ),
        Text(':', style: colon),
        FtDigitRoll(
          text: two(seconds),
          style: _styleOf(FtDialUnit.second),
          duration: _FtClockPanelState._rollDuration,
        ),
      ],
    );
  }
}

/// 输入时/分/秒的对话框：控制器归这个 State 管，随对话框一起 dispose，
/// 不在外面「await 回来就 dispose」——那时输入框还在退场动画里。
class _DurationDialog extends StatefulWidget {
  const _DurationDialog({required this.initial, required this.tint});

  final Duration initial;
  final Tint tint;

  @override
  State<_DurationDialog> createState() => _DurationDialogState();
}

class _DurationDialogState extends State<_DurationDialog> {
  late final List<TextEditingController> _controllers = <TextEditingController>[
    TextEditingController(text: widget.initial.inHours.toString().padLeft(2, '0')),
    TextEditingController(text: (widget.initial.inMinutes % 60).toString().padLeft(2, '0')),
    TextEditingController(text: (widget.initial.inSeconds % 60).toString().padLeft(2, '0')),
  ];

  @override
  void dispose() {
    for (final TextEditingController controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  int _value(int index) => int.tryParse(_controllers[index].text) ?? 0;

  /// 手动输入的范围限制：时 0–23、分/秒 0–59。
  /// 以前把 99 分直接塞进 Duration，会被自动进位到小时，时数就能被顶到 100 以上。
  int _clamped(int index, int max) {
    final int value = _value(index);
    if (value < 0) {
      return 0;
    }
    return value > max ? max : value;
  }

  @override
  Widget build(BuildContext context) {
    final Tint t = widget.tint;

    return AlertDialog(
      backgroundColor: t.surface,
      // 默认 insetPadding(水平 40) 在 360dp 屏上只剩 232dp 放三个输入框，
      // 数字会被挤到显示不全；这里放宽一点，并让三个框自己均分宽度。
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      title: Text('设定时长', style: FtType.title(t.ink)),
      content: FittedBox(
        // 字号被系统放大时整体缩放，不要撑爆对话框
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: 260,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              SizedBox(width: 72, child: _digit(_controllers[0], '时', t)),
              _colon(t),
              SizedBox(width: 72, child: _digit(_controllers[1], '分', t)),
              _colon(t),
              SizedBox(width: 72, child: _digit(_controllers[2], '秒', t)),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('取消', style: TextStyle(color: t.inkSoft)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: t.accent, foregroundColor: t.onAccent),
          onPressed: () => Navigator.pop(
            context,
            Duration(
              // 上限至少给到当前时长：拖任务到表盘可以设出超过 24 小时的倒计时，
              // 不能让对话框一按「确定」就把 50 小时裁成 23 小时
              hours: _clamped(0, math.max(23, widget.initial.inHours)),
              minutes: _clamped(1, 59),
              seconds: _clamped(2, 59),
            ),
          ),
          child: const Text('确定'),
        ),
      ],
    );
  }

  Widget _colon(Tint t) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: FtSpace.xs),
      child: Text(':', style: FtType.mono(t.inkSoft, size: 20)),
    );
  }

  Widget _digit(TextEditingController controller, String unit, Tint t) {
    return TextField(
      controller: controller,
      textAlign: TextAlign.center,
      keyboardType: TextInputType.number,
      maxLength: 2,
      inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
      style: FtType.mono(t.ink, size: 20, letterSpacing: 0.3),
      decoration: InputDecoration(
        counterText: '',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: FtSpace.md, horizontal: FtSpace.xs),
        hintText: '00',
        hintStyle: FtType.mono(t.inkFaint, size: 20, letterSpacing: 0.3),
        suffixText: unit,
        suffixStyle: FtType.caption(t.inkFaint),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FtRadius.sm),
          borderSide: BorderSide(color: t.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FtRadius.sm),
          borderSide: BorderSide(color: t.accent),
        ),
      ),
    );
  }
}
