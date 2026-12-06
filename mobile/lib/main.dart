import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'pages/home_page.dart';
import 'services/crash_log.dart';
import 'services/exit_diagnostics.dart';
import 'services/store.dart';
import 'theme/ft_theme.dart';
import 'theme/tokens.dart';
import 'theme/type.dart';
import 'widgets/launch_reveal.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // 先把界面立起来，任何插件/文件读取都放到首帧之后：清后台重开时，
  // 启动阶段碰 path_provider / 通知通道最容易和 Activity 生命周期抢跑。
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    unawaited(CrashLog.record(
      details.exception,
      details.stack ?? StackTrace.current,
    ));
  };
  ui.PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    unawaited(CrashLog.record(error, stack));
    return true;
  };

  runApp(const FireTickApp());
  unawaited(ExitDiagnostics.note('dart-main'));
}

class FireTickApp extends StatefulWidget {
  const FireTickApp({super.key});

  @override
  State<FireTickApp> createState() => _FireTickAppState();
}

class _FireTickAppState extends State<FireTickApp>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _store = Store();

  /// 跟系统 / 浅色 / 深色。
  ThemeMode _mode = ThemeMode.system;

  /// 系统当前亮度（`_mode == system` 时用它）。
  late Brightness _platform = WidgetsBinding.instance.platformDispatcher.platformBrightness;

  /// 启动揭示：第一次冷启动播一次，播完写 state.json。
  bool _revealLaunch = false;

  /// 状态（主题、是否播揭示）读完之前先盖一层纸色，避免闪一下默认主题。
  bool _booted = false;

  /// 上次异常退出的报告：有值时先显示报告页，不建任务列表。
  String? _crashReport;

  /// 主题切换的旧画面快照（圆形扩散用）。
  ui.Image? _snapshot;
  Offset? _revealOrigin;

  late final AnimationController _launch = AnimationController(
    vsync: this,
    duration: FtMotion.launch,
  );
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: FtMotion.reveal,
  );

  final GlobalKey _captureKey = GlobalKey();

  bool get _isDark =>
      _mode == ThemeMode.dark ||
      (_mode == ThemeMode.system && _platform == Brightness.dark);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 等第一帧画完再读文件/碰插件：清后台重开时，Activity 还没完全 resumed
    // 就去调 path_provider 或通知通道，是最容易闪退的时机。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_boot());
    });
  }

  /// 首帧之后再读 state.json、再决定主题和启动揭示。
  Future<void> _boot() async {
    unawaited(ExitDiagnostics.note('boot-start'));
    bool seen = false;
    ThemeMode mode = ThemeMode.system;
    int lastExitSeen = 0;
    unawaited(ExitDiagnostics.note('state-start'));
    try {
      final Map<String, dynamic> state = await _store.loadState();
      seen = state['LaunchSeen'] == true;
      lastExitSeen = (state['LastExitSeen'] as num?)?.toInt() ?? 0;
      final Object? saved = state['ThemeMode'];
      if (saved is String) {
        mode = ThemeMode.values.firstWhere(
          (ThemeMode value) => value.name == saved,
          orElse: () => ThemeMode.system,
        );
      } else {
        // 老版本把明暗存在 data.json 的 Theme 里，迁移时沿用一次
        final String? hint = await _store.readThemeHint();
        if (hint == 'dark') {
          mode = ThemeMode.dark;
        } else if (hint == 'light') {
          mode = ThemeMode.light;
        }
      }
    } catch (_) {
      seen = true;
    }
    unawaited(ExitDiagnostics.note('state-done'));

    if (!mounted) {
      return;
    }

    // 先查"上次异常退出"的证据：有就停在报告页，不先建任务列表。
    // 否则任务列表一崩，报告页根本没机会出现。
    unawaited(ExitDiagnostics.note('report-start'));
    final String? report = await _collectCrashReport(lastExitSeen);
    unawaited(ExitDiagnostics.note('report-done'));
    if (!mounted) {
      return;
    }
    if (report != null) {
      setState(() {
        _mode = mode;
        _booted = true;
        _crashReport = report;
      });
      return;
    }

    setState(() {
      _mode = mode;
      _revealLaunch = !seen;
      _booted = true;
    });
    unawaited(ExitDiagnostics.note('home-build'));

    if (_revealLaunch) {
      _store.markLaunchSeen();
      // 系统要求减少动画：不播揭示，直接给内容（也不能留一个跑着的 Ticker）
      final bool reduceMotion = WidgetsBinding
          .instance.platformDispatcher.accessibilityFeatures.disableAnimations;
      if (reduceMotion) {
        _launch.value = 1;
        setState(() => _revealLaunch = false);
      } else {
        _launch.forward(from: 0).whenComplete(() {
          if (mounted) {
            setState(() => _revealLaunch = false);
          }
        });
      }
    }
  }

  /// 收集上次异常退出的报告；没有就返回 null。
  Future<String?> _collectCrashReport(int lastSeen) async {
    final List<String> blocks = <String>[];

    try {
      unawaited(ExitDiagnostics.note('exit-start'));
      final List<Map<String, dynamic>> reasons = await ExitDiagnostics.exitReasons();
      unawaited(ExitDiagnostics.note('exit-done'));
      int newest = lastSeen;
      for (final Map<String, dynamic> item in reasons) {
        final int stamp = (item['timestamp'] as num?)?.toInt() ?? 0;
        if (stamp > newest) {
          newest = stamp;
        }
        if (_isCrashExit(item['reason']) && stamp > lastSeen) {
          blocks.add(_formatExitItem(item));
        }
      }
      if (newest > lastSeen) {
        await _rememberExitStamp(newest);
      }
    } catch (_) {}

    try {
      final String? javaText = await ExitDiagnostics.javaCrash();
      if (javaText != null) {
        blocks.add('--- Java 异常 ---\n$javaText');
      }
    } catch (_) {}

    try {
      final String? startup = await ExitDiagnostics.startupLog();
      if (startup != null) {
        blocks.add('--- 启动阶段 ---\n$startup');
      }
    } catch (_) {}

    try {
      final String? dartText = await CrashLog.read();
      if (dartText != null) {
        blocks.add('--- Dart 异常 ---\n$dartText');
        await CrashLog.clear();
      }
    } catch (_) {}

    return blocks.isEmpty ? null : blocks.join('\n');
  }

  /// 2 信号终止 / 3 内存不足 / 4 Java 崩溃 / 5 原生崩溃 / 6 ANR /
  /// 7 初始化失败 / 9 资源过度 / 13 被系统冻结。
  bool _isCrashExit(Object? reason) =>
      reason == 2 ||
      reason == 3 ||
      reason == 4 ||
      reason == 5 ||
      reason == 6 ||
      reason == 7 ||
      reason == 9 ||
      reason == 13;

  Future<void> _rememberExitStamp(int newest) async {
    try {
      final Map<String, dynamic> state = await _store.loadState();
      state['LastExitSeen'] = newest;
      await _store.saveState(state);
    } catch (_) {}
  }

  String _formatExitItem(Map<String, dynamic> item) {
    final StringBuffer buffer = StringBuffer();
    final int? stamp = (item['timestamp'] as num?)?.toInt();
    final String when = stamp == null
        ? '未知时间'
        : DateTime.fromMillisecondsSinceEpoch(stamp).toString();
    buffer.writeln('时间：$when');
    buffer.writeln(
      '原因：${ExitDiagnostics.reasonName(item['reason'])}（${item['reason']}）',
    );
    final String desc = item['description']?.toString() ?? '';
    if (desc.isNotEmpty) {
      buffer.writeln('描述：$desc');
    }
    final String trace = item['trace']?.toString() ?? '';
    if (trace.isNotEmpty) {
      buffer.writeln('--- trace ---');
      buffer.writeln(trace.length > 12000 ? trace.substring(0, 12000) : trace);
    }
    return buffer.toString();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _launch.dispose();
    _reveal.dispose();
    // 快照在这里不 dispose：可能已经排了一次「下一帧再释放」，
    // 重复 dispose 会断言。进程结束由系统回收。
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    final Brightness next = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    if (_platform == next) {
      return;
    }
    if (_mode == ThemeMode.system) {
      setState(() => _platform = next);
    } else {
      // 不在「跟系统」档也要记住最新值：否则切回「跟系统」时会用旧值算错明暗
      _platform = next;
    }
  }

  Future<void> _persistMode(ThemeMode mode) async {
    try {
      final Map<String, dynamic> state = await _store.loadState();
      state['ThemeMode'] = mode.name;
      await _store.saveState(state);
    } catch (error) {
      debugPrint('保存主题模式失败：$error');
    }
  }

  /// 切换主题档位：明暗真的变了就从 [origin]（按钮的全局坐标）做圆形扩散，
  /// 否则（比如浅色 → 跟系统，但系统正好是浅色）只记一下档位。
  Future<void> _changeMode(ThemeMode mode, Offset origin) async {
    if (mode == _mode) {
      return;
    }

    // 现读系统亮度，别用可能已经过时的缓存值
    final Brightness platform = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final bool wasDark = _isDark;
    final bool willDark = mode == ThemeMode.dark ||
        (mode == ThemeMode.system && platform == Brightness.dark);
    final bool needsReveal = wasDark != willDark && !_reveal.isAnimating;

    // 扩散要旧画面的快照，必须在切主题之前截
    ui.Image? shot;
    if (needsReveal) {
      shot = await _capture();
      if (!mounted) {
        shot?.dispose();
        return;
      }
    }

    // 档位先落盘：动画能不能播都不影响「用户的选择被记住」
    await _persistMode(mode);
    if (!mounted) {
      shot?.dispose();
      return;
    }

    _dropSnapshotLater();
    setState(() {
      _mode = mode;
      _platform = platform;
      _snapshot = shot;
      _revealOrigin = origin;
    });

    if (shot == null) {
      return;
    }

    _reveal.forward(from: 0).whenComplete(_dropSnapshotLater);
  }

  /// 截当前界面：拿到旧主题的样子，铺在新主题上面再用圆形裁掉。
  Future<ui.Image?> _capture() async {
    final RenderObject? renderObject = _captureKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) {
      return null;
    }
    try {
      // 等这一帧画完再截，避免拿到上一帧或命中“需要重绘”的断言
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) {
        return null;
      }
      final double ratio = View.of(context).devicePixelRatio.clamp(1.0, 3.0).toDouble();
      return await renderObject.toImage(pixelRatio: ratio);
    } catch (_) {
      // 截不到就退回“直接切”（相当于没有扩散动画），不影响可用性
      return null;
    }
  }

  void _dropSnapshotLater() {
    if (!mounted) {
      return;
    }
    final ui.Image? old = _snapshot;
    if (old == null) {
      return;
    }
    setState(() => _snapshot = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  ThemeData _theme(Tint tint) {
    final Brightness brightness = tint.isDark ? Brightness.dark : Brightness.light;
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: tint.accent,
      brightness: brightness,
    ).copyWith(
      primary: tint.accent,
      onPrimary: tint.onAccent,
      surface: tint.surface,
      onSurface: tint.ink,
      surfaceTint: tint.accent,
    );

    final ThemeData base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: tint.bg,
      splashFactory: InkSparkle.splashFactory,
      dividerColor: tint.line,
      // 页面过场：12px 上浮 + 淡入，和 App 里其它动效同一套节奏
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: _FtPageTransitions(),
          TargetPlatform.iOS: _FtPageTransitions(),
          TargetPlatform.macOS: _FtPageTransitions(),
        },
      ),
    );

    // 字体只在 FtType 里定义（含 MiSans / GeistMono 回退与等宽数字），
    // Material 自己的文字样式也挂上去，避免对话框里出现另一套字号。
    final TextTheme text = TextTheme(
      displayLarge: FtType.display(tint.ink),
      displayMedium: FtType.display(tint.ink),
      displaySmall: FtType.title(tint.ink),
      headlineMedium: FtType.title(tint.ink),
      headlineSmall: FtType.title(tint.ink),
      titleLarge: FtType.title(tint.ink),
      titleMedium: FtType.title(tint.ink),
      titleSmall: FtType.body(tint.ink),
      bodyLarge: FtType.body(tint.ink),
      bodyMedium: FtType.body(tint.ink),
      bodySmall: FtType.caption(tint.inkSoft),
      labelLarge: FtType.body(tint.ink),
      labelMedium: FtType.caption(tint.ink),
      labelSmall: FtType.caption(tint.inkFaint),
    );

    return base.copyWith(
      textTheme: text.apply(bodyColor: tint.ink, displayColor: tint.ink),
      splashFactory: InkSparkle.splashFactory,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_booted) {
      // 状态还没读完：先盖一层纸色，避免先闪一下默认主题
      return const ColoredBox(color: Color(0xFFF5F4EF));
    }

    final Tint tint = _isDark ? Tint.dark : Tint.light;

    final String? report = _crashReport;
    if (report != null) {
      // 上次异常退出：先停在报告页，不建任务列表——否则列表一崩，这页就看不到了。
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _theme(tint),
        home: Scaffold(
          appBar: AppBar(title: const Text('上次异常退出')),
          body: SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    '应用检测到上次没有正常退出。把下面的内容复制反馈，能帮助定位原因。',
                    style: TextStyle(fontSize: 13, color: tint.inkSoft),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(
                      report,
                      style: TextStyle(fontSize: 12, height: 1.4, color: tint.ink),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: FilledButton(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: report));
                          },
                          child: const Text('复制'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => setState(() => _crashReport = null),
                          child: const Text('仍然进入'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final Widget app = MaterialApp(
      title: 'FireTick',
      debugShowCheckedModeBanner: false,
      theme: _theme(tint),
      // 主题切换用圆形扩散自己过渡，不要 Material 再插值一遍
      themeAnimationDuration: Duration.zero,
      // 日期/时间选择器、对话框按钮全部走中文
      locale: const Locale('zh', 'CN'),
      supportedLocales: const <Locale>[Locale('zh', 'CN'), Locale('en')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: HomePage(
        themeMode: _mode,
        onPickThemeMode: _changeMode,
      ),
    );

    final Offset? origin = _revealOrigin;
    final ui.Image? snapshot = _snapshot;

    // 根 Stack 在 MaterialApp 之上，没有 Directionality 就解析不了默认的
    // AlignmentDirectional（Stack 有非 Positioned 子节点时会直接断言），
    // 所以这里显式给一个。
    return Directionality(
      textDirection: TextDirection.ltr,
      child: FtTheme(
        tint: tint,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            FtLaunchReveal(
              animation: _launch,
              active: _revealLaunch,
              child: RepaintBoundary(key: _captureKey, child: app),
            ),
            if (snapshot != null && origin != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _reveal,
                    builder: (BuildContext context, Widget? child) {
                      return ClipPath(
                        clipper: _OldThemeClipper(
                          origin: origin,
                          progress: _reveal.value,
                        ),
                        child: RawImage(image: snapshot, fit: BoxFit.fill),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 把旧主题快照裁掉「已经扩散到的圆」，露出下面新主题的界面。
class _OldThemeClipper extends CustomClipper<Path> {
  _OldThemeClipper({required this.origin, required this.progress});

  final Offset origin;
  final double progress;

  @override
  Path getClip(Size size) {
    final double maxRadius = <Offset>[
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ]
        .map((Offset corner) => (corner - origin).distance)
        .reduce((double a, double b) => a > b ? a : b);

    final double radius =
        maxRadius * Curves.easeInOutCubic.transform(progress.clamp(0.0, 1.0).toDouble());
    final Path full = Path()..addRect(Offset.zero & size);
    final Path circle = Path()..addOval(Rect.fromCircle(center: origin, radius: radius));
    return Path.combine(PathOperation.difference, full, circle);
  }

  @override
  bool shouldReclip(_OldThemeClipper oldClipper) =>
      oldClipper.progress != progress || oldClipper.origin != origin;
}

/// 页面过场：上浮 12px + 淡入，退场反过来。系统「移除动画」时直接切。
class _FtPageTransitions extends PageTransitionsBuilder {
  const _FtPageTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (route.isFirst || FtMotion.reduced(context)) {
      return child;
    }

    final CurvedAnimation curved = CurvedAnimation(
      parent: animation,
      curve: FtMotion.enterCurve,
      reverseCurve: FtMotion.exitCurve,
    );

    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.03),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}