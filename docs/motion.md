# FireTick 动效规范

> 适用范围：`mobile/`（Flutter）。桌面端（WPF）本轮不对齐，见文末"待办"。
> 所有数字都来自 `mobile/lib/theme/tokens.dart` 的 `FtMotion`，改动只改那一处。

---

## 1. 一条原则

**反馈要快，结构要可读，仪式只准有一次。**

- 手指碰到的反馈 ≤160ms，快到"感觉不到在等"；
- 位置、高度、内容替换 240–340ms，慢到"看得出从哪来"；
- 一次性段落（启动、"全部完成"）才允许 ≥480ms，且**同一时刻全 App 只能有一段**。

---

## 2. 令牌表

| 令牌 | 值 | 用途 |
| --- | --- | --- |
| `press` | 90ms | 按下 |
| `quick` | 160ms | 淡入淡出、文字粗细、图标切换 |
| `enter` | 240ms | 位置插值、列表进出、进度条 |
| `collapse` | 280ms | 高度变化的折叠 |
| `stroke` | 320ms | 划线、对勾 |
| `sheet` | 340ms | 抽屉、计时坞 |
| `sheetIn` / `sheetOut` | 380 / 260ms | 底部弹层（`showModalBottomSheet` 只认时长） |
| `reveal` | 480ms | 启动揭示 |
| `exit` | 200ms | **退场**：行被移除、面板收回（比 `enter` 短） |
| `ceremony` | 720ms | **仪式**：全部完成（一次性） |
| `toast` | 2200ms | 轻提示停留 |
| `breath` | 2400ms | 环境呼吸 |
| `stagger` / `staggerLimit` | 30ms / 8 项 | 列表错开，只错开前 8 项 |

曲线：

| 名字 | 值 | 用途 |
| --- | --- | --- |
| `std` | `Cubic(0.2,0,0,1)` | 标准 |
| `enterCurve` | `Cubic(0.05,0.7,0.1,1)` | 进场：快出慢停 |
| `exitCurve` | `Cubic(0.3,0,0.8,0.15)` | 退场：慢起快走 |
| `glide` | `Cubic(0.32,0.72,0,1)` | 跟手之后的落位 |
| `sheetRise` | `Cubic(0.2,0.9,0.25,1)` | 弹层升起 |
| `releaseCurve` | `FtSpringCurve(800, 37)` | 松手回弹 |
| `overshoot` | `FtSpringCurve(420, 28)` | 约 5% 过冲：坞、收起、圆角落下 |

**禁止**：在 widget 里写 `Duration(milliseconds: …)`（物理周期如骨架呼吸除外）、写裸 `Curves.ease`。

调试用的 `FtMotion.timeScale`（默认 1，>1 更慢）只给预览台用，正式界面恒为 1。

---

## 3. 减少动画（必须全量）

系统开了"移除动画"以后：

1. 位移、缩放、旋转、模糊 **全部归零**；
2. 允许保留 ≤120ms 的透明度交叉（避免内容像被"啪"地插进来）；
3. **不能只是跳过绘制**——控制器必须真的停下（`repeat()` 不再启动）；
4. 触觉保留（它不是视觉动画）。

统一入口：

```dart
if (FtMotion.reduced(context)) return widget.child;   // 结构类
final Duration d = FtMotion.of(context, FtMotion.enter); // 隐式动画
```

覆盖清单（改动时对照）：启动揭示、级联入场、行收起、勾选、划线、滑动行、骨架屏、计时小窗、计时坞扩散、纸屑、空状态漂浮/呼吸、引导高亮、页面过场。

回归测试：`mobile/test/reduced_motion_test.dart` 断言关键组件在 reduced 下 `transientCallbackCount == 0`。

---

## 4. 两个基础件

### `FtCascadeScope` / `FtCascadeItem`（`widgets/ft_cascade.dart`）

一次入场 = **一个** `AnimationController` 驱动整组，子项按 `index` 取 `Interval`。

