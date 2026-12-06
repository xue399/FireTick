"""给 `flutter create` 生成的 Android 工程打补丁（CI 用）。

仓库里不提交 android/ 目录，构建时现生成，所以插件需要的 Android 侧配置
必须在这一步补上。目前需要：

1. `app/build.gradle(.kts)` 打开 core library desugaring 并引入
   `desugar_jdk_libs`（flutter_local_notifications 用到 java.time），
   顺带保证 source/target 是 Java 11；
2. `AndroidManifest.xml` 声明 `POST_NOTIFICATIONS`（Android 13+ 运行时权限）、
   `RECEIVE_BOOT_COMPLETED` / `SCHEDULE_EXACT_ALARM`（重启后重排 + 精确闹钟），
   并补上 flutter_local_notifications 需要的排期 / 开机重排广播接收器
   （插件不会自动加，缺了它 `zonedSchedule` 排的提醒根本不会送达）；
3. 启动图标与名字：把 `mobile/assets/icon/android/` 里的图拷进
   `res/mipmap-*dpi/`，补 Android 8+ 的自适应图标（前景 + 背景色），
   并把 manifest 的 `android:label` 从工程名（`firetick_mobile`）改成 `FireTick`。

图标资源由 `mobile/tool/make_icons.py` 生成（和桌面版同一个图形）。

用法：python3 mobile/tool/android_patch.py mobile/android

脚本是幂等的：已经打过的配置不会重复插入。任何一步不成立就直接退出码 1，
让 CI 明确报错，而不是产出一个通知永远不响、图标还是默认的 APK。
"""
from __future__ import annotations

import pathlib
import re
import sys

DESUGAR_VERSION = '2.1.4'
PERMISSIONS = [
    'android.permission.POST_NOTIFICATIONS',
    'android.permission.RECEIVE_BOOT_COMPLETED',
    # Android 12+ 的精确闹钟：不声明就只能用不精确排期，提醒可能被系统压后
    'android.permission.SCHEDULE_EXACT_ALARM',
]

#: flutter_local_notifications 的排期/开机重排广播接收器。
#: 插件不会自动往 manifest 里加，缺了它 zonedSchedule 排的闹钟根本不会送达。
RECEIVERS = """        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>
"""

#: 退出诊断通道：Android 11+ 的 ApplicationExitInfo 能拿到上次进程为什么退出
#: （包括原生崩溃的 tombstone），不依赖 adb 就能在下次启动时弹给用户看。
DIAGNOSTICS_CHANNEL = 'firetick/diagnostics'

CRASH_LOGGER_TEMPLATE = '''package {package}

import android.content.Context
import java.io.File

/// 崩溃与启动阶段记录：Application 里先装好，尽量覆盖 Activity 创建之前的异常。
object CrashLogger {{
    private const val CRASH_FILE = "java-crash.log"
    private const val STARTUP_FILE = "startup.log"

    fun install(context: Context) {{
        val appContext = context.applicationContext
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler {{ thread, throwable ->
            try {{
                val dir = appContext.filesDir
                File(dir, CRASH_FILE).appendText(
                    "\\n${{System.currentTimeMillis()}} ${{thread.name}}\\n${{throwable.stackTraceToString()}}\\n"
                )
                File(dir, STARTUP_FILE).appendText("crash ${{System.currentTimeMillis()}}\\n")
            }} catch (_: Throwable) {{
            }}
            previous?.uncaughtException(thread, throwable)
        }}
    }}

    fun note(context: Context, stage: String) {{
        try {{
            File(context.applicationContext.filesDir, STARTUP_FILE)
                .appendText("$stage ${{System.currentTimeMillis()}}\\n")
        }} catch (_: Throwable) {{
        }}
    }}

    fun readCrash(context: Context): String {{
        return try {{
            val file = File(context.filesDir, CRASH_FILE)
            if (!file.exists()) {{
                ""
            }} else {{
                val text = file.readText()
                file.delete()
                text.take(200_000)
            }}
        }} catch (_: Throwable) {{
            ""
        }}
    }}

    fun readStartup(context: Context): String {{
        return try {{
            val file = File(context.filesDir, STARTUP_FILE)
            if (!file.exists()) {{
                ""
            }} else {{
                val text = file.readText()
                // 启动日志只用于诊断：超过 64KB 就只留最后 8KB，避免无限增长
                if (text.length > 64_000) {{
                    file.writeText(text.substring(text.length - 8000))
                }}
                if (text.length > 6000) text.substring(text.length - 6000) else text
            }}
        }} catch (_: Throwable) {{
            ""
        }}
    }}
}}
'''

