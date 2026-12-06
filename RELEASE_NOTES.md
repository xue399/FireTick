# FireTick v1.0.1

暖纸质感的任务清单：Windows 桌面（原生 WPF）+ Android（Flutter），两端共用一份
`data.json`，不联网、不依赖浏览器、没有账号。

## 下载

| 文件 | 体积 | 平台 |
| --- | --- | --- |
| **FireTick-win-x64.exe** | 63 MB | Windows 10/11（自带 .NET 运行时，双击即用） |
| **FireTick-android.apk** | 53 MB | Android 8+（minSdk 24） |

桌面版首次启动会解压运行时到临时目录，约 3–5 秒；移动端直接安装即可。
两个包都没有代码签名，首次运行可能提示"未知发布者 / 未授信"，选择继续安装即可。

## 这一版做了什么

### 移动端

- **专注模式**：点「专注」时钟铺满整屏；点表盘进入完全全屏，只剩时钟与暂停/重置，
  再点或按返回键退回；手拨表盘计时时，开始后引导文案自动消失。
- **系统通知**：倒计时开跑即在通知栏挂一条常驻通知（任务名 + 截止时间 + 系统实时倒计时），
  暂停/重置撤下，到点替换成「任务时间到了」；任务截止按「提醒档位」提前排期，
  支持精确闹钟（不支持的机型自动降级），重启后自动重排。
- **自然语言添加**：`明天`、`三分钟后`、`几分钟后`、`半小时后`、`三天后`、`一周后`、
  `每周三`、`12月24日`、`月底` 等；只写日期的任务默认当天 08:00，但标签只显示「明天」；
  已经过去的日子停在当天 00:00，不猜时刻、不自动推到明年。
- **专注/计时细节**：拖任务到时钟按截止时间倒计时（超过 24 小时不再被表盘按 24 取模带偏）；
  手选定时会锁住表盘，避免误改。
- **交互与稳定性**：长列表拖拽到屏幕边缘自动滚动；双击编辑可同时改内容、备注、定时、重复；
  重复任务取消勾选不再产生两条；数据文件里的脏字段不再让整份清单被判损坏。

### 桌面端

- 数据文件损坏时明确弹窗提示并给出备份路径（不再静默变成示例清单）。
- 关窗保存失败会提示；窗口位置异常（最大化/从未还原）不再导致保存失败。
- 读取移动端写入的 `HasTime`，只写日期的任务在桌面也显示成「明天」而不是「明天 08:00」。

### 两端共同

- 数据契约继续保证未知字段原样往返（桌面 `tools/contract-check`、移动端 `flutter test` 双重校验）。
- 桌面新增/修复：`Ctrl + K` 搜索、`Esc` 退出；界面文案与无障碍标签补齐。

## 数据放在哪

- 桌面便携版：`FireTick.exe` 同级的 `data\data.json`；目录不可写时依次退到
  `%APPDATA%\FireTick` → `%LOCALAPPDATA%\FireTick` → `%TEMP%\FireTick`。
- Android：应用文档目录 `FireTick/data.json`，另有 `state.json` 保存主题与首次启动标记。
- 两端可互相读取同一份 `data.json`；字段说明见 `docs/data-contract.md`。

## 校验

`SHA256SUMS.txt` 随包提供。PowerShell：

```powershell
Get-FileHash .\FireTick-win-x64.exe -Algorithm SHA256
Get-FileHash .\FireTick-android.apk -Algorithm SHA256
```

## 已知限制

- 未做代码签名：Windows SmartScreen / Android 安装器会提示"未知发布者"。
- 桌面无边框窗口的圆角依赖 Windows 11 DWM，Windows 10 上为直角。
- 通知的精确排期依赖系统"精确闹钟"权限；不可用时提醒可能被系统压后几分钟。
- 两端同步仍靠手动拷贝数据文件，没有账号/网络同步。

## 从源码构建

```powershell
# 桌面（自包含单文件）
dotnet publish FireTick/FireTick.csproj -c Release -r win-x64 --self-contained true `
  -p:RuntimeFrameworkVersion=8.0.32 -p:PortableBuild=true -p:PublishSingleFile=true `
  -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true `
  -p:DebugType=none -p:DebugSymbols=false -o dist

# 移动端：推送后由 GitHub Actions 构建（.github/workflows/android.yml）
```
