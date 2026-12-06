# FireTick v1.0.2

暖纸质感任务清单（Windows/WPF 桌面 + Android/Flutter）：自然语言添加、专注模式、系统通知、逐字刻写，
不联网、无账号，共用一份本地 `data.json`。

## 下载

| 文件 | 体积 | 平台 |
| --- | --- | --- |
| **FireTick-win-x64.exe** | 63 MB | Windows 10/11（自带 .NET 运行时，双击即用） |
| **FireTick-android.apk** | 53 MB | Android 8+（minSdk 24） |

两个包都没有代码签名，首次运行可能提示"未知发布者 / 未授信"，选择继续安装即可。

## 这一版修了什么

### 移动端

- **修复：release 包里通知初始化失败**（重要）。此前用自定义小图标 `@drawable/ic_stat_firetick`，
  release 构建的资源压缩会把它删掉，导致 `flutter_local_notifications` 初始化直接抛异常——
  表现是「通知永远不响」，而 debug 包一切正常，很难察觉。现在改用 `@mipmap/ic_launcher`
  （由 manifest 引用，不会被压缩删除）。
- **新增：崩溃日志**。未捕获异常会追加到应用文档目录的 `crash.log`，下次启动弹窗展示（可复制），
  没有 adb 也能拿到崩溃栈。

### 文档

- README 改为双平台口径：平台、构建命令、已验证项与已知限制都按桌面 + Android 分别说明。

## 数据放在哪

- 桌面便携版：`FireTick.exe` 同级的 `data\data.json`；目录不可写时依次退到
  `%APPDATA%\FireTick` → `%LOCALAPPDATA%\FireTick` → `%TEMP%\FireTick`。
- Android：应用文档目录 `FireTick/data.json`，另有 `state.json` 保存主题与首次启动标记。

两端可互相读取同一份 `data.json`；字段说明见 `docs/data-contract.md`。

## 校验

两个包都没有代码签名，可用 SHA256 核对文件完整性（发版时填入）：

```
SHA256SUMS.txt
```

```powershell
Get-FileHash .\FireTick-win-x64.exe -Algorithm SHA256
Get-FileHash .\FireTick-android.apk -Algorithm SHA256
```

## 已知限制

- 两个平台都未做代码签名：Windows SmartScreen / Android 安装器会提示「未知发布者」。
- 桌面无边框窗口的圆角依赖 Windows 11 DWM，Windows 10 上为直角。
- Android 通知的精确排期依赖系统「精确闹钟」权限，不可用时提醒可能被系统压后几分钟。
- 还没有账号或网络同步，两端交换数据靠手动拷贝 `data.json`。

## 从源码构建

```powershell
# 桌面（自包含单文件）
dotnet publish FireTick/FireTick.csproj -c Release -r win-x64 --self-contained true `
  -p:RuntimeFrameworkVersion=8.0.32 -p:PortableBuild=true -p:PublishSingleFile=true `
  -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true `
  -p:DebugType=none -p:DebugSymbols=false -o release

# 移动端：推送后由 GitHub Actions 构建（.github/workflows/android.yml）
```