FIRE_TICK_APP_TEMPLATE = '''package {package}

import android.app.Application

class FireTickApp : Application() {{
    override fun onCreate() {{
        CrashLogger.install(this)
        CrashLogger.note(this, "app-oncreate")
        super.onCreate()
    }}
}}
'''

MAIN_ACTIVITY_TEMPLATE = '''package {package}

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {{
    override fun onCreate(savedInstanceState: Bundle?) {{
        CrashLogger.note(this, "activity-oncreate")
        super.onCreate(savedInstanceState)
    }}

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "{channel}")
            .setMethodCallHandler {{ call, result ->
                when (call.method) {{
                    "exitReasons" -> result.success(readExitReasons())
                    "javaCrash" -> result.success(CrashLogger.readCrash(this))
                    "startupLog" -> result.success(CrashLogger.readStartup(this))
                    "note" -> {{
                        CrashLogger.note(this, call.argument<String>("stage") ?: "?")
                        result.success(null)
                    }}
                    else -> result.notImplemented()
                }}
            }}
    }}

    /// 只返回元信息，不读 traceInputStream：个别 OEM 上读 trace 会让进程原生崩溃。
    private fun readExitReasons(): List<Map<String, Any?>> {{
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {{
            return emptyList()
        }}
        return try {{
            val manager = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            manager.getHistoricalProcessExitReasons(packageName, 0, 6).map {{ info ->
                mapOf(
                    "timestamp" to info.timestamp,
                    "reason" to info.reason,
                    "description" to info.description,
                    "importance" to info.importance
                )
            }}
        }} catch (error: Throwable) {{
            // 任何 Throwable 都不能让诊断本身把 App 带崩
            emptyList()
        }}
    }}
}}
'''

APP_LABEL = 'FireTick'
ICON_COLOR = '#D97757'

#: 与 `make_icons.py` 的 DENSITIES / FOREGROUND 对应（文件夹后缀 → 旧版边长 → 前景边长）
ICON_SIZES = [
    ('mdpi', 48, 108),
    ('hdpi', 72, 162),
    ('xhdpi', 96, 216),
    ('xxhdpi', 144, 324),
    ('xxxhdpi', 192, 432),
]

ADAPTIVE_ICON_XML = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""

COMPILE_OPTIONS_BLOCK = """    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }
"""

DEPENDENCIES_KTS = f"""
dependencies {{
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:{DESUGAR_VERSION}")
}}
"""

DEPENDENCIES_GROOVY = f"""
dependencies {{
    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:{DESUGAR_VERSION}"
}}
"""


def fail(message: str) -> None:
    print(f'[android_patch] {message}', file=sys.stderr)
    raise SystemExit(1)


def bump_java_version(text: str) -> str:
    """desugar 2.x 需要 Java 11；老模板里可能是 1_8。"""
    return text.replace('JavaVersion.VERSION_1_8', 'JavaVersion.VERSION_11')


