import 'package:flutter/services.dart';

/// 触觉分级：不是所有动效都该震一下。
///
/// - [light]：跨段、落点、开关这类"手指路过"的反馈；
/// - [medium]：勾选完成、抽屉吸附这类"确认了一件事"；
/// - [heavy]：计时结束、"全部完成"这类"阶段结束了"。
///
/// 系统「减少动画」不影响触觉——它不是视觉动画；设备没有马达时由系统静默忽略。
abstract final class FtHaptics {
  /// 全局开关（设置里以后可以接上）。
  static bool enabled = true;

  static void light() {
    if (enabled) {
      HapticFeedback.selectionClick();
    }
  }

  static void medium() {
    if (enabled) {
      HapticFeedback.mediumImpact();
    }
  }

  static void heavy() {
    if (enabled) {
      HapticFeedback.heavyImpact();
    }
  }
}
