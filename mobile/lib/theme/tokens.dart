import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/animation.dart' show Cubic, Curve, Curves;
import 'package:flutter/widgets.dart' show BuildContext, MediaQuery;

/// FireTick 的配色令牌，与桌面版 Themes/*.xaml 保持一致的数据，
/// 桌面改了颜色，这里跟着改。
///
/// 阶段 0 在原有配色上补齐了语义色：
/// - [surfaceRaised]：玻璃/浮起面的底色（比 surface 更靠前一层）
/// - [divider]：分隔线（比 line 更轻，用于轨道、发丝线）
/// - [success] / [warning]：状态色
/// - [glassFill] / [glassBorder]：玻璃拟态的填充与描边
/// - [shadow]：统一的投影颜色
class Tint {
  const Tint({
    required this.bg,
    required this.surface,
    required this.surfaceRaised,
    required this.ink,
    required this.inkSoft,
    required this.inkFaint,
    required this.line,
    required this.divider,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.success,
    required this.warning,
    required this.glassFill,
    required this.glassBorder,
    required this.shadow,
    required this.isDark,
  });

  /// 页面底色。
  final Color bg;

  /// 卡片 / 输入框底色。
  final Color surface;

  /// 浮起一层（玻璃、抽屉内部）。
  final Color surfaceRaised;

  final Color ink;
  final Color inkSoft;
  final Color inkFaint;

  /// 1px 描边。
  final Color line;

  /// 更轻的分隔线 / 轨道底色。
  final Color divider;

  /// 陶土橙：勾选、进度、主按钮。
  final Color accent;

  /// 浅强调底（重要标签、选中胶囊）。
  final Color accentSoft;

  /// 强调色上的文字色。
  final Color onAccent;

  final Color success;
  final Color warning;

  /// 玻璃底色（已带透明度）。
  final Color glassFill;

  /// 玻璃高光描边（已带透明度）。
  final Color glassBorder;

  /// 投影颜色（已带透明度）。
  final Color shadow;

  final bool isDark;

  static const light = Tint(
    bg: Color(0xFFF5F4EF),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFFBF9F3),
    ink: Color(0xFF1F1E1D),
    inkSoft: Color(0xFF6B6A66),
    inkFaint: Color(0xFF9A968C),
    line: Color(0xFFE7E3D9),
    divider: Color(0xFFEDE9DF),
    accent: Color(0xFFD97757),
    accentSoft: Color(0xFFF7E8E1),
    onAccent: Color(0xFFFFFFFF),
    success: Color(0xFF5F8C6A),
    warning: Color(0xFFC9843A),
    glassFill: Color(0xD6FFFFFF),
    glassBorder: Color(0xB3FFFFFF),
    shadow: Color(0x14000000),
    isDark: false,
  );

  static const dark = Tint(
    bg: Color(0xFF1B1A17),
    surface: Color(0xFF232220),
    surfaceRaised: Color(0xFF2A2825),
    ink: Color(0xFFF2EFE6),
    inkSoft: Color(0xFFB4AEA1),
    inkFaint: Color(0xFF7E796E),
    line: Color(0xFF35322C),
    divider: Color(0xFF2E2B26),
    accent: Color(0xFFE08A6B),
    accentSoft: Color(0xFF3A2C25),
    onAccent: Color(0xFF1E1C19),
    success: Color(0xFF7FB08C),
    warning: Color(0xFFE0A35F),
    glassFill: Color(0xB3232220),
    glassBorder: Color(0x1FFFFFFF),
    shadow: Color(0x38000000),
    isDark: true,
  );
}

/// 间距令牌：4 的倍数，页面与组件只从这里取数字。
abstract final class FtSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
}

/// 圆角令牌。
abstract final class FtRadius {
  static const double xs = 6;
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 20;
  static const double full = 999;
}

/// 动效令牌。原则：安静、短、跟手。
///
/// - 反馈类（按压、勾选、轻提示）≤ 160ms，快到「感觉不到在等」；
/// - 结构类（胶囊落位、抽屉、折叠）240–340ms，慢到「看得出从哪来」；
/// - 环境类（呼吸、启动揭示）> 480ms，慢到「不打扰」。
///
/// 系统开了「移除动画」时，用 [FtMotion.of] 取的时长会变成 0。
abstract final class FtMotion {
  /// 按下：一帧内就要有反应。
  static const Duration press = Duration(milliseconds: 90);

