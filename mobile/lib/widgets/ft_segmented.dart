import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../services/haptics.dart';
import '../theme/ft_theme.dart';
import '../theme/tokens.dart';

/// 分段控件的一项。
class FtSegment<T> {
  const FtSegment({required this.value, required this.label, this.count});

  final T value;
  final String label;

  /// 右侧计数，数字用等宽。
  final int? count;

  String get display => count == null ? label : '$label $count';
}

/// 筛选分段控件：一条胶囊轨道，选中项是一颗会滑动的胶囊。
///
/// 动效按「跟手 → 落位」来做：
/// - 按住轨道左右拖，胶囊**逐帧 1:1 跟手**（拖动态直接用 `Positioned`，
///   不经过隐式动画，所以没有一帧延迟）；
/// - 拖出两端按橡皮筋衰减（最多探出 3px，约一个内边距），松手弹回；
/// - 每跨过一段轻震一次；松手按最近的段吸附，落位用弹簧曲线（约 340ms、3% 回弹）；
/// - 滑块压住的那一段在拖动过程中就变成选中态（粗细 / 颜色 160ms 交叉淡入）；
/// - 系统要求减少动画时直接跳位。
class FtSegmented<T> extends StatefulWidget {
  const FtSegmented({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    this.height = 38,
  });

  final List<FtSegment<T>> items;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  State<FtSegmented<T>> createState() => _FtSegmentedState<T>();
}

