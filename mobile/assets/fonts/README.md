# 字体（可选）

界面里的字体体系在 `lib/theme/type.dart`：

| 用途 | 字体族 | 是否必需 |
| --- | --- | --- |
| 中文正文 / 标题 | MiSans | 可选 |
| 时间、计数、进度数字 | GeistMono | 可选 |

**不放字体也能跑。** 两个字体族是通过 `fontFamilyFallback` 声明的：
系统里找不到这个名字时会自动退回系统字体（Android 上一般是 Noto Sans / Roboto），
不会报错、不会崩，只是观感差一档。

数字“等宽不跳动”**不依赖字体文件**：`type.dart` 里所有数字样式都带
`FontFeature.tabularFigures()`，系统字体本身就支持这个特性。

## 想启用字体时

1. 把字体文件放到本目录，文件名固定为：

   ```text
   assets/fonts/MiSans-Regular.ttf
   assets/fonts/MiSans-Medium.ttf
   assets/fonts/MiSans-Semibold.ttf
   assets/fonts/GeistMono-Regular.ttf
   assets/fonts/GeistMono-SemiBold.ttf
   ```

2. 打开 `mobile/pubspec.yaml` 底部的 `fonts:` 段（现在是被注释掉的），取消注释。

3. `flutter pub get` 后重新构建。

> 缺文件时 Flutter 会直接构建失败（`unable to find`），所以默认为关闭状态。

## 下载与授权

- **MiSans**：小米的官方字体，见 <https://hyperos.mi.com/font/>（下载页/授权说明以该站当期内容为准）。
  免费商用需要在页面上下载「MiSans」完整字重包，自行解压取 Regular / Medium / Semibold。
  体积提示：三个字重约 5 MB；只带 Regular + Medium 也可以，`type.dart` 会把 w600 落到系统字重。
- **GeistMono**：Vercel 的 Geist 系列，OFL-1.1，见 <https://github.com/vercel/geist-font>。

只取 TTF/OTF 文件，不要把压缩包整个提交进仓库。

## 一条命令搞定

```text
powershell -ExecutionPolicy Bypass -File mobile/tool/install_fonts.ps1 -MiSansDir <MiSans 所在目录> -GeistDir <geist-font 所在目录>
```

脚本会按上面的文件名复制到本目录，并自动取消 `mobile/pubspec.yaml` 里 `fonts:` 段的注释；
只认得上面那 5 个文件名，缺哪个就警告哪个。之后 `cd mobile && flutter pub get` 再构建即可。