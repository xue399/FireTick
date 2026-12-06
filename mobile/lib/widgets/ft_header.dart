import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';

/// 顶栏：左标题 + 右侧图标组，高 52，玻璃底，滚动内容从下面穿过。
class FtHeader extends StatelessWidget {
  const FtHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions = const <Widget>[],
    this.glass = true,
    this.onTitleLongPress,
    this.titleWidget,
  });

  static const double height = 52;

  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;
  final bool glass;

  /// 长按标题：目前用来重播整段入场（桌面版是 F5）。
  final VoidCallback? onTitleLongPress;

  /// 自定义标题区（搜索框等）。给了就不再用 [title]。
  final Widget? titleWidget;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);

    Widget titleWidget = this.titleWidget ?? Text(title, style: FtType.title(t.ink));
    if (onTitleLongPress != null && this.titleWidget == null) {
      titleWidget = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: onTitleLongPress,
        child: titleWidget,
      );
    }

    final Widget row = Container(
      height: height,
      padding: const EdgeInsets.fromLTRB(FtSpace.xl, 0, FtSpace.md, 0),
      decoration: BoxDecoration(
        color: glass ? null : t.surface,
        border: Border(bottom: BorderSide(color: t.divider, width: 1)),
      ),
      child: Row(
        children: <Widget>[
          if (leading != null) ...<Widget>[
            leading!,
            const SizedBox(width: FtSpace.xs),
          ],
          // 自定义标题（搜索框）必须占满剩余宽度：TextField 在 Row 里不给
          // Expanded 会去抢无限宽，把右侧按钮顶出屏幕（点得到才怪）
          if (this.titleWidget != null)
            Expanded(child: titleWidget)
          else ...<Widget>[
            titleWidget,
            if (subtitle != null) ...<Widget>[
              const SizedBox(width: FtSpace.sm),
              Text(subtitle!, style: FtType.caption(t.inkFaint)),
            ],
            const Spacer(),
          ],
          ...actions,
        ],
      ),
    );

    if (!glass) {
      return row;
    }

    // 模糊层单独缓存：内容滚动时重算模糊，点按钮/换图标时不必重算
    return RepaintBoundary(
      child: ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: t.glassFill.withValues(alpha: t.isDark ? 0.55 : 0.62),
            ),
            child: row,
          ),
        ),
      ),
    );
  }
}
