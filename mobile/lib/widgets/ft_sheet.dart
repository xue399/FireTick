import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';

/// 统一底部抽屉的入口：圆角 + 拖动条 + 遮罩淡入。
///
/// 遮罩跟着路由动画一起淡入（`barrierColor` 的 alpha 由弹入动画驱动），
/// 所以不需要额外做一层 mask。
Future<T?> showFtSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool glass = false,
  bool dismissible = true,
  EdgeInsets padding = const EdgeInsets.fromLTRB(FtSpace.xl, FtSpace.xs, FtSpace.xl, FtSpace.xxl),
  String? title,
  double maxHeightFactor = 0.92,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    isDismissible: dismissible,
    enableDrag: dismissible,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.46),
    sheetAnimationStyle: const AnimationStyle(
      duration: FtMotion.sheetIn,
      reverseDuration: FtMotion.sheetOut,
    ),
    builder: (BuildContext sheetContext) => FtSheet(
      glass: glass,
      title: title,
      padding: padding,
      maxHeightFactor: maxHeightFactor,
      child: builder(sheetContext),
    ),
  );
}

/// 抽屉内容容器：顶部圆角、拖动条、可选标题，内容超高时可滚动。
class FtSheet extends StatelessWidget {
  const FtSheet({
    super.key,
    required this.child,
    this.title,
    this.padding = const EdgeInsets.fromLTRB(FtSpace.xl, FtSpace.xs, FtSpace.xl, FtSpace.xxl),
    this.glass = false,
    this.showHandle = true,
    this.maxHeightFactor = 0.92,
  });

  final Widget child;
  final String? title;
  final EdgeInsets padding;
  final bool glass;
  final bool showHandle;
  final double maxHeightFactor;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    final MediaQueryData media = MediaQuery.of(context);
    // 键盘弹出时整块上移，而不是只把滚动余量变大
    final double keyboard = media.viewInsets.bottom;
    final double available = media.size.height - media.padding.top - keyboard;
    final double limit = available > 0 ? available : media.size.height;
    final double maxHeight =
        (media.size.height * maxHeightFactor).clamp(0.0, limit).toDouble();

    final BorderRadius shape = const BorderRadius.vertical(
      top: Radius.circular(FtRadius.lg),
    );

    Widget body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (showHandle)
          const Padding(
            padding: EdgeInsets.only(top: FtSpace.sm, bottom: FtSpace.md),
            child: Center(child: _SheetHandle()),
          ),
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(FtSpace.xl, 0, FtSpace.xl, FtSpace.xs),
            child: Text(title!, style: FtType.title(t.ink)),
          ),
        Flexible(
          child: SingleChildScrollView(
            padding: padding,
            child: child,
          ),
        ),
      ],
    );

    // 注意：圆角只能配均匀边框，所以「圆角裁剪」和「顶部 1px 线」拆成两层。
    final Color fill = glass ? t.glassFill : t.surface;
    final Color topLine = glass
        ? t.glassBorder
        : (t.isDark ? t.line : t.divider);

    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: shape,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: topLine, width: 1),
          ),
        ),
        child: body,
      ),
    );

    surface = ClipRRect(
      borderRadius: shape,
      child: glass
          ? BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: surface,
            )
          : surface,
    );

    return AnimatedPadding(
      duration: FtMotion.sheet,
      curve: FtMotion.enterCurve,
      padding: EdgeInsets.only(bottom: keyboard),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: surface,
      ),
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    return Container(
      width: 36,
      height: 4,
      decoration: BoxDecoration(
        color: t.inkFaint.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(FtRadius.full),
      ),
    );
  }
}
