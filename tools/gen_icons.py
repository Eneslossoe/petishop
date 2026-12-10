#!/usr/bin/env python3
"""App icons (Android launcher, adaptive foreground/background) from the PETISHOP mark."""
import os
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UI = os.path.join(ROOT, "assets", "ui")
FONT = os.path.join(ROOT, "assets", "fonts", "BarlowCondensed_700Bold.ttf")
BG = (18, 20, 24, 255)
ACCENT = (238, 140, 51, 255)
INK = (242, 239, 232, 255)


def mark(d, size, cx, cy, scale):
    f = ImageFont.truetype(FONT, int(120 * scale))
    d.text((cx, cy - 18 * scale), "P", font=f, fill=INK, anchor="mm")
    w, h, r = 100 * scale, 8 * scale, 4 * scale
    d.rounded_rectangle((cx - w / 2, cy + 58 * scale - h / 2, cx + w / 2, cy + 58 * scale + h / 2), r, fill=ACCENT)


def main():
    # legacy launcher icon: rounded dark tile with orange frame
    n = 192
    im = Image.new("RGBA", (n * 4, n * 4), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    s = n * 4 / 256
    d.rounded_rectangle((0, 0, n * 4 - 1, n * 4 - 1), int(40 * s), fill=BG)
    d.rounded_rectangle((18 * s, 18 * s, 238 * s, 238 * s), int(28 * s), outline=ACCENT, width=int(6 * s))
    mark(d, n * 4, n * 2, n * 2, s)
    im.resize((n, n), Image.LANCZOS).save(os.path.join(UI, "icon_192.png"))
    # adaptive icon (432 px, content inside the central 66 % safe zone)
    n = 432
    bg = Image.new("RGBA", (n, n), BG)
    bg.save(os.path.join(UI, "icon_bg_432.png"))
    fg = Image.new("RGBA", (n * 2, n * 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(fg)
    s = (n * 2) * 0.62 / 256
    c = n
    d.rounded_rectangle((c - 110 * s, c - 110 * s, c + 110 * s, c + 110 * s), int(28 * s), outline=ACCENT, width=int(6 * s))
    mark(d, n * 2, c, c, s)
    fg.resize((n, n), Image.LANCZOS).save(os.path.join(UI, "icon_fg_432.png"))
    print("icons written")


if __name__ == "__main__":
    main()