def patch_kts(path: pathlib.Path) -> None:
    text = path.read_text(encoding='utf-8')
    text = bump_java_version(text)

    if 'isCoreLibraryDesugaringEnabled' not in text:
        marker = 'compileOptions {'
        if marker in text:
            text = text.replace(
                marker,
                marker + '\n        isCoreLibraryDesugaringEnabled = true',
                1,
            )
        else:
            # 模板里没有 compileOptions：在 android { 后面补一个完整的块
            android_marker = 'android {'
            if android_marker not in text:
                fail('build.gradle.kts 里既没有 compileOptions 也没有 android 块')
            text = text.replace(
                android_marker,
                android_marker + '\n' + COMPILE_OPTIONS_BLOCK,
                1,
            )

    if 'desugar_jdk_libs' not in text:
        text += DEPENDENCIES_KTS

    path.write_text(text, encoding='utf-8')
    print('[android_patch] app/build.gradle.kts 已补上 desugaring')


def patch_groovy(path: pathlib.Path) -> None:
    text = path.read_text(encoding='utf-8')
    text = bump_java_version(text)

    if 'coreLibraryDesugaringEnabled' not in text:
        marker = 'compileOptions {'
        if marker in text:
            text = text.replace(
                marker,
                marker + '\n        coreLibraryDesugaringEnabled true',
                1,
            )
        else:
            android_marker = 'android {'
            if android_marker not in text:
                fail('build.gradle 里既没有 compileOptions 也没有 android 块')
            text = text.replace(
                android_marker,
                android_marker
                + '\n    compileOptions {\n'
                + '        coreLibraryDesugaringEnabled true\n'
                + '        sourceCompatibility JavaVersion.VERSION_11\n'
                + '        targetCompatibility JavaVersion.VERSION_11\n'
                + '    }\n',
                1,
            )

    if 'desugar_jdk_libs' not in text:
        text += DEPENDENCIES_GROOVY

    path.write_text(text, encoding='utf-8')
    print('[android_patch] app/build.gradle 已补上 desugaring')


#: 签名配置（只有 android/key.properties 存在时才注入；否则保持模板的 debug 签名）
SIGNING_KTS_IMPORTS = """import java.io.FileInputStream
import java.util.Properties
"""

SIGNING_KTS_LOAD = """
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
"""

SIGNING_KTS_BLOCK = """    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String
        }
    }
"""

SIGNING_GROOVY_LOAD = """
def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file('key.properties')
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))
}
"""

SIGNING_GROOVY_BLOCK = """    signingConfigs {
        release {
            keyAlias keystoreProperties['keyAlias']
            keyPassword keystoreProperties['keyPassword']
            storeFile keystoreProperties['storeFile'] ? file(keystoreProperties['storeFile']) : null
            storePassword keystoreProperties['storePassword']
        }
    }
"""


def _insert_after_block(text: str, header: str, block: str) -> str:
    """把 [block] 插到 [header]（形如 `plugins {`）对应的花括号块之后。

    Gradle Kotlin DSL 要求 `plugins {}` 必须是第一条语句（import 除外），
    所以读 key.properties 的代码只能放在它后面，不能放前面。
    """
    start = text.find(header)
    if start < 0:
        return text
    index = text.find('{', start)
    if index < 0:
        return text
    depth = 0
    while index < len(text):
        char = text[index]
        if char == '{':
            depth += 1
        elif char == '}':
            depth -= 1
            if depth == 0:
                end = index + 1
                return text[:end] + '\n' + block + text[end:]
        index += 1
    return text


