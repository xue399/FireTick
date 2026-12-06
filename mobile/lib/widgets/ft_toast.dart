import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';

/// 轻提示上可选的按钮（撤销）。
class FtToastAction {
  const FtToastAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;
}

/// 轻提示：从底部上浮 12px 淡入，到时自动消失。
///
/// 用 Overlay 而不是 SnackBar，避免底部被 SnackBar 顶起、也避免它盖住
/// 计时小窗。
class FtToast {
  const FtToast._();

  static OverlayEntry? _current;

  static void show(
    BuildContext context,
    String message, {
    FtToastAction? action,
    Duration duration = FtMotion.toast,
    double bottomInset = 0,
  }) {
    final OverlayState? overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) {
      return;
    }

    dismiss();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (BuildContext overlayContext) => _ToastView(
        message: message,
        action: action,
        duration: duration,
        bottomInset: bottomInset,
        onDone: () {
          if (entry.mounted) {
            entry.remove();
          }
          if (identical(_current, entry)) {
            _current = null;
          }
        },
      ),
    );
    _current = entry;
    overlay.insert(entry);
  }

  /// 当前这条要退出时调用的回调（由 [_ToastViewState] 注册），
  /// 这样 [dismiss] 也能走完淡出，而不是硬删。
  static VoidCallback? _exitCurrent;

  static void dismiss() {
    final VoidCallback? exit = _exitCurrent;
    _exitCurrent = null;
    _current = null;
    if (exit != null) {
      exit();
    }
  }
}

class _ToastView extends StatefulWidget {
  const _ToastView({
    required this.message,
    required this.duration,
    required this.onDone,
    this.action,
    this.bottomInset = 0,
  });

  final String message;
  final Duration duration;
  final VoidCallback onDone;
  final FtToastAction? action;

  /// 额外的底部抬升（比如底部计时坞打开时）。
  final double bottomInset;

  @override
  State<_ToastView> createState() => _ToastViewState();
}

class _ToastViewState extends State<_ToastView> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: FtMotion.quick,
  );
  Timer? _timer;

  /// 注册给 [FtToast.dismiss] 的回调（同一个 tear-off 实例，便于 dispose 时比对）。
  late final VoidCallback _exitCallback = _beginExit;
  bool _exiting = false;

  @override
  void initState() {
    super.initState();
    FtToast._exitCurrent = _exitCallback;
    _controller.forward();
    _timer = Timer(widget.duration, _beginExit);
  }

  /// 淡出后再交给上层移除，别硬删。
  void _beginExit() {
    if (!mounted || _exiting) {
      return;
    }
    _exiting = true;
    _timer?.cancel();
    _controller.reverse().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    if (identical(FtToast._exitCurrent, _exitCallback)) {
      FtToast._exitCurrent = null;
    }
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    final double height = MediaQuery.of(context).size.height;
    final bool reduced = FtMotion.reduced(context);

    return Positioned(
      left: FtSpace.xxl,
      right: FtSpace.xxl,
      bottom: 88 + widget.bottomInset + MediaQuery.of(context).viewInsets.bottom,
      child: IgnorePointer(
        ignoring: widget.action == null,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (BuildContext context, Widget? child) {
            final double value = reduced
                ? 1
                : FtMotion.glide
                    .transform(_controller.value.clamp(0.0, 1.0).toDouble());
            return Opacity(
              opacity: value,
              child: Transform.translate(
                offset: Offset(0, (1 - value) * 12),
                child: child,
              ),
            );
          },
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 460, maxHeight: height * 0.5),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: EdgeInsets.fromLTRB(
                    FtSpace.lg,
                    widget.action == null ? FtSpace.md : FtSpace.sm,
                    widget.action == null ? FtSpace.lg : FtSpace.sm,
                    widget.action == null ? FtSpace.md : FtSpace.sm,
                  ),
                  decoration: BoxDecoration(
                    color: t.isDark ? const Color(0xFFF2EFE6) : const Color(0xFF232220),
                    borderRadius: BorderRadius.circular(FtRadius.full),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: t.shadow,
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: FtSpace.xs),
                          child: Text(
                            widget.message,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.3,
                              color: t.isDark ? const Color(0xFF232220) : const Color(0xFFF2EFE6),
                            ),
                          ),
                        ),
                      ),
                      if (widget.action != null) ...<Widget>[
                        const SizedBox(width: FtSpace.sm),
                        _ToastActionButton(
                          action: widget.action!,
                          foreground: t.accent,
                        ),
                      ],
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

class _ToastActionButton extends StatelessWidget {
  const _ToastActionButton({required this.action, required this.foreground});

  final FtToastAction action;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        FtToast.dismiss();
        action.onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: FtSpace.md, vertical: FtSpace.xs),
        child: Text(
          action.label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: foreground,
          ),
        ),
      ),
    );
  }
}
