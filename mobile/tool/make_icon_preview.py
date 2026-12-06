"""把 Android 图标排成一张对照图（docs/icon-preview.png）。

为什么要自己画：启动器会按厂商裁形状，光看 512 方图看不出装到手机上是什么样。
这张图模拟了三种常见遮罩（圆 / 圆角方 / squircle），并给出真实像素尺寸下的样子。

用法：
    python mobile/tool/make_icons.py       # 先生成素材
    python mobile/tool/make_icon_preview.py
"""
from __future__ import annotations

import pathlib

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
ICONS = ROOT / 'mobile' / 'assets' / 'icon' / 'android'
OUT = ROOT / 'docs' / 'icon-preview.png'

ACCENT = (217, 119, 87, 255)
PAPER = (245, 244, 239, 255)
INK = (31, 30, 29, 255)
INK_SOFT = (107, 106, 102, 255)
LINE = (231, 227, 217, 255)
DARK = (27, 26, 23, 255)

W, H = 1180, 980
MARGIN = 60


def font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    try:
        return ImageFont.truetype('segoeui.ttf', size)
    except OSError:
        return ImageFont.load_default(size=size)


def load(name: str) -> Image.Image:
    return Image.open(ICONS / name).convert('RGBA')


def adaptive(size: int) -> Image.Image:
    """模拟 Android 自适应图标：108dp 图层 → 中间 72dp 可见区。"""
    layer = int(round(size * 108 / 72))
    canvas = Image.new('RGBA', (layer, layer), (0, 0, 0, 0))
    canvas.paste(Image.new('RGBA', (layer, layer), ACCENT), (0, 0))
    fg = load('ic_launcher_foreground-432.png').resize((layer, layer), Image.LANCZOS)
    canvas.alpha_composite(fg)
    offset = (layer - size) // 2
    return canvas.crop((offset, offset, offset + size, offset + size))


def mask_round(img: Image.Image) -> Image.Image:
    mask = Image.new('L', img.size, 0)
    ImageDraw.Draw(mask).ellipse([0, 0, img.size[0] - 1, img.size[1] - 1], fill=255)
    out = Image.new('RGBA', img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def mask_rounded(img: Image.Image, ratio: float) -> Image.Image:
    mask = Image.new('L', img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, img.size[0] - 1, img.size[1] - 1],
        radius=int(img.size[0] * ratio),
        fill=255,
    )
    out = Image.new('RGBA', img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def mask_squircle(img: Image.Image) -> Image.Image:
    # 超椭圆，近似 Pixel / iOS 的 squircle
    size = img.size[0]
    mask = Image.new('L', img.size, 0)
    draw = ImageDraw.Draw(mask)
    n = 5.0
    points = []
    steps = 240
    for i in range(steps):
        t = 2 * 3.141592653589793 * i / steps
        cos, sin = __import__('math').cos(t), __import__('math').sin(t)
        x = (abs(cos) ** (2 / n)) * (1 if cos >= 0 else -1)
        y = (abs(sin) ** (2 / n)) * (1 if sin >= 0 else -1)
        points.append(((x + 1) / 2 * (size - 1), (y + 1) / 2 * (size - 1)))
    draw.polygon(points, fill=255)
    out = Image.new('RGBA', img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def caption(draw: ImageDraw.ImageDraw, xy: tuple[int, int], text: str) -> None:
    draw.text(xy, text, font=font(15), fill=INK_SOFT)


def main() -> None:
    canvas = Image.new('RGBA', (W, H), PAPER)
    draw = ImageDraw.Draw(canvas)

    # 一、大图 + 三种常见遮罩（启动器会按厂商裁形状，方图看不出实际效果）
    big = load('ic_launcher-512.png').resize((300, 300), Image.LANCZOS)
    canvas.alpha_composite(big, (MARGIN, 110))
    caption(draw, (MARGIN, 426), 'legacy square (512 source)')

    shapes = [
        ('circle', mask_round(adaptive(170))),
        ('rounded 22%', mask_rounded(adaptive(170), 0.22)),
        ('squircle', mask_squircle(adaptive(170))),
    ]
    x = MARGIN + 340
    for label, image in shapes:
        canvas.alpha_composite(image, (x, 120))
        caption(draw, (x, 300), label)
        x += 200

    round_icon = load('ic_launcher_round-192.png').resize((150, 150), Image.LANCZOS)
    canvas.alpha_composite(round_icon, (MARGIN, 520))
    caption(draw, (MARGIN, 676), 'legacy round')

    # 二、真实像素尺寸：浅色 / 深色启动器（底边对齐，标签在下面）
    sizes = [48, 72, 96, 144]
    strips = [
        (500, PAPER, LINE, 'light launcher'),
        (720, DARK, DARK, 'dark launcher'),
    ]
    for top, bg, outline, label in strips:
        bottom = top + 200
        draw.rounded_rectangle(
            [MARGIN + 200, top, W - MARGIN, bottom],
            radius=20,
            fill=bg,
            outline=outline,
        )
        muted = INK_SOFT if bg == PAPER else (180, 174, 161)
        draw.text((MARGIN + 222, top + 14), label, font=font(13), fill=muted)
        x = MARGIN + 232
        for size in sizes:
            icon = mask_rounded(adaptive(size), 0.24)
            canvas.alpha_composite(icon, (x, bottom - 34 - size))
            draw.text((x + 2, bottom - 26), f'{size}', font=font(12), fill=muted)
            x += size + 56

    caption(draw, (MARGIN, 944), 'adaptive icon as drawn by the launcher — sizes in px')

    canvas.convert('RGB').save(OUT, optimize=True)
    print(f'[icon_preview] {OUT}  {OUT.stat().st_size // 1024} KB')


if __name__ == '__main__':
    main()
