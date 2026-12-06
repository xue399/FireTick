import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import 'ft_button.dart';

/// 胶囊标签：重要 / 定时 / 计数，可选中。
class FtPill extends StatelessWidget {
  const FtPill({
    super.key,
    required this.label,
    this.active = false,
    this.onTap,
    this.onLongPress,
    this.icon,
    this.trailing,
    this.dense = false,
    this.glow = 0,
  });

  final String label;
  final bool active;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final IconData? icon;
  final Widget? trailing;
  final bool dense;

  /// 0..1：空状态引导用的短暂高亮。
  ///
  /// 只改前景色，不动底色和描边——以前会淡出一层强调色浅底 + 强调色描边，
  /// 在米白纸上看就是一圈"阴影"。
  final double glow;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    final double g = glow.clamp(0.0, 1.0);
    final Color fg = active
        ? t.accent
        : (g > 0 ? Color.lerp(t.inkSoft, t.accent, g)! : t.inkSoft);
    final Color bg = active ? t.accentSoft : Colors.transparent;
    final Color border = active ? t.accent : t.line;

    final Widget body = Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 9 : 11,
        vertical: dense ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(FtRadius.full),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: dense ? 12.5 : 13.5, color: fg),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: dense ? 11.5 : 12,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: fg,
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 4),
            trailing!,
          ],
        ],
      ),
    );

    return FtPressable(
      onTap: onTap,
      onLongPress: onLongPress,
      scale: 0.94,
      child: body,
    );
  }
}

/// 小号计数徽标（数字用等宽）。
class FtBadge extends StatelessWidget {
  const FtBadge({super.key, required this.label, this.color, this.foreground});

  final String label;
  final Color? color;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    final Color base = color ?? t.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: base.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(FtRadius.full),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: foreground ?? base,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
