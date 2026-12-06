import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import 'ft_button.dart';

/// 统一行：固定最小行高、左右内边距，内容三栏（前导 / 主体 / 后缀）。
class FtListRow extends StatelessWidget {
  const FtListRow({
    super.key,
    required this.child,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.minHeight = 52,
    this.padding = const EdgeInsets.symmetric(horizontal: FtSpace.lg, vertical: FtSpace.md),
    this.divider = false,
  });

  /// 主体内容，自动撑满中间那一栏。
  final Widget child;

  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double minHeight;
  final EdgeInsets padding;

  /// 行底部是否带一条发丝分隔线。
  final bool divider;

  @override
  Widget build(BuildContext context) {
    Widget row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Padding(
        padding: padding,
        child: Row(
          children: <Widget>[
            if (leading != null) ...<Widget>[
              leading!,
              const SizedBox(width: FtSpace.md),
            ],
            Expanded(child: child),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: FtSpace.sm),
              trailing!,
            ],
          ],
        ),
      ),
    );

    if (divider) {
      row = DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: FtTheme.of(context).line, width: 1),
          ),
        ),
        child: row,
      );
    }

    return FtPressable(
      onTap: onTap,
      onLongPress: onLongPress,
      scale: 0.99,
      child: row,
    );
  }
}
