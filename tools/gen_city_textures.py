#!/usr/bin/env python3
"""Shop sign atlas for the city (fictional shops, no real brands).

    python3 tools/gen_city_textures.py

Writes assets/textures/generated/city/shop_signs.png: 8 rows of 2048x128 px
(16:1). tools/blender/build_city.py maps each fascia sign onto one row, keeping
the text's aspect ratio. Row order must match SIGNS in build_city.py.
"""
import os

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "textures", "generated", "city", "shop_signs.png")
FONTS = os.path.join(ROOT, "assets", "fonts")

# (text, background, text colour, font, accent)
SIGNS = [
    ("NOVA CAFÉ", (28, 44, 38), (236, 222, 190), "BarlowCondensed_600SemiBold.ttf", "cup"),
    ("ECZANE", (178, 24, 30), (255, 255, 255), "Inter_700Bold.ttf", "e"),
    ("KİTAPEVİ", (24, 34, 62), (240, 236, 224), "BarlowCondensed_500Medium.ttf", None),
    ("BERBER", (18, 18, 20), (226, 226, 226), "BarlowCondensed_700Bold.ttf", "pole"),
    ("ÇİÇEKÇİ", (232, 228, 214), (52, 88, 48), "BarlowCondensed_600SemiBold.ttf", "leaf"),
    ("OPTİK", (240, 240, 238), (20, 60, 120), "Inter_600SemiBold.ttf", None),
    ("MARKET", (20, 96, 60), (255, 255, 255), "Inter_700Bold.ttf", None),
    ("FIRIN", (92, 52, 28), (246, 214, 150), "BarlowCondensed_700Bold.ttf", "wheat"),
]
W, H = 2048, 128


def row(text, bg, fg, font, accent):
    im = Image.new("RGB", (W, H), bg)
    d = ImageDraw.Draw(im)
    # subtle vertical gradient + edge shading (painted metal panel)
    for y in range(H):
        k = 1.0 + 0.10 * (0.5 - y / H)
        d.line([(0, y), (W, y)], fill=tuple(max(0, min(255, int(c * k))) for c in bg))
    d.rectangle([0, 0, W - 1, H - 1], outline=tuple(int(c * 0.6) for c in bg), width=4)
    f = ImageFont.truetype(os.path.join(FONTS, font), 92)
    bb = d.textbbox((0, 0), text, font=f)
    tw, th = bb[2] - bb[0], bb[3] - bb[1]
    x = (W - tw) // 2
    y = (H - th) // 2 - bb[1]
    # soft shadow behind the letters (raised lettering look)
    sh = Image.new("L", (W, H), 0)
    ImageDraw.Draw(sh).text((x + 3, y + 4), text, font=f, fill=150)
    sh = sh.filter(ImageFilter.GaussianBlur(3))
    im.paste(tuple(int(c * 0.45) for c in bg), (0, 0), sh)
    d = ImageDraw.Draw(im)
    d.text((x, y), text, font=f, fill=fg)
    cx = x - 90
    if accent == "e":                  # Turkish pharmacy "E" roundel
        for ax in (x - 110, x + tw + 30):
            d.ellipse([ax, 18, ax + 92, 110], fill=(255, 255, 255))
            fe = ImageFont.truetype(os.path.join(FONTS, "Inter_700Bold.ttf"), 70)
            d.text((ax + 24, 22), "E", font=fe, fill=(178, 24, 30))
    elif accent == "cup":
        d.rounded_rectangle([cx, 40, cx + 52, 98], 10, outline=fg, width=6)
        d.arc([cx + 40, 52, cx + 72, 84], -90, 90, fill=fg, width=6)
        for k in range(3):
            d.arc([cx + 8 + k * 14, 8, cx + 22 + k * 14, 34], 200, 340, fill=fg, width=4)
    elif accent == "pole":
        for ax in (x - 70, x + tw + 30):
            d.rounded_rectangle([ax, 14, ax + 34, 114], 14, fill=(240, 240, 240))
            for k in range(5):
                d.polygon([(ax, 20 + k * 20), (ax + 34, 6 + k * 20), (ax + 34, 16 + k * 20), (ax, 30 + k * 20)],
                          fill=(190, 30, 36) if k % 2 == 0 else (30, 60, 150))
    elif accent == "leaf":
        for ax in (x - 80, x + tw + 30):
            d.ellipse([ax, 30, ax + 50, 98], fill=fg)
            d.line([(ax + 25, 98), (ax + 25, 30)], fill=bg, width=4)
    elif accent == "wheat":
        for ax in (x - 70, x + tw + 30):
            d.line([(ax + 20, 112), (ax + 20, 20)], fill=fg, width=5)
            for k in range(5):
                d.ellipse([ax + 4, 22 + k * 16, ax + 20, 40 + k * 16], fill=fg)
                d.ellipse([ax + 20, 22 + k * 16, ax + 36, 40 + k * 16], fill=fg)
    return im


def main():
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    atlas = Image.new("RGB", (W, H * len(SIGNS)))
    for i, s in enumerate(SIGNS):
        atlas.paste(row(*s), (0, i * H))
    atlas.save(OUT)
    print("wrote", os.path.relpath(OUT, ROOT))


if __name__ == "__main__":
    main()
