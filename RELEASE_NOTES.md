# FireTick v1.0.2

暖纸质感任务清单（Windows/WPF 桌面 + Android/Flutter）：自然语言添加、专注模式、系统通知、逐字刻写，
不联网、无账号，共用一份本地 `data.json`。

## 下载

| 文件 | 体积 | 平台 |
| --- | --- | --- |
| **FireTick-win-x64.exe** | 63 MB | Windows 10/11（自带 .NET 运行时，双击即用） |
| **FireTick-android.apk** | 53 MB | Android 8+（minSdk 24） |

两个包都没有代码签名，首次运行可能提示「未知发布者 / 未授信」，选择继续安装即可。

## 这一版主要修 release 包才有的崩溃

上一版有若干「debug 正常、装 release 包就出问题」的毛病，根因都在打包环节。这版逐个修复：

### 通知：两处会导致「通知永远不响」

- **资源压缩删掉了自定义小图标**。此前通知用 `@drawable/ic_stat_firetick`，release 构建的资源压缩
  认为它没被引用而删除，`flutter_local_notifications` 初始化时找不到资源，直接抛异常。
  现在改用 `@mipmap/ic_launcher`（由 manifest 引用，不会被删）。
- **R8 裁掉了 Gson 的泛型签名**。通知插件内部用 `TypeToken<ArrayList<NotificationDetails>>`
  反序列化，签名被裁后，重启时机重排通知就会崩——表现为「装完重启应用就没了」。
  现在 release 关闭 R8 压缩，并补上 ProGuard keep 规则。

### 精确闹钟：默认不再尝试

`SCHEDULE_EXACT_ALARM` 是特殊权限，Android 12+ 未授权时调用 `setExactAndAllowWhileIdle`
会抛 `SecurityException`，部分机型会直接在平台线程退出。现在默认走不精确排期
（提醒可能被压后几分钟），不会崩。

### 新增：崩溃诊断

「更多 → 崩溃诊断」可以看到上次退出的原因、Java 层异常栈、启动阶段记录，一键复制。

**正常启动完全不读这些信息**——`ApplicationExitInfo` 在个别定制 ROM 上读取本身会出问题，
所以只在用户主动查看时才调用，避免诊断工具反过来影响主流程。

### 文档

- README 改为双平台口径：平台、构建命令、已验证项、已知限制都按桌面 + Android 分别说明。

## 数据放在哪

- 桌面便携版：`FireTick.exe` 同级的 `data\data.json`；目录不可写时依次退到
  `%APPDATA%\FireTick` → `%LOCALAPPDATA%\FireTick` → `%TEMP%\FireTick`。
- Android：应用文档目录 `FireTick/data.json`，另有 `state.json` 保存主题与首次启动标记。

两端可互相读取同一份 `data.json`；字段说明见 `docs/data-contract.md`。

## 校验

两个包都没有代码签名，可用 SHA256 核对文件完整性：

```powershell
Get-FileHash .\FireTick-win-x64.exe -Algorithm SHA256
Get-FileHash .\FireTick-android.apk -Algorithm SHA256
```

哈希值见附件 `SHA256SUMS.txt`。

## 已知限制

- 两个平台都未做代码签名：Windows SmartScreen / Android 安装器会提示「未知发布者」。
- 桌面无边框窗口的圆角依赖 Windows 11 DWM，Windows 10 上为直角。
- 关闭 R8 后 Android 包体积略增（约 53 MB），换取稳定性。
- Android 通知的精确排期默认关闭，需要的话在系统设置里给应用「闹钟和提醒」权限。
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