def patch_signing(android_dir: pathlib.Path) -> None:
    """有 `android/key.properties` 才启用 release 签名，否则保持模板的 debug 签名。

    为什么放在这里：仓库不提交 android/，签名配置只能每次现生成时补。
    没有密钥时**不报错**——本地或无密钥的 CI 仍能出包，只是调试签名。
    """
    if not (android_dir / 'key.properties').exists():
        print('[android_patch] 没有 key.properties，release 继续用 debug 签名')
        return

    kts = android_dir / 'app' / 'build.gradle.kts'
    groovy = android_dir / 'app' / 'build.gradle'

    if kts.exists():
        text = kts.read_text(encoding='utf-8')
        # 注意：模板里本来就有 `signingConfigs.getByName("debug")`，
        # 不能用 "signingConfigs" 判重，否则永远以为已经注入过
        if 'keystoreProperties' in text or 'signingConfigs {' in text:
            print('[android_patch] 签名配置已存在，跳过')
            return
        if 'plugins {' not in text or 'buildTypes {' not in text:
            print('[android_patch] build.gradle.kts 模板不认识，签名未注入')
            return
        text = text.replace('plugins {', SIGNING_KTS_IMPORTS + 'plugins {', 1)
        text = _insert_after_block(text, 'plugins {', SIGNING_KTS_LOAD)
        text = text.replace('    buildTypes {', SIGNING_KTS_BLOCK + '    buildTypes {', 1)
        text = text.replace(
            'signingConfig = signingConfigs.getByName("debug")',
            'signingConfig = signingConfigs.getByName("release")',
            1,
        )
        kts.write_text(text, encoding='utf-8')
        print('[android_patch] 已启用 release 签名（build.gradle.kts）')
        return

    if groovy.exists():
        text = groovy.read_text(encoding='utf-8')
        if 'keystoreProperties' in text or 'signingConfigs {' in text:
            print('[android_patch] 签名配置已存在，跳过')
            return
        text = SIGNING_GROOVY_LOAD + '\n' + text
        if 'buildTypes {' in text:
            text = text.replace('    buildTypes {', SIGNING_GROOVY_BLOCK + '    buildTypes {', 1)
        text = text.replace(
            'signingConfig signingConfigs.debug',
            'signingConfig signingConfigs.release',
            1,
        )
        groovy.write_text(text, encoding='utf-8')
        print('[android_patch] 已启用 release 签名（build.gradle）')
        return

    print('[android_patch] 没找到 app/build.gradle(.kts)，签名未注入')


def patch_gradle(android_dir: pathlib.Path) -> None:
    kts = android_dir / 'app' / 'build.gradle.kts'
    groovy = android_dir / 'app' / 'build.gradle'

    if kts.exists():
        patch_kts(kts)
        patch_r8(android_dir)
        return
    if groovy.exists():
        patch_groovy(groovy)
        patch_r8(android_dir)
        return

    fail('既没有 app/build.gradle.kts 也没有 app/build.gradle')


#: flutter_local_notifications 用 Gson 的 TypeToken 反射泛型；R8 裁掉 Signature
#: 后，ScheduledNotificationBootReceiver 重排通知会抛 "Missing type parameter"。
PROGUARD_RULES = """
# flutter_local_notifications / Gson：保留泛型签名与反射用到的类
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keep class com.google.gson.** { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-dontwarn com.google.gson.**
"""


def patch_r8(android_dir: pathlib.Path) -> None:
    """补 ProGuard keep 规则，并在 release 里关掉 R8/资源压缩。

    这个崩溃的根因就是 R8：Gson 的 `TypeToken<ArrayList<NotificationDetails>>`
    需要泛型签名，被裁掉后 boot receiver 一重排通知就崩。
    """
    app = android_dir / 'app'
    rules = app / 'proguard-rules.pro'
    existing = rules.read_text(encoding='utf-8') if rules.exists() else ''
    if 'flutter_local_notifications' not in existing:
        rules.write_text(existing + PROGUARD_RULES, encoding='utf-8')
        print('[android_patch] 已补 ProGuard keep 规则（Gson 泛型）')

    for name in ('build.gradle.kts', 'build.gradle'):
        path = app / name
        if not path.exists():
            continue
        text = path.read_text(encoding='utf-8')
        if name.endswith('.kts'):
            if 'isMinifyEnabled' not in text:
                text = re.sub(
                    r'(buildTypes\s*\{[\s\S]*?release\s*\{)',
                    r'\1\n            isMinifyEnabled = false\n            isShrinkResources = false'
                    r'\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',
                    text,
                    count=1,
                )
        else:
            if 'minifyEnabled' not in text:
                text = re.sub(
                    r'(buildTypes\s*\{[\s\S]*?release\s*\{)',
                    r'\1\n            minifyEnabled false\n            shrinkResources false'
                    r"\n            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'",
                    text,
                    count=1,
                )
        path.write_text(text, encoding='utf-8')
    print('[android_patch] release 已关闭 R8/资源压缩（避免 Gson 泛型被裁）')


