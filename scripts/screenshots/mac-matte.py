#!/usr/bin/env python3
"""Cuts the app window out of two screenshots of the whole display (window over a black and
over a white backdrop) for scripts/screenshots/mac.sh. The two backdrops give the exact alpha of
the rounded window corners; everything else is the black shot. Saved as WebP at window size.

  mac-matte.py BLACK.png WHITE.png X Y W H OUT.webp [DISPLAY_WIDTH]     bounds and width in points

Without the width of the display the screenshots count as 2 pixels per point.
"""
import sys

from PIL import Image

black_path, white_path, x, y, w, h, out = sys.argv[1:8]
x, y, w, h = (int(v) for v in (x, y, w, h))
black = Image.open(black_path).convert("RGB")
white = Image.open(white_path).convert("RGB")
scale = black.width / int(sys.argv[8]) if len(sys.argv) > 8 else 2  # pixels per point
box = tuple(round(v * scale) for v in (x, y, x + w, y + h))
b = black.crop(box)
wh = white.crop(box)

# Only the corners are see-through: elsewhere a pixel that differs (a clock, a caret) is content.
# There alpha = 1 - (white - black): opaque pixels look the same on both backdrops.
image = b.convert("RGBA")
pb, pw, po = b.load(), wh.load(), image.load()
r = round(40 * scale)
for x0 in (0, b.width - r):
    for y0 in (0, b.height - r):
        for py in range(y0, y0 + r):
            for px in range(x0, x0 + r):
                cb, cw = pb[px, py], pw[px, py]
                alpha = min(max(1.0 - (sum(cw) - sum(cb)) / 3 / 255.0, 0.0), 1.0)
                rgb = [min(round(c / alpha), 255) if alpha > 0 else 0 for c in cb]
                po[px, py] = (*rgb, round(alpha * 255))

image = image.resize((w, h), Image.LANCZOS)
image.save(out, "WEBP", quality=85, method=6)
print(f"{out} {w}x{h}")
