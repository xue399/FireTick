# 启动图标素材（构建期用，不打进 APK）

这里的 PNG **不是** Flutter 的 `assets`（没写进 `pubspec.yaml`），而是给
`mobile/tool/android_patch.py` 在 CI 里拷进 Android 工程 `res/mipmap-*` 的。
所以它们不会占 APK 体积，也不会出现在 `AssetManifest` 里。

## 重新生成

```powershell
python mobile\tool\make_icons.py
```

图形与桌面版同一个（`FireTick/tools/make_icon.py`）：陶土橙 `#D97757`
圆角方块 + 奶白 `#FAF9F5` 对勾，1024 画布 4× 超采样后 LANCZOS 缩小。

## 目录里的文件

| 文件 | 去处 |
| --- | --- |
| `ic_launcher-{48,72,96,144,192}.png` | `res/mipmap-*dpi/ic_launcher.png`（旧版图标） |
| `ic_launcher_round-{...}.png` | `res/mipmap-*dpi/ic_launcher_round.png`（圆形） |
| `ic_launcher_foreground-{108,162,216,324,432}.png` | 自适应图标前景（Android 8+） |
| `ic_launcher-512.png` | 商店/文档用，不参与构建 |

自适应图标的背景是纯色 `#D97757`，写在 `res/values/colors.xml` 的
`ic_launcher_background` 里；形状由启动器决定，所以我们不画圆角。

## 改图时的注意

- 前景必须留在安全区里（108dp 画布中央 72dp，约 66%）。现在对勾占画布
  约 46%（换算到可见区约 63%），四周留得住——再大一点在圆形遮罩里就顶到边了。
- 效果对照图：`docs/icon-preview.png`（方图 / 三种遮罩 / 真实像素尺寸 / 明暗两版），
  改完跑 `python mobile\tool\make_icon_preview.py` 重新生成。
- 改完推 CI 看 `[android_patch] 图标已写入 …` 那行日志确认装进去了。