def patch_manifest(android_dir: pathlib.Path) -> None:
    manifest = android_dir / 'app' / 'src' / 'main' / 'AndroidManifest.xml'
    if not manifest.exists():
        fail('找不到 app/src/main/AndroidManifest.xml')

    text = manifest.read_text(encoding='utf-8')
    original = text

    # 1) 通知相关权限
    missing = [p for p in PERMISSIONS if p not in text]
    if missing:
        index = text.find('<application')
        if index < 0:
            fail('AndroidManifest.xml 里找不到 <application')
        # 插在 <application 那一行的行首，缩进才不会错位
        line_start = text.rfind('\n', 0, index) + 1
        block = ''.join(f'    <uses-permission android:name="{p}" />\n' for p in missing)
        text = text[:line_start] + block + text[line_start:]
        print(f'[android_patch] AndroidManifest 已补上 {len(missing)} 条权限')
    else:
        print('[android_patch] AndroidManifest 已有通知相关权限')

    # 2) 启动器名字：flutter create 会写成工程名（firetick_mobile）
    text = re.sub(r'android:label="[^"]*"', f'android:label="{APP_LABEL}"', text, count=1)

    # 3) 圆形图标（部分启动器/桌面会取 roundIcon）
    if 'android:roundIcon' not in text:
        text = text.replace(
            'android:icon="@mipmap/ic_launcher"',
            'android:icon="@mipmap/ic_launcher"\n        android:roundIcon="@mipmap/ic_launcher_round"',
            1,
        )

    # 3.1) 自定义 Application：崩溃处理器要在 Activity 之前装好
    app_match = re.search(r'<application\b[^>]*>', text)
    if app_match is not None:
        block = app_match.group(0)
        if 'android:name=' in block:
            new_block = re.sub(
                r'android:name="[^"]*"', 'android:name=".FireTickApp"', block, count=1
            )
        else:
            new_block = block.replace(
                '<application', '<application\n        android:name=".FireTickApp"', 1
            )
        if new_block != block:
            text = text[: app_match.start()] + new_block + text[app_match.end() :]
            print('[android_patch] AndroidManifest 已设置 Application 为 FireTickApp')

    # 4) 排期广播接收器：缺了它，zonedSchedule 排的闹钟根本不会送达
    if 'ScheduledNotificationReceiver' not in text:
        closing = text.rfind('</application>')
        if closing < 0:
            fail('AndroidManifest.xml 里找不到 </application>')
        # 插在 </application> 那一行的行首，缩进才对
        line_start = text.rfind('\n', 0, closing) + 1
        text = text[:line_start] + RECEIVERS + text[line_start:]
        print('[android_patch] AndroidManifest 已补上通知排期/开机重排接收器')

    if text != original:
        manifest.write_text(text, encoding='utf-8')
        print(f'[android_patch] AndroidManifest 已设为 {APP_LABEL} + roundIcon')


def _write_if_different(path: pathlib.Path, content: bytes) -> None:
    if path.exists() and path.read_bytes() == content:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(content)


def patch_colors(res_dir: pathlib.Path) -> None:
    """自适应图标的背景色；已有同名 color 就改值，没有就插进 values/colors.xml。"""
    colors = res_dir / 'values' / 'colors.xml'
    entry = f'<color name="ic_launcher_background">{ICON_COLOR}</color>'

    if not colors.exists():
        colors.parent.mkdir(parents=True, exist_ok=True)
        colors.write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<resources>\n'
            f'    {entry}\n'
            '</resources>\n',
            encoding='utf-8',
        )
        return

    text = colors.read_text(encoding='utf-8')
    if 'ic_launcher_background' in text:
        text = re.sub(
            r'<color name="ic_launcher_background">[^<]*</color>',
            entry,
            text,
            count=1,
        )
    elif '</resources>' in text:
        text = text.replace('</resources>', f'    {entry}\n</resources>', 1)
    else:
        fail(f'{colors} 里没有 </resources>，格式不认识')

    colors.write_text(text, encoding='utf-8')