class _FtSegmentedState<T> extends State<FtSegmented<T>>
    with SingleTickerProviderStateMixin {
  /// 轨道内边距：胶囊与轨道四周留同样的空隙。
  static const double _inset = 3;

  /// 拖动中胶囊的左边缘（已做橡皮筋衰减）；静止时为 null。
  double? _dragLeft;

  /// 拖动速度带来的拉伸（0–0.14）：甩得越快，胶囊越长越扁，像被拖着走。
  double _stretch = 0;

  /// 拖动中手指累计位移（**未衰减**）：橡皮筋必须拿它算，否则越界后往回缩。
  double _dragRaw = 0;

  /// 上一次轻震时滑块压在第几段上。
  int _tickIndex = 0;

  /// 松手后的落位动画。
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: FtMotion.thumb,
  );
  double _fromLeft = 0;
  double _toLeft = 0;
  double _fromWidth = 0;
  double _toWidth = 0;

  /// 量宽缓存：只在文案或可用宽度变了时重算，拖动时不再每帧 layout。
  String _cachedKey = '';
  List<double> _cachedWidths = const <double>[];

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    final List<String> labels = <String>[
      for (final FtSegment<T> item in widget.items) item.display,
    ];

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double available =
            constraints.maxWidth.isFinite ? constraints.maxWidth - _inset * 2 : 0;
        final List<double> widths = _widths(labels, available);
        if (widths.isEmpty) {
          return const SizedBox.shrink();
        }

        int selected =
            widget.items.indexWhere((FtSegment<T> item) => item.value == widget.value);
        if (selected < 0) {
          selected = 0;
        }

        final List<double> lefts = <double>[];
        double cursor = _inset;
        for (int i = 0; i < widths.length; i++) {
          lefts.add(cursor);
          cursor += widths[i];
        }
        final double maxLeft = cursor - widths[selected];

        final double restLeft = lefts[selected];
        final bool dragging = _dragLeft != null;
        final int current =
            _segmentAt(_dragLeft ?? restLeft, widths[selected], widths);

        return SizedBox(
          height: widget.height,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (DragStartDetails details) {
              _tickIndex = _segmentAt(restLeft, widths[selected], widths);
              _dragRaw = restLeft;
              setState(() {
                _dragLeft = _rubber(_dragRaw, maxLeft);
                _stretch = 0;
              });
            },
            onHorizontalDragUpdate: (DragUpdateDetails details) {
              // 累计的是未衰减的手指位移，这样越界后往回拉也是跟手的
              _dragRaw += details.delta.dx;
              final double left = _rubber(_dragRaw, maxLeft);
              final int under = _segmentAt(left, widths[selected], widths);
              if (under != _tickIndex) {
                _tickIndex = under;
                FtHaptics.light();
              }
              // 手指移动得越快，胶囊被拉得越长
              final double speed = (details.delta.dx).abs() / 60;
              setState(() {
                _dragLeft = left;
                _stretch = speed.clamp(0.0, 0.14);
              });
            },
            onHorizontalDragEnd: (DragEndDetails details) =>
                _release(selected, widths, lefts, restLeft),
            onHorizontalDragCancel: () =>
                _release(selected, widths, lefts, restLeft, changeSelection: false),
            child: Container(
              padding: const EdgeInsets.all(_inset),
              decoration: BoxDecoration(
                color: t.isDark
                    ? t.surface.withValues(alpha: 0.55)
                    : t.divider.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(FtRadius.full),
                border: Border.all(color: t.isDark ? t.line : t.divider, width: 1),
              ),
              child: Stack(
                // 越界的那 3px 要露出来，不能被 Stack 默认的 hardEdge 裁掉
                clipBehavior: Clip.none,
                fit: StackFit.expand,
                children: <Widget>[
                  AnimatedBuilder(
                    animation: _settle,
                    builder: (BuildContext context, Widget? _) {
                      final double left = _currentLeft(restLeft);
                      final double width = _currentWidth(widths[selected]);
                      return Positioned(
                        left: left - _inset,
                        top: 0,
                        bottom: 0,
                        width: width,
                        child: AnimatedScale(
                          scale: dragging ? 1.02 : 1,
                          duration: FtMotion.of(context, FtMotion.quick),
                          curve: FtMotion.enterCurve,
                          child: Transform.scale(
                            // 只在拖动时拉长；松手回落
                            scaleX: 1 + _stretch,
                            scaleY: 1 - _stretch * 0.35,
                            child: _pill(t),
                          ),
                        ),
                      );
                    },
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (int i = 0; i < widget.items.length; i++)
                        SizedBox(
                          width: widths[i],
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _select(i, widths, lefts, selected),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: AnimatedDefaultTextStyle(
                                    duration: FtMotion.of(context, FtMotion.quick),
                                    curve: FtMotion.enterCurve,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight:
                                          i == current ? FontWeight.w600 : FontWeight.w500,
                                      color: i == current ? t.ink : t.inkSoft,
                                      fontFeatures: const <FontFeature>[
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    // 不换行、不折成竖排
                                    child: Text(
                                      labels[i],
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.visible,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// 点某一段：胶囊也从当前位置弹簧滑过去（不是瞬移）。
  void _select(int index, List<double> widths, List<double> lefts, int selected) {
    if (index == selected || index >= widget.items.length) {
      return;
    }
    FtHaptics.light();

    setState(() {
      _dragLeft = null;
      _stretch = 0;
      _fromLeft = lefts[selected];
      _toLeft = lefts[index];
      _fromWidth = widths[selected];
      _toWidth = widths[index];
    });
    _settle.forward(from: 0);

    widget.onChanged(widget.items[index].value);
  }

  /// 松手：按最近的段吸附，落位交给 [_settle]。
  ///
  /// [changeSelection] 为 false 时（手势被系统取消）只回弹到原位，不改选中。
  void _release(
    int selected,
    List<double> widths,
    List<double> lefts,
    double restLeft, {
    bool changeSelection = true,
  }) {
    final double from = _dragLeft ?? restLeft;
    final int target = changeSelection ? _nearest(from, widths[selected], widths) : selected;
    final double to = lefts[target];

    setState(() {
      _dragLeft = null;
      _stretch = 0;
      _fromLeft = from;
      _toLeft = to;
      _fromWidth = widths[selected];
      _toWidth = widths[target];
    });
    _settle.forward(from: 0);

    if (changeSelection && target != selected && target < widget.items.length) {
      FtHaptics.light();
      widget.onChanged(widget.items[target].value);
    }
  }

  double _currentLeft(double restLeft) {
    if (_dragLeft != null) {
      return _dragLeft!;
    }
    if (!_settle.isAnimating) {
      return restLeft;
    }
    final double t = FtMotion.thumbCurve.transform(_settle.value);
    return _fromLeft + (_toLeft - _fromLeft) * t;
  }

  double _currentWidth(double restWidth) {
    if (_dragLeft != null || !_settle.isAnimating) {
      return restWidth;
    }
    final double t = FtMotion.thumbCurve.transform(_settle.value);
    return _fromWidth + (_toWidth - _fromWidth) * t;
  }

  /// 静止的胶囊：底色 + 一点投影。
  Widget _pill(Tint t) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.isDark ? t.surfaceRaised : t.surface,
        borderRadius: BorderRadius.circular(FtRadius.full),
        border: Border.all(color: t.isDark ? t.line : t.surface, width: 1),
        boxShadow: <BoxShadow>[
          BoxShadow(color: t.shadow, blurRadius: 6, offset: const Offset(0, 1)),
        ],
      ),
    );
  }

  /// 越界时按橡皮筋衰减：最多探出约一个内边距，既不飞出去也看得出「到了」。
  double _rubber(double raw, double maxLeft) {
    const double slack = _inset * 2;
    if (raw < _inset) {
      return _inset + FtMotion.rubberBand(raw - _inset, limit: slack);
    }
    if (raw > maxLeft) {
      return maxLeft + FtMotion.rubberBand(raw - maxLeft, limit: slack);
    }
    return raw.clamp(_inset, maxLeft).toDouble();
  }

  /// 滑块压在（中心落在）第几段上。
  int _segmentAt(double left, double width, List<double> widths) {
    final double center = left + width / 2;
    double cursor = _inset;
    for (int i = 0; i < widths.length; i++) {
      if (center < cursor + widths[i] || i == widths.length - 1) {
        return i;
      }
      cursor += widths[i];
    }
    return widths.length - 1;
  }

  /// 离滑块中心最近的一段。
  int _nearest(double left, double width, List<double> widths) {
    final double center = left + width / 2;
    double cursor = _inset;
    int best = 0;
    double bestDistance = double.infinity;
    for (int i = 0; i < widths.length; i++) {
      final double segmentCenter = cursor + widths[i] / 2;
      final double distance = (segmentCenter - center).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = i;
      }
      cursor += widths[i];
    }
    return best;
  }

  /// 量宽（带缓存）：拖动时每帧重建也不会重复 layout 文字。
  List<double> _widths(List<String> labels, double available) {
    // 系统字体缩放变化时宽度会变，缓存 key 里要带上缩放后的字号
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final String key = '${available.toStringAsFixed(2)}|${labels.join('|')}'
        '|${scaler.scale(13).toStringAsFixed(2)}';
    if (key == _cachedKey) {
      return _cachedWidths;
    }

    final List<double> widths = <double>[];
    for (final String label in labels) {
      final TextPainter painter = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widths.add(painter.width + 26);
      painter.dispose();
    }

    final double total = widths.fold<double>(0, (double sum, double width) => sum + width);
    List<double> result = widths;
    if (available > 0 && total > 0) {
      final double scale = available / total;
      if (scale >= 1) {
        final double extra = (available - total) / widths.length;
        result = widths.map((double width) => width + extra).toList();
      } else {
        result = widths.map((double width) => width * scale).toList();
      }
    }

    _cachedKey = key;
    _cachedWidths = result;
    return result;
  }
}
