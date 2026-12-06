import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';

/// 输入区：一个圆角卡片里放 前导图标 + 输入框 + 后缀（通常是 [FtOrb] 发送键）。
///
/// 聚焦不是"什么也没发生"：描边从 `line` 过渡到强调色、投影一起加深（160ms）。
/// 用 [DecoratedBoxTransition] 而不是 `AnimatedContainer`——后者每帧会重建
/// 整棵子树，`TextField` 跟着重建容易掉输入法状态。
class FtField extends StatefulWidget {
  const FtField({
    super.key,
    required this.controller,
    required this.hint,
    this.focusNode,
    this.onSubmitted,
    this.onChanged,
    this.leading,
    this.trailing,
    this.maxLines = 1,
    this.minLines,
    this.textInputAction = TextInputAction.done,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hint;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final Widget? leading;
  final Widget? trailing;
  final int maxLines;
  final int? minLines;
  final TextInputAction textInputAction;
  final bool autofocus;

  @override
  State<FtField> createState() => _FtFieldState();
}

class _FtFieldState extends State<FtField> with SingleTickerProviderStateMixin {
  late final AnimationController _focus = AnimationController(
    vsync: this,
    duration: FtMotion.quick,
  );

  /// 调用方没给 FocusNode 时自己管一个。
  final FocusNode _internalFocus = FocusNode();

  FocusNode get _focusNode => widget.focusNode ?? _internalFocus;
  FocusNode? _listening;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    _bind();
    if (_focusNode.hasFocus) {
      _focus.value = 1;
    }
  }

  void _bind() {
    if (identical(_listening, _focusNode)) {
      return;
    }
    _listening?.removeListener(_onFocusChanged);
    _listening = _focusNode..addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant FtField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      _bind();
    }
  }

  void _onFocusChanged() {
    if (FtMotion.reduced(context)) {
      _focus.value = _focusNode.hasFocus ? 1 : 0;
      return;
    }
    if (_focusNode.hasFocus) {
      _focus.forward();
    } else {
      _focus.reverse();
    }
  }

  @override
  void dispose() {
    _listening?.removeListener(_onFocusChanged);
    _focus.dispose();
    _internalFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    final BorderRadius shape = BorderRadius.circular(FtRadius.lg);

    final BoxDecoration idle = BoxDecoration(
      color: t.surface,
      borderRadius: shape,
      border: Border.all(color: t.line, width: 1),
      boxShadow: <BoxShadow>[
        BoxShadow(color: t.shadow, blurRadius: 18, offset: const Offset(0, 6)),
      ],
    );
    final BoxDecoration focused = BoxDecoration(
      color: t.surface,
      borderRadius: shape,
      border: Border.all(color: t.accent.withValues(alpha: 0.55), width: 1),
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: t.accent.withValues(alpha: 0.10),
          blurRadius: 20,
          offset: const Offset(0, 6),
        ),
      ],
    );

    final Animation<Decoration> decoration = DecorationTween(begin: idle, end: focused)
        .animate(CurvedAnimation(parent: _focus, curve: FtMotion.enterCurve));

    return DecoratedBoxTransition(
      decoration: decoration,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          widget.leading == null ? FtSpace.lg : FtSpace.md,
          FtSpace.xs,
          FtSpace.xs,
          FtSpace.xs,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            if (widget.leading != null) ...<Widget>[
              widget.leading!,
              const SizedBox(width: FtSpace.sm),
            ],
            Expanded(
              child: TextField(
                controller: widget.controller,
                focusNode: _focusNode,
                autofocus: widget.autofocus,
                maxLines: widget.maxLines,
                minLines: widget.minLines,
                textInputAction: widget.textInputAction,
                onSubmitted: widget.onSubmitted,
                onChanged: widget.onChanged,
                cursorColor: t.accent,
                cursorWidth: 1.6,
                style: FtType.body(t.ink),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: FtSpace.md),
                  hintText: widget.hint,
                  hintStyle: FtType.body(t.inkFaint),
                ),
              ),
            ),
            if (widget.trailing != null) ...<Widget>[
              const SizedBox(width: FtSpace.sm),
              widget.trailing!,
            ],
          ],
        ),
      ),
    );
  }
}
