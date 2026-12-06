import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';

/// 统一按压反馈：按下缩到 [scale]，松手用 easeOutBack 弹回。
///
/// 所有可点元素都套这一层，保证“按下去有肉感”这件事只实现一次。
class FtPressable extends StatefulWidget {
  const FtPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = FtMotion.pressScale,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 按下时缩到的比例。
  final double scale;

  final HitTestBehavior behavior;

  @override
  State<FtPressable> createState() => _FtPressableState();
}

class _FtPressableState extends State<FtPressable> {
  bool _down = false;

  void _setDown(bool value) {
    if (_down == value) {
      return;
    }
    setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    // 按下 90ms 立刻给反馈；松手用带一点过冲的弹簧曲线落回 1，
    // 而不是原来的 easeOutBack（那样每个控件都像在「弹一下」）。
    final double durationScale = FtMotion.reduced(context) ? 0 : 1;
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: enabled ? (_) => _setDown(true) : null,
      onTapUp: enabled ? (_) => _setDown(false) : null,
      onTapCancel: enabled ? () => _setDown(false) : null,
      onLongPress: widget.onLongPress,
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: (_down ? FtMotion.press : FtMotion.release) * durationScale,
        curve: _down ? FtMotion.pressCurve : FtMotion.releaseCurve,
        // 缩放只影响这一层；不隔离的话，放在毛玻璃顶栏里的按钮每帧都会
        // 连带把整块模糊重算一遍，按起来就发卡。
        child: RepaintBoundary(child: widget.child),
      ),
    );
  }
}

/// 按钮语气。
enum FtButtonTone {
  /// 橙色实心，主操作。
  primary,

  /// 浅橙底，次要操作。
  soft,

  /// 描边透明底。
  ghost,
}

/// 常规胶囊按钮。圆形主按钮用 [FtOrb]。
class FtButton extends StatelessWidget {
  const FtButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.tone = FtButtonTone.primary,
    this.dense = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final FtButtonTone tone;

  /// 更矮更小，用于页脚、行内。
  final bool dense;

  /// 撑满可用宽度。
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    final enabled = onPressed != null;
    final ({Color bg, Color fg, Color border}) colors = switch (tone) {
      FtButtonTone.primary => (bg: t.accent, fg: t.onAccent, border: t.accent),
      FtButtonTone.soft => (bg: t.accentSoft, fg: t.accent, border: t.accentSoft),
      FtButtonTone.ghost => (bg: Colors.transparent, fg: t.inkSoft, border: t.line),
    };
    final Color bg = colors.bg;
    final Color fg = colors.fg;
    final Color border = colors.border;

    final Widget content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (icon != null) ...<Widget>[
          Icon(icon, size: dense ? 15 : 17, color: fg),
          const SizedBox(width: 6),
        ],
        Text(
          label,
          style: TextStyle(
            fontSize: dense ? 12.5 : 14,
            fontWeight: FontWeight.w600,
            color: fg,
            letterSpacing: 0.1,
          ),
        ),
      ],
    );

    final Widget body = Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 12 : 20,
        vertical: dense ? 7 : 11,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(FtRadius.full),
        border: Border.all(color: border, width: 1),
      ),
      child: content,
    );

    return FtPressable(
      onTap: onPressed,
      scale: 0.95,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: SizedBox(width: expand ? double.infinity : null, child: body),
      ),
    );
  }
}

/// 圆形主按钮（FluxOrb 的那颗球）。
///
/// 添加区发送键用它，阶段 4 的“拖到时钟”热区也用同一颗。
class FtOrb extends StatelessWidget {
  const FtOrb({
    super.key,
    required this.child,
    this.onTap,
    this.size = 44,
    this.filled = true,
    this.color,
    this.elevated = true,
    this.scale = 0.94,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double size;

  /// 实心橙色 / 描边透明。
  final bool filled;

  /// 覆盖底色，默认用强调色（实心）或表面色（描边）。
  final Color? color;

  /// 是否带橙色投影。
  final bool elevated;

  final double scale;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    final Color background = filled
        ? (color ?? t.accent)
        : (color ?? (t.isDark ? t.surfaceRaised : t.surface));

    return FtPressable(
      onTap: onTap,
      scale: scale,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: background,
          border: filled ? null : Border.all(color: t.line, width: 1),
          boxShadow: elevated
              ? <BoxShadow>[
                  BoxShadow(
                    color: (filled ? t.accent : Colors.black).withValues(alpha: filled ? 0.28 : 0.10),
                    blurRadius: filled ? 16 : 10,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Center(child: child),
      ),
    );
  }
}

/// 顶栏图标按钮：34 × 34 的点击区，图标 19。
class FtIconButton extends StatelessWidget {
  const FtIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.size = 34,
    this.iconSize = 19,
    this.color,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  final double iconSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    Widget button = FtPressable(
      onTap: onTap,
      scale: 0.9,
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Icon(icon, size: iconSize, color: color ?? t.inkSoft),
        ),
      ),
    );

    // 图标按钮对屏幕阅读器来说是"没有名字的按钮"，用 tooltip 当可读标签
    if (tooltip != null) {
      button = Semantics(button: true, label: tooltip, child: button);
    }

    if (tooltip == null) {
      return button;
    }
    return Tooltip(message: tooltip!, child: button);
  }
}