def patch_icons(android_dir: pathlib.Path) -> None:
    """把 mobile/assets/icon/android 的图装进 res/，并补自适应图标。"""
    res_dir = android_dir / 'app' / 'src' / 'main' / 'res'
    if not res_dir.is_dir():
        fail('找不到 app/src/main/res')

    assets = pathlib.Path(__file__).resolve().parents[1] / 'assets' / 'icon' / 'android'
    if not assets.is_dir():
        fail(f'缺图标资源：{assets}\n先跑 python mobile/tool/make_icons.py')

    copied = 0
    for bucket, legacy, foreground in ICON_SIZES:
        targets = {
            f'ic_launcher-{legacy}.png': ('ic_launcher.png', legacy),
            f'ic_launcher_round-{legacy}.png': ('ic_launcher_round.png', legacy),
            f'ic_launcher_foreground-{foreground}.png': ('ic_launcher_foreground.png', foreground),
        }
        for source_name, (target_name, _size) in targets.items():
            source = assets / source_name
            if not source.exists():
                fail(f'缺图标文件：{source}')
            _write_if_different(res_dir / f'mipmap-{bucket}' / target_name, source.read_bytes())
            copied += 1

    # Android 8+ 自适应图标：背景色 + 前景图，系统自己按启动器裁形状
    adaptive_dir = res_dir / 'mipmap-anydpi-v26'
    for name in ('ic_launcher.xml', 'ic_launcher_round.xml'):
        _write_if_different(adaptive_dir / name, ADAPTIVE_ICON_XML.encode('utf-8'))

    patch_colors(res_dir)
    print(f'[android_patch] 图标已写入 {copied} 个尺寸 + 自适应图标，背景 {ICON_COLOR}')


def patch_diagnostics(android_dir: pathlib.Path) -> None:
    """注入崩溃记录（Application 级）与退出诊断通道（Android 11+ ApplicationExitInfo）。"""
    candidates = list(android_dir.glob('app/src/main/kotlin/**/MainActivity.kt'))
    if not candidates:
        print('[android_patch] 没找到 MainActivity.kt，跳过崩溃诊断注入')
        return

    path = candidates[0]
    text = path.read_text(encoding='utf-8-sig')
    match = re.search(r'^package\s+([\w.]+)', text, re.MULTILINE)
    if not match:
        print('[android_patch] MainActivity 里没有 package 声明，跳过崩溃诊断注入')
        return

    package = match.group(1)
    base = path.parent

    # 崩溃处理器放在 Application 里：能覆盖 Activity 创建之前的 Java 异常
    _write_if_different(
        base / 'CrashLogger.kt',
        CRASH_LOGGER_TEMPLATE.format(package=package).encode('utf-8'),
    )
    _write_if_different(
        base / 'FireTickApp.kt',
        FIRE_TICK_APP_TEMPLATE.format(package=package).encode('utf-8'),
    )

    content = MAIN_ACTIVITY_TEMPLATE.format(package=package, channel=DIAGNOSTICS_CHANNEL)
    if text != content:
        path.write_text(content, encoding='utf-8')
        print(f'[android_patch] 已注入崩溃诊断（{package}）')


def main() -> None:
    if len(sys.argv) < 2:
        fail('用法：python3 mobile/tool/android_patch.py <mobile/android 目录>')

    android_dir = pathlib.Path(sys.argv[1])
    if not android_dir.is_dir():
        fail(f'{android_dir} 不是目录（android 工程还没生成？）')

    patch_gradle(android_dir)
    patch_signing(android_dir)
    patch_manifest(android_dir)
    patch_icons(android_dir)
    patch_diagnostics(android_dir)
    print('[android_patch] 完成')


if __name__ == '__main__':
    main()
