import 'package:flutter/services.dart';

/// 读取 Android 的「上次进程为什么退出」。
///
/// 走 `android_patch.py` 注入到 MainActivity 的 `firetick/diagnostics` 通道，
/// 底层是 Android 11+ 的 `ActivityManager.getHistoricalProcessExitReasons`：
/// 能拿到 Java 崩溃、原生崩溃（tombstone）和 ANR 的原因与堆栈，不需要 adb。
class ExitDiagnostics {
  ExitDiagnostics._();

  static const MethodChannel _channel = MethodChannel('firetick/diagnostics');

  /// 最近的退出记录（新的在前）。不支持的平台/版本返回空列表。
  static Future<List<Map<String, dynamic>>> exitReasons() async {
    try {
      final dynamic raw = await _channel.invokeMethod<dynamic>('exitReasons');
      if (raw is! List) {
        return const <Map<String, dynamic>>[];
      }
      return raw
          .whereType<Map>()
          .map((Map item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  /// Java/插件层最近一次未捕获异常的堆栈（读取后即删除）。
  static Future<String?> javaCrash() async {
    try {
      final dynamic text = await _channel.invokeMethod<dynamic>('javaCrash');
      if (text is String && text.trim().isNotEmpty) {
        return text.trim();
      }
    } catch (_) {}
    return null;
  }

  /// 启动阶段记录（Application/Activity/Dart 各阶段），用于判断崩溃停在哪一步。
  static Future<String?> startupLog() async {
    try {
      final dynamic text = await _channel.invokeMethod<dynamic>('startupLog');
      if (text is String && text.trim().isNotEmpty) {
        return text.trim();
      }
    } catch (_) {}
    return null;
  }

  /// 记一条启动阶段（Android 侧写文件，不依赖 Dart 的 IO）。
  static Future<void> note(String stage) async {
    try {
      await _channel.invokeMethod<dynamic>('note', <String, dynamic>{'stage': stage});
    } catch (_) {}
  }

  /// 把 ApplicationExitInfo.reason 翻成人话。
  static String reasonName(Object? reason) {
    switch (reason) {
      case 1:
        return '主动退出';
      case 2:
        return '被信号终止（原生崩溃）';
      case 3:
        return '内存不足';
      case 4:
        return 'Java 崩溃';
      case 5:
        return '原生崩溃';
      case 6:
        return 'ANR（无响应）';
      case 7:
        return '初始化失败';
      case 8:
        return '权限变更';
      case 9:
        return '资源使用过度';
      case 10:
        return '用户请求退出';
      case 11:
        return '用户停止';
      case 13:
        return '被系统冻结';
      default:
        return '未知原因';
    }
  }
}
