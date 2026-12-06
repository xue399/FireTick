import 'dart:ui' show FontFeature;

import 'package:flutter/widgets.dart';

/// 字号与字重：五档（display / title / body / caption / mono）。
///
/// 字体策略：
/// - 中文优先 MiSans，数字优先 GeistMono；
/// - 两个字体文件是可选的资源，见 `assets/fonts/README.md`：
///   没放字体时 [fontFamilyFallback] 里的名字会被系统忽略，界面退回系统字体，
///   不会崩，只是观感差一档；
/// - 数字等宽不依赖任何字体文件：所有数字样式都带
///   [FontFeature.tabularFigures]，系统字体本身就支持，时间/计数不会左右跳。
class FtType {
  const FtType._();

  /// 中文字体族回退链。
  static const List<String> cnFallback = <String>[
    'MiSans',
    'Noto Sans SC',
    'PingFang SC',
    'Source Han Sans SC',
  ];

  /// 数字/等宽字体族回退链。
  static const List<String> monoFallback = <String>[
    'GeistMono',
    'JetBrains Mono',
    'Roboto Mono',
    'Menlo',
  ];

  /// 大标题：页面主问句。
  static TextStyle display(Color color) => TextStyle(
        fontSize: 30,
        height: 1.18,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        color: color,
        fontFamilyFallback: cnFallback,
      );

  /// 区块标题、抽屉标题、顶栏标题。
  static TextStyle title(Color color) => TextStyle(
        fontSize: 17,
        height: 1.25,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: color,
        fontFamilyFallback: cnFallback,
      );

  /// 正文：任务标题、按钮文字。
  static TextStyle body(Color color) => TextStyle(
        fontSize: 15,
        height: 1.35,
        fontWeight: FontWeight.w400,
        color: color,
        fontFamilyFallback: cnFallback,
      );

  /// 辅助说明、日期、定时小字。
  static TextStyle caption(Color color) => TextStyle(
        fontSize: 12,
        height: 1.3,
        fontWeight: FontWeight.w400,
        color: color,
        fontFamilyFallback: cnFallback,
      );

  /// 等宽数字：时间、计数、进度百分比。
  ///
  /// [size] 默认 40（表盘中间那串），[weight] 默认 w600。
  static TextStyle mono(
    Color color, {
    double size = 40,
    FontWeight weight = FontWeight.w600,
    double letterSpacing = 0.6,
  }) =>
      TextStyle(
        fontSize: size,
        height: 1.05,
        fontWeight: weight,
        letterSpacing: letterSpacing,
        color: color,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        fontFamilyFallback: monoFallback,
      );
}
