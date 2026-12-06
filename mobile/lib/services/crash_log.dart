import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 极简崩溃记录：把未捕获异常追加到应用文档目录的 `crash.log`。
///
/// 下一次启动时会读出来弹窗给用户看（可复制），这样即使没有连 adb，
/// 也能拿到崩溃栈。记录失败一律静默，绝不影响主流程。
class CrashLog {
  CrashLog._();

  static const String _fileName = 'crash.log';

  static Future<File?> _file() async {
    try {
      final Directory dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}${Platform.pathSeparator}$_fileName');
    } catch (_) {
      return null;
    }
  }

  static Future<void> record(Object error, StackTrace stack) async {
    debugPrint('未捕获异常：$error\n$stack');
    try {
      final File? file = await _file();
      if (file == null) {
        return;
      }
      await file.writeAsString(
        '${DateTime.now().toIso8601String()}\n$error\n$stack\n\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {}
  }

  static Future<String?> read() async {
    try {
      final File? file = await _file();
      if (file == null || !file.existsSync()) {
        return null;
      }
      final String text = await file.readAsString();
      return text.trim().isEmpty ? null : text.trim();
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear() async {
    try {
      final File? file = await _file();
      if (file != null && file.existsSync()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
