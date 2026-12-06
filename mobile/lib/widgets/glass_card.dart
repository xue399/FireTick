import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import 'ft_button.dart';

/// 玻璃卡片：半透明底 + 背景模糊 + 1px 高光边。
///
/// 注意：`BackdropFilter` 很贵，只用在顶栏、抽屉、小窗这种小面积上，
/// 列表行不要用（见设计文档的风险表）。
class FtGlassCard extends StatelessWidget {
  const FtGlassCard({
    super.key,
    required this.child,
    this.radius = FtRadius.lg,
    this.blur = 16,
    this.padding,
    this.opacity,
    this.borderColor,
    this.shadow = true,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final double radius;

  /// 模糊半径，越大越“毛”。
  final double blur;

  final EdgeInsetsGeometry? padding;

  /// 覆盖填充透明度；不传则用主题里的玻璃色。
  final double? opacity;

  final Color? borderColor;
  final bool shadow;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    final Color fill = opacity == null
        ? t.glassFill
        : t.glassFill.withValues(alpha: opacity!.clamp(0.0, 1.0).toDouble());
    final BorderRadius shape = BorderRadius.circular(radius);

    Widget content = Padding(
      padding: padding ?? EdgeInsets.zero,
      child: child,
    );

    content = ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: shape,
            border: Border.all(color: borderColor ?? t.glassBorder, width: 1),
          ),
          child: content,
        ),
      ),
    );

    if (shadow) {
      content = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: shape,
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: t.shadow,
              blurRadius: 26,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: content,
      );
    }

    if (onTap == null && onLongPress == null) {
      return content;
    }

    return FtPressable(
      onTap: onTap,
      onLongPress: onLongPress,
      scale: 0.985,
      child: content,
    );
  }
}