- 不要再用"每行一个 controller + `Future.delayed`"：20 行就是 20 个 Ticker + 20 个墙钟定时器，重建会漂移，也没法统一关掉；
- 只负责**第一次出现**；后来插入的行用 `FtDropIn`，否则新行要等前面全部演完；
- 换筛选/换视图时给 scope 换一把 `key`，自然重演。

### `FtTimelineScope`（同一文件）

页面级一条总时间轴（当前 1100ms），按毫秒窗口给各元素切槽：

| 元素 | 窗口 |
| --- | --- |
| 日期 | 60–320ms |
| 标题 | 140–620ms |
| 输入框 | 320–640ms |
| 列表 | 80ms 起，按 `stagger` 错开 |

长按顶栏标题重播整段（桌面版是 F5）。

---

## 5. 场景对照表

| 场景 | 用的东西 | 时长 / 曲线 |
| --- | --- | --- |
| 新增任务 | `FtDropIn`（该行单独落位） | enter / enterCurve |
| 删除任务 | `FtCollapse` 收高度 → 真删（下方连续上移） | exit / exitCurve |
| 勾选 | 环填色 + 对勾 + 划线 + 标题变色，同一条 320ms 时间轴 | stroke |
| 进度条 | `FtProgressBar`：先等 120ms 再长 240ms（"勾上了→总数变了"的因果） | enter |
| 切换筛选 / 视图 | 旧内容淡出 → 换数据 → 新内容淡入（始终只有一份列表，避免 GlobalKey 撞车；整页改成 sliver 后只做透明度，位移交给行入场） | exit → enter |
| 骨架屏 → 内容 | 骨架直接换掉，行用级联入场接住（sliver 版不再额外做交叉，两层淡入会打架） | — |
| 滚动 | 顶栏 64px 内出现发丝线 + 渐变；hero 轻微缩小上移；前 10 行做可见度淡入 | 跟手，无时长 |
| 打开计时坞（顶栏按钮） | 从下往上顶 | sheet |
| 打开计时坞（点小窗） | 坞在终点不动，从点击点圆形扩散揭出；小窗淡出 | sheet |
| 全部完成 | 纸屑 ≤110 片、720ms、只用三种暖色；可被减少动画关掉 | ceremony |
| 空清单引导 | 两个胶囊每 6s 依次亮 260ms | 循环，克制 |

---

## 6. 明确不做

| 做法 | 为什么不做 |
| --- | --- |
| 列表项入场放大到 1.35 | 52px 的任务行会被放大成"放大镜"，中文小字会糊 |
| 页面过场 600–900ms | 工具类 App 的耐心只有 200–340ms |
| 全屏彩色纸屑 / 循环彩带 | 破坏"单一强调色 + 米白纸"的基调 |
| 混合模式（colorBurn 等）、多层视差插画 | 我们不是插画应用，收益低、成本高 |
| 循环动画超过 1 个/屏 | 屏幕会"吵" |

---

## 7. 怎么验

```powershell
# 1) 静态检查（无需 Flutter SDK）
powershell -File mobile\tool\check.ps1

# 2) CI 里跑真正的分析器与测试
cd mobile; flutter analyze; flutter test

# 3) 抽帧核对（需要真机 + adb + ffmpeg）
powershell -File mobile\tool\frames.ps1 -Seconds 3 -Fps 60
```

- 组件预览页（`more → 组件预览`）已移除；调参靠 `FtMotion.timeScale`（临时改大看慢放，正式恒为 1）和逐帧截图；
- 抽帧图放 `docs/motion/<场景>-<改前|改后>/`，PR 描述里贴 6–8 帧。

---

## 8. 待办（留到下一轮）

- 桌面端（WPF）对齐：`UI/MotionTokens.cs` + 行收起动画 + 输入框聚焦过渡；
- 分段控件的计数也用 `FtDigitRoll`（宽度测量要跟着改，先放着）；
- 手势速度参与退场时长（`swipe_row` 现在是固定 `enter`）。
