"""生成 Android 启动图标（红陶圆角方块 + 奶白对勾）。

素材只有一份：和桌面版 `FireTick/tools/make_icon.py` 同一个图形（1024 画布，
4 倍超采样再 LANCZOS 缩小，边缘才不毛）。

产物写到 `mobile/assets/icon/android/`，由 `mobile/tool/android_patch.py` 在 CI
生成 android 工程后拷进 `res/`——仓库里不提交 `android/` 目录。

用法：
    python mobile/tool/make_icons.py

产物：
    ic_launcher-{48,72,96,144,192}.png            旧版图标（mipmap-*dpi）
    ic_launcher_round-{...}.png                   圆形图标（部分启动器用）
    ic_launcher_foreground-{108,162,216,324,432}.png  自适应图标前景（Android 8+）
    ic_launcher-512.png                           商店 / 文档用大图
    stat/ic_stat_firetick.png                     通知栏小图标（白色剪影）
"""
from __future__ import annotations

import pathlib

from PIL import Image, ImageDraw

ACCENT = (217, 119, 87, 255)   # #D97757 陶土橙
CREAM = (250, 249, 245, 255)   # #FAF9F5 奶白

S = 1024
PAD = 64
MARK_WIDTH = 74
MARK_POINTS = [(300, 540), (452, 690), (730, 372)]

#: Android 密度桶：文件夹后缀 → 旧版图标边长
DENSITIES = [
    ('mdpi', 48),
    ('hdpi', 72),
    ('xhdpi', 96),
    ('xxhdpi', 144),
    ('xxxhdpi', 192),
]

#: 自适应图标前景：108dp 画布，按密度出图
FOREGROUND = [
    ('mdpi', 108),
    ('hdpi', 162),
    ('xhdpi', 216),
    ('xxhdpi', 324),
    ('xxxhdpi', 432),
]

#: 自适应图标的安全区是 108dp 里的 72dp（约 66%）。对勾占画布约 46%，
#: 换算到可见区约 63%，四周留得住——再大一点在圆形遮罩里就显得顶到边了。
FOREGROUND_SCALE = 1.1

OUT = pathlib.Path(__file__).resolve().parents[1] / 'assets' / 'icon' / 'android'


def _draw_check(
    draw: ImageDraw.ImageDraw,
    k: float = 1.0,
    fill: tuple[int, int, int, int] = CREAM,
) -> None:
    """画对勾；[k] 是以画布中心为原点的缩放系数。"""
    def scale(point: tuple[int, int]) -> tuple[float, float]:
        x, y = point
        return (S / 2 + (x - S / 2) * k, S / 2 + (y - S / 2) * k)

    points = [scale(p) for p in MARK_POINTS]
    width = MARK_WIDTH * k
    draw.line(points, fill=fill, width=int(round(width)), joint='curve')
    # 圆头：PIL 的 line 不带 cap，自己补三个圆
    for x, y in points:
        draw.ellipse([x - width / 2, y - width / 2, x + width / 2, y + width / 2], fill=fill)


def _square(size: int) -> Image.Image:
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw.rounded_rectangle([PAD, PAD, S - PAD, S - PAD], radius=200, fill=ACCENT)
    _draw_check(draw)
    return img.resize((size, size), Image.LANCZOS)


def _round(size: int) -> Image.Image:
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw.ellipse([PAD, PAD, S - PAD, S - PAD], fill=ACCENT)
    _draw_check(draw)
    return img.resize((size, size), Image.LANCZOS)


def _foreground(size: int) -> Image.Image:
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    _draw_check(ImageDraw.Draw(img), k=FOREGROUND_SCALE)
    return img.resize((size, size), Image.LANCZOS)


def _stat(size: int = 96) -> Image.Image:
    """通知栏小图标：纯白对勾 + 透明底。

    Android 8+ 的状态栏图标会被系统当蒙版染色，必须是不透明的白色剪影；
    以前直接用启动器图标，通知在状态栏里只剩一个白块。
    """
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    _draw_check(ImageDraw.Draw(img), fill=(255, 255, 255, 255))
    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    count = 0

    for _bucket, size in DENSITIES:
        _square(size).save(OUT / f'ic_launcher-{size}.png')
        _round(size).save(OUT / f'ic_launcher_round-{size}.png')
        count += 2

    for _bucket, size in FOREGROUND:
        _foreground(size).save(OUT / f'ic_launcher_foreground-{size}.png')
        count += 1

    _square(512).save(OUT / 'ic_launcher-512.png')
    count += 1

    stat_dir = OUT / 'stat'
    stat_dir.mkdir(parents=True, exist_ok=True)
    _stat().save(stat_dir / 'ic_stat_firetick.png')
    count += 1

    print(f'[make_icons] 写出 {count} 个文件 → {OUT}')
    for path in sorted(OUT.glob('*.png')):
        print(f'  {path.name}  {path.stat().st_size // 1024} KB')


if __name__ == '__main__':
    main()