  /// 淡入淡出、文字粗细交叉、图标切换。
  static const Duration quick = Duration(milliseconds: 160);

  /// 位置插值、列表项进出、勾选。
  static const Duration enter = Duration(milliseconds: 240);

  /// 高度有变化的折叠展开：慢一拍才不「啪」一下。
  static const Duration collapse = Duration(milliseconds: 280);

  /// 「描边长出来」这类：划线、对勾、进度。
  static const Duration stroke = Duration(milliseconds: 320);

  /// 胶囊变形、抽屉落位。
  static const Duration sheet = Duration(milliseconds: 340);

  /// 底部弹层进 / 出（`showModalBottomSheet` 只认时长）。
  static const Duration sheetIn = Duration(milliseconds: 380);
  static const Duration sheetOut = Duration(milliseconds: 260);

  /// 启动揭示。
  static const Duration reveal = Duration(milliseconds: 480);

  /// 退场：行被移除、面板收回。比 [enter] 短——退场要快，别让人等它走完。
  static const Duration exit = Duration(milliseconds: 200);

  /// 仪式：全 App 同一时刻只允许一段（"全部完成"、启动收尾）。
  /// 用到这个时长的地方必须是**一次性**的，不能进循环。
  static const Duration ceremony = Duration(milliseconds: 720);

  /// 轻提示停留时长。
  static const Duration toast = Duration(milliseconds: 2200);

  /// 环境呼吸。
  static const Duration breath = Duration(milliseconds: 2400);

  /// 首次出现的列表逐项错开，只错开前 [staggerLimit] 项。
  static const Duration stagger = Duration(milliseconds: 30);
  static const int staggerLimit = 8;

  /// 首次出现时上移的距离（逻辑像素）。
  static const double rise = 8;

  /// 标准缓动（M3 standard）。
  static const Curve std = Cubic(0.2, 0.0, 0.0, 1.0);

  /// 进场：快出慢停。
  static const Curve enterCurve = Cubic(0.05, 0.7, 0.1, 1.0);

  /// 退场：慢起快走。
  static const Curve exitCurve = Cubic(0.3, 0.0, 0.8, 0.15);

  /// 滑行：跟手之后落位的运动，长尾减速（胶囊、抽屉）。
  static const Curve glide = Cubic(0.32, 0.72, 0.0, 1.0);

  /// 弹层升起：快出、长尾减速，像有一点阻尼。
  static const Curve sheetRise = Cubic(0.2, 0.9, 0.25, 1.0);

  /// 按下：立刻给反馈，不弹。
  static const Curve pressCurve = Curves.easeOut;

  /// 松手回弹：会轻微越过 1 再落回（只能喂位移、缩放）。
  static final FtSpringCurve releaseCurve = FtSpringCurve(stiffness: 800, damping: 37);

  /// 落位：约 5% 过冲，给坞升起、行收起、圆角落下用。比 [releaseCurve] 沉一点。
  static final FtSpringCurve overshoot = FtSpringCurve(stiffness: 420, damping: 28);

  /// 胶囊滑块落位：约 3% 回弹，眼睛能看出一点点。
  static final FtSpringCurve thumbCurve = FtSpringCurve(stiffness: 600, damping: 37);

  /// 松手回弹的时长：按压只挪 3%，按弹簧自然长度跑会「松手发黏」，
  /// 压到 [quick] 才够脆。
  static const Duration release = quick;

  /// 胶囊落位时长（与 thumbCurve 停稳的时间一致）。
  static final Duration thumb = thumbCurve.duration;

  /// 启动揭示的橙色圆扩散。
  static const Duration launch = Duration(milliseconds: 620);

  /// 按压缩放：按下缩到 [pressScale]。
  static const double pressScale = 0.97;

  /// 列表入场错开的延迟（超过 [staggerLimit] 的项不再往后排）。
  static Duration staggerFor(int index) =>
      stagger * (index < 0 ? 0 : (index > staggerLimit ? staggerLimit : index));

  /// 系统是否要求减少动画。
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// 调试用的全局时长倍率（1 = 原速；>1 更慢）。改它可以在真机上慢放看清每一帧，
  /// 正式界面里恒为 1，不参与任何持久化。
  static double timeScale = 1;

