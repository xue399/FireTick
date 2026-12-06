import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import 'ft_button.dart';

/// 左右滑动露出操作：右滑露出「完成」，左滑露出「删除」。
///
/// 替代原来 Dismissible 直接删掉的做法：滑开只是露出按钮，要真删/真完成
/// 得再点一下，误触也不会丢数据。
class FtSwipeRow extends StatefulWidget {
  const FtSwipeRow({
    super.key,
    required this.child,
    this.onDelete,
    this.deleteLabel = '删除',
    this.onComplete,
    this.completeLabel = '完成',
    this.actionWidth = 92,
  });

  final Widget child;

  /// 为 null 时不启用左滑。
  final VoidCallback? onDelete;
  final String deleteLabel;

  /// 为 null 时不启用右滑。
  final VoidCallback? onComplete;
  final String completeLabel;

  final double actionWidth;

  @override
  State<FtSwipeRow> createState() => _SwipeRowState();
}

class _SwipeRowState extends State<FtSwipeRow> with SingleTickerProviderStateMixin {
  /// -1 = 右侧动作完全露出（右滑），0 = 关闭，1 = 左侧动作完全露出（左滑）。
  ///
  /// `value: 0` 不能省：AnimationController 的初值默认是 lowerBound，
  /// 少了它每行一开始就是「已滑开」状态。
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: FtMotion.enter,
    lowerBound: -1,
    upperBound: 1,
    value: 0,
  );

  bool get _hasDelete => widget.onDelete != null;
  bool get _hasComplete => widget.onComplete != null;
  bool get _enabled => _hasDelete || _hasComplete;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _close() => _controller.animateTo(0, duration: FtMotion.of(context, FtMotion.enter), curve: FtMotion.glide);

  /// 起手时的位置（用来判断「本来已经滑开」）。
  double _startValue = 0;

  void _settle(double velocity) {
    final double value = _controller.value;
    final double start = _startValue;
    final bool wasOpen = start.abs() >= 0.5;

    // 0) 本来已经滑开，现在反向甩回来了：直接关，别再把原来那侧弹回去
    if (wasOpen &&
        velocity * start.sign > 300 &&
        value.abs() < start.abs() - 0.1) {
      _close();
      return;
    }

    // 1) 拖过一半：按方向定（这一半也是「只回位、不露出对面按钮」的中间区间）
    if (value >= 0.5) {
      if (_hasDelete) {
        _controller.animateTo(1, duration: FtMotion.of(context, FtMotion.enter), curve: FtMotion.glide);
      } else {
        _close();
      }
      return;
    }
    if (value <= -0.5) {
      if (_hasComplete) {
        _controller.animateTo(-1, duration: FtMotion.of(context, FtMotion.enter), curve: FtMotion.glide);
      } else {
        _close();
      }
      return;
    }

    // 2) 没到一半但甩得很快：还要求确实在往那一侧走（value 已经偏过去），
    //    否则从「删除」反向轻扫一下就会误开「完成」
    if (velocity <= -1000 && value >= 0.3 && _hasDelete) {
      _controller.animateTo(1, duration: FtMotion.of(context, FtMotion.enter), curve: FtMotion.glide);
      return;
    }
    if (velocity >= 1000 && value <= -0.3 && _hasComplete) {
      _controller.animateTo(-1, duration: FtMotion.of(context, FtMotion.enter), curve: FtMotion.glide);
      return;
    }

    // 3) 其余一律回位
    _close();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (widget.actionWidth <= 0) {
      return;
    }
    final double delta = details.primaryDelta ?? 0;
    _controller.value =
        (_controller.value - delta / widget.actionWidth).clamp(-1.0, 1.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double value = _controller.value.clamp(-1.0, 1.0).toDouble();
        final double startReveal = value < 0 ? -value * widget.actionWidth : 0;
        final double endReveal = value > 0 ? value * widget.actionWidth : 0;

        return Stack(
          children: <Widget>[
            if (_hasComplete)
              Positioned.fill(
                child: ClipRect(
                  clipper: _RevealClipper(side: _Side.start, revealed: startReveal),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _buildAction(complete: true),
                  ),
                ),
              ),
            if (_hasDelete)
              Positioned.fill(
                child: ClipRect(
                  clipper: _RevealClipper(side: _Side.end, revealed: endReveal),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _buildAction(complete: false),
                  ),
                ),
              ),
            GestureDetector(
              // translucent 而不是 opaque：这一层自己也要进手势竞技场（这样行内
              // 空白处也能起手），但它不能"吃掉"命中——划开后露出的删除/完成
              // 按钮在这层下面，opaque 会让它们点不到。
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: _enabled
                  ? (_) => _startValue = _controller.value
                  : null,
              onHorizontalDragUpdate: _enabled ? _onDragUpdate : null,
              onHorizontalDragEnd:
                  _enabled ? (DragEndDetails details) => _settle(details.primaryVelocity ?? 0) : null,
              onHorizontalDragCancel: _enabled ? _close : null,
              child: Transform.translate(
                offset: Offset(-value * widget.actionWidth, 0),
                child: Stack(
                  children: <Widget>[
                    child!,
                    if (value.abs() > 0.02)
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _close,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
      child: widget.child,
    );
  }

  Widget _buildAction({required bool complete}) {
    final t = FtTheme.of(context);
    final Color color = complete ? t.success : t.accent;

    return SizedBox(
      width: widget.actionWidth,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: FtSpace.xxs,
          horizontal: FtSpace.xs,
        ),
        child: FtPressable(
          scale: 0.95,
          onTap: () {
            _close();
            if (complete) {
              widget.onComplete?.call();
            } else {
              widget.onDelete?.call();
            }
          },
          child: Container(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(FtRadius.md),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    complete ? Icons.check_rounded : Icons.delete_outline,
                    size: 19,
                    color: t.onAccent,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    complete ? widget.completeLabel : widget.deleteLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: t.onAccent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _Side { start, end }

/// 只画「已经露出来」的那一条，避免按钮从行文字底下透出来。
class _RevealClipper extends CustomClipper<Rect> {
  _RevealClipper({required this.side, required this.revealed});

  final _Side side;
  final double revealed;

  @override
  Rect getClip(Size size) {
    final double width = revealed.clamp(0.0, size.width).toDouble();
    return side == _Side.start
        ? Rect.fromLTWH(0, 0, width, size.height)
        : Rect.fromLTWH(size.width - width, 0, width, size.height);
  }

  @override
  bool shouldReclip(_RevealClipper oldClipper) =>
      oldClipper.revealed != revealed || oldClipper.side != side;
}
