"""Generate the FireTick application icon:
a warm terracotta rounded square with a cream check mark.
Output: FireTick/Assets/app.ico (multi-size) + preview PNG.
"""
import os
from PIL import Image, ImageDraw

ACCENT = (217, 119, 87, 255)   # #D97757 terracotta
CREAM = (250, 249, 245, 255)   # #FAF9F5

S = 1024
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)

# rounded square background
pad = 64
radius = 200
d.rounded_rectangle([pad, pad, S - pad, S - pad], radius=radius, fill=ACCENT)

# check mark (thick, rounded caps)
w = 74
pts = [(300, 540), (452, 690), (730, 372)]
d.line(pts, fill=CREAM, width=w, joint="curve")
# round the two end caps
for (x, y) in (pts[0], pts[2]):
    d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=CREAM)
# fill the elbow joint nicely
for (x, y) in (pts[1],):
    d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=CREAM)

out_dir = os.path.join(os.path.dirname(__file__), "..", "Assets")
out_dir = os.path.abspath(out_dir)
os.makedirs(out_dir, exist_ok=True)

sizes = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256]
img.save(os.path.join(out_dir, "app.ico"), format="ICO", sizes=[(s, s) for s in sizes])
img.resize((256, 256), Image.LANCZOS).save(os.path.join(out_dir, "app-preview.png"))
print("icon written:", os.path.join(out_dir, "app.ico"))