  /// 按系统设置取时长：要求减少动画时返回 [Duration.zero]。
  ///
  /// 走 [timeScale] 是为了「慢放看清每一帧」的调试场景；正式运行倍率恒为 1。
  static Duration of(BuildContext context, Duration duration) {
    if (reduced(context)) {
      return Duration.zero;
    }
    if (timeScale == 1) {
      return duration;
    }
    return Duration(microseconds: (duration.inMicroseconds * timeScale).round());
  }

  /// 拉过头时的橡皮筋：手指拉出 [x]，东西只走这么多，越拉越沉、不会超过 [limit]。
  static double rubberBand(double x, {double limit = 44}) {
    if (x == 0) {
      return 0;
    }
    final double sign = x.isNegative ? -1 : 1;
    final double pull = x.abs();
    return sign * (1 - 1 / (pull * 0.55 / limit + 1)) * limit;
  }
}

/// 把弹簧换算成曲线，给只认「曲线 + 时长」的隐式动画（`AnimatedPositioned`、
/// `AnimatedScale`、`AnimationStyle`）用。
///
/// 阻尼比 < 1 时取值会超过 1：只能喂给位移和缩放，**不能喂透明度**。
class FtSpringCurve extends Curve {
  FtSpringCurve({
    this.mass = 1,
    this.stiffness = 500,
    this.damping = 36,
    double within = 0.002,
  })  : assert(mass > 0, '质量必须大于 0'),
        assert(stiffness > 0, '刚度必须大于 0'),
        assert(damping >= 0, '阻尼不能是负数'),
        _seconds = _settleSeconds(mass, stiffness, damping, within);

  final double mass;
  final double stiffness;
  final double damping;

  /// 画面停稳所需的秒数。
  final double _seconds;

  /// 配套的动画时长（至少一帧多，最多 0.9s，防极端参数把动画做成瞬跳或永动）。
  Duration get duration => Duration(
        microseconds: (_seconds * Duration.microsecondsPerSecond)
            .round()
            .clamp(16000, 900000),
      );

  /// 阻尼比：1 是不回弹，< 1 会过冲，> 1 会拖沓。
  double get dampingRatio => damping / (2 * math.sqrt(stiffness * mass));

  static double _omega(double mass, double stiffness) => math.sqrt(stiffness / mass);

  static double _position(double t, double omega0, double zeta) {
    if (zeta == 0) {
      // 完全不衰减：只能当成慢正弦，别让它算出 NaN
      return 1 - math.cos(omega0 * t);
    }
    if (zeta > 1) {
      // 过阻尼：两个实根，慢的那个决定尾巴
      final double root = omega0 * math.sqrt(zeta * zeta - 1);
      final double r1 = -zeta * omega0 + root;
      final double r2 = -zeta * omega0 - root;
      return 1 - (r2 * math.exp(r1 * t) - r1 * math.exp(r2 * t)) / (r2 - r1);
    }
    final double omegaD = omega0 * math.sqrt(1 - zeta * zeta);
    if ((1 - zeta).abs() < 1e-6 || omegaD == 0) {
      // 临界阻尼
      return 1 - (1 + omega0 * t) * math.exp(-omega0 * t);
    }
    final double decay = math.exp(-zeta * omega0 * t);
    return 1 -
        decay *
            (math.cos(omegaD * t) + (zeta * omega0 / omegaD) * math.sin(omegaD * t));
  }

  static double _settleSeconds(
    double mass,
    double stiffness,
    double damping,
    double within,
  ) {
    final double omega0 = _omega(mass, stiffness);
    final double zeta = damping / (2 * math.sqrt(stiffness * mass));
    const double step = 0.004;
    double last = step;
    for (double t = step; t < 4; t += step) {
      if ((_position(t, omega0, zeta) - 1).abs() > within) {
        last = t + step;
      }
    }
    return last;
  }

  @override
  double transformInternal(double t) {
    // 两端钉死，避免隐式动画停在略大于 1 的位置差几像素
    if (t <= 0) {
      return 0;
    }
    if (t >= 1) {
      return 1;
    }
    final double omega0 = _omega(mass, stiffness);
    final double zeta = dampingRatio;
    return _position(t * _seconds, omega0, zeta);
  }
}
