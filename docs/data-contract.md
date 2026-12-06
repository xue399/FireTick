# data.json 数据契约

> 两端（桌面 WPF / 移动 Flutter）共用同一份 `data.json`。这份文档是**唯一口径**：
> 改字段先改这里，再改两端模型，最后同步金标样本 `tests/golden/data-v2.json`。

## 1. 文件在哪

| 端 | 位置 | 写盘方式 |
| --- | --- | --- |
| 桌面 | 依次探测 `FIRETICK_HOME` → 便携 `data\` → `%APPDATA%\FireTick` → … | 临时文件 + 原子替换，失败重试 3 次 |
| 移动 | 应用文档目录 `FireTick/data.json` | 临时文件 + rename；每次覆盖前轮转 `backups/`（保留 7 份，后台自动，界面无入口） |

移动端另有 `state.json`（`ThemeMode` / `LaunchSeen` / …），**不属于**本契约。

## 2. 顶层结构

```json
{
  "Version": 1,
  "Tasks": [ ... ],
  "Window": { "Left": 240, "Top": 60, "Width": 980, "Height": 760, "Maximized": false },
  "Theme": "dark"
}
```

| 字段 | 类型 | 必填 | 谁写 | 说明 |
| --- | --- | --- | --- | --- |
| `Version` | int | 是 | 两端（缺省填 1） | 结构版本，目前恒为 1 |
| `Tasks` | array | 是 | 两端 | 见第 3 节 |
| `Window` | object | 否 | 仅桌面 | 窗口位置与尺寸记忆；移动端只读不动 |
| `Theme` | string | 否 | **仅桌面** | `light` / `dark`；移动端**只读不写**（见 4.2） |
| 其它 | any | 否 | 任意 | 不认识的顶层字段原样写回（见 4.1） |

## 3. 任务字段

| 字段 | 类型 | 必填 | 谁写 | 说明 |
| --- | --- | --- | --- | --- |
| `Id` | string | 是 | 两端 | 唯一。撞了会由接收方修成唯一（不改其它字段） |
| `Title` | string | 是 | 两端 | 读取时空标题的行会丢弃 |
| `Done` | bool | 是 | 两端 | |
| `Important` | bool | 是 | 两端 | 星标 |
| `CreatedAt` | ISO8601 | 是 | 两端 | |
| `DueAt` | ISO8601 \| null | 否 | 两端 | 截止时间 |
| `DoneAt` | ISO8601 \| null | 否 | 仅移动 | 完成时间，用于热力图；桌面只保存 |
| `Note` | string | 否 | 仅移动 | 备注，长文本；桌面只保存 |
| `Repeat` | string | 否 | 仅移动 | `none` / `daily` / `weekdays` / `weekly` / `monthly` |
| `HasTime` | bool | 否 | 仅移动 | 截止时间是否带具体时刻。只写日期时为 `false`：未来的日子 `DueAt` 落在当天 08:00，已经过去的日子落在当天 00:00（不猜时刻、不推到明年），标签只显示日期。旧数据没有该字段时按 `DueAt` 是否为 23:59 推断 |
| `SubTasks` | array | 否 | 仅移动 | `[{ "Id", "Title", "Done" }]`；桌面只保存 |
| 其它 | any | 否 | 任意 | 不认识的字段原样写回（见 4.1） |

### 3.1 时间格式

- 一律 ISO 8601（带时区偏移或 `Z`），例：`2026-12-07T09:00:00+08:00`。
- 桌面 `System.Text.Json` 写出来可能带 **7 位小数秒**；Dart 只认 6 位，移动端读取时会先裁到 6 位（`Task._parseDate`）。
- 空值写 `null`，不要写空字符串。

### 3.2 「只给日期」的语义

自然语言只说了日期（「明天」）而没有时刻时，移动端把它落成 **当天 23:59**，表示"当天之内"；
标签只显示「明天」而省略时刻。桌面端目前按普通 `DueAt` 处理，不需要特殊分支。

## 4. 兼容策略（重点）

### 4.1 未知字段必须原样保留

两端都做兜底，缺一边就会丢数据：

- 桌面：`TodoTask` / `SubTask` / `AppData` 上的 `[JsonExtensionData]`，读进来放进字典，保存时写回。
- 移动：保存前先把现有 `data.json` 读回来，**只替换 `Tasks`**（`mergeDataPayload`），其余顶层字段原样保留。

> 这样以后再加字段，老版本读进来也不会有损。

### 4.2 字段所有权

- `Theme` / `Window`：**桌面独占写**。移动端只读、绝不写——否则手机开一次夜间模式，桌面下次启动就变黑。
- `Tasks`：两端都写，按整条覆盖（目前没有合并语义，见第 6 节）。
- `state.json`：移动端私有，桌面不看。

### 4.3 唯一性

- 接收方（读取）负责修 `Id` 冲突：保留字段，只换 `Id`。
- 空标题的行读取时丢弃。

## 5. 怎么验

```powershell
# 桌面端：读金标样本 → 写回 → 逐字段核对（CI 里也会跑）
dotnet run --project tools/contract-check/ContractCheck.csproj -- tests/golden/data-v2.json

# 移动端：解析金标样本 + Id 冲突 + 保存保留空字段（CI 里 flutter test 跑）
cd mobile; flutter test test/data_contract_test.dart

# 两端静态检查
powershell -File mobile/tool/check.ps1
```

金标样本：`tests/golden/data-v2.json`（一端有全部字段的任务 + 一条最小任务 + 未知字段 `FutureField` / 顶层 `Desktop` 段）。

## 6. 已知限制

- 没有 `UpdatedAt`、没有删除墓碑，两端都是**整条覆盖**：谁后保存谁赢。同步功能要先补这两项，否则会放大冲突。
- 桌面端暂时没有 `Note` / `SubTasks` 的编辑界面，只负责保存与写回。
- `Version` 没有迁移逻辑：结构真要破坏性变更时，升 `Version` 并在两端加迁移分支。
