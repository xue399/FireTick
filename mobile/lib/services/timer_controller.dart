import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/task.dart';

/// 计时状态单独拎出来，这样面板关掉后小窗还能继续走。
class TimerController extends ChangeNotifier {
  TimerController() {
    _total = const Duration(minutes: 25);
    _remaining = _total;
  }

  late Duration _total;
  late Duration _remaining;
  bool _running = false;
  DateTime? _deadline;

  /// 这次倒计时"连"的是哪条任务（从任务拖到时钟 / 点行内的计时按钮开始）。
  ///
  /// 专注模式要把它显示出来，所以这里保留一条弱关联：任务被删了也只是
  /// 少一段文字，不影响计时本身。
  Task? _linkedTask;

  /// 结束时刻。倒计时一律按「结束时刻 - 现在」算剩余，
  /// 这样应用被系统限频/切后台再回来时不会越走越慢。
  DateTime? _endAt;
  Timer? _ticker;

  /// 倒计时走到 0 时回调一次（页面用它做震动 + 提示）。
  VoidCallback? onFinished;

  Duration get total => _total;
  Duration get remaining => _remaining;
  bool get running => _running;
  DateTime? get deadline => _deadline;

  /// 这次倒计时关联的任务；手动拨表盘起的计时为 null。
  Task? get linkedTask => _linkedTask;

  /// 本轮倒计时的结束时刻（没在跑时为 null），系统通知按它排期。
  DateTime? get endAt => _running ? _endAt : null;

  /// 剩余超过 12 小时时表盘左上角要显示日期。
  bool get needsDate => _deadline != null && _remaining.inHours > 12;

  String get dateBadge {
    final due = _deadline;
    if (due == null) {
      return '';
    }
    final now = DateTime.now();
    final mm = due.month.toString().padLeft(2, '0');
    final dd = due.day.toString().padLeft(2, '0');
    return due.year == now.year ? '$mm-$dd' : '${due.year}-$mm-$dd';
  }

  String get label => format(_remaining);

  static String format(Duration value) {
    final seconds = value.inSeconds < 0 ? 0 : value.inSeconds;
    final h = (seconds ~/ 3600).toString().padLeft(2, '0');
    final m = ((seconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  void setDuration(Duration value) {
    _ticker?.cancel();
    // 表盘可以拨到 0，但 0 没法倒计时；下限给 1 秒（不是 1 分钟，
    // 否则表盘拨到 00:00:00 会突然跳成 00:01:00）
    _total = value <= Duration.zero ? const Duration(seconds: 1) : value;
    _remaining = _total;
    _running = false;
    _deadline = null;
    _endAt = null;
    _linkedTask = null;
    notifyListeners();
  }

  /// 按某个截止时间开始倒计时（[task] 是这条截止时间所属的任务）。
  void startCountdownTo(DateTime target, {Task? task}) {
    final left = target.difference(DateTime.now());
    _deadline = target;
    _linkedTask = task;
    _total = left.isNegative ? const Duration(seconds: 1) : left;
    _remaining = left.isNegative ? Duration.zero : left;

    if (left.isNegative) {
      _running = false;
      _endAt = null;
      _ticker?.cancel();
      notifyListeners();
      return;
    }

    _start();
  }

  void toggle() {
    if (_running) {
      _pause();
      return;
    }

    if (_remaining <= Duration.zero) {
      _remaining = _total;
    }
    _start();
  }

  void reset() {
    _ticker?.cancel();
    _running = false;
    _remaining = _total;
    _deadline = null;
    _endAt = null;
    _linkedTask = null;
    notifyListeners();
  }

  void _start() {
    _running = true;
    _endAt = DateTime.now().add(_remaining);
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      final DateTime? end = _endAt;
      if (end == null) {
        timer.cancel();
        return;
      }

      final Duration left = end.difference(DateTime.now());
      _remaining = left.isNegative ? Duration.zero : left;
      if (_remaining <= Duration.zero) {
        _remaining = Duration.zero;
        _running = false;
        _endAt = null;
        timer.cancel();
        onFinished?.call();
      }
      notifyListeners();
    });
    notifyListeners();
  }

  void _pause() {
    _running = false;
    _endAt = null;
    _ticker?.cancel();
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}
