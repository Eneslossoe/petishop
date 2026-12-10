"""PETISHOP brand: emblem (shopping bag with a paw print) and wordmark.

Everything is drawn as SVG paths (no <text>), so Godot's SVG importer and any
viewer render it the same. The letters are Barlow Condensed (SIL OFL, in
assets/fonts) converted to outlines.

Writes assets/ui/logo.svg, logo_mark.svg, icon.svg, logo.png, logo_mark.png and
the Android launcher icons (replaces the old tools/gen_icons.py). Usage: python3 tools/brand/make_logo.py
"""
import io
import os

import cairosvg
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
UI = os.path.join(ROOT, "assets", "ui")
FONT_B = os.path.join(ROOT, "assets", "fonts", "BarlowCondensed_700Bold.ttf")
FONT_S = os.path.join(ROOT, "assets", "fonts", "BarlowCondensed_600SemiBold.ttf")

ORANGE = "#ED8C33"
ORANGE_HI = "#F6A24C"
ORANGE_LO = "#D9741E"
CREAM = "#F5F0E6"
INK = "#121418"
INK_HI = "#1E232A"
DIM = "#A9A49A"


def text_path(font_path, text, size, tracking=0.0):
    """SVG path data for text at the origin (baseline y=0), and its width."""
    f = TTFont(font_path)
    gs = f.getGlyphSet()
    cmap = f.getBestCmap()
    upm = f["head"].unitsPerEm
    s = size / upm
    x = 0.0
    parts = []
    for i, ch in enumerate(text):
        g = cmap[ord(ch)]
        pen = SVGPathPen(gs)
        gs[g].draw(TransformPen(pen, (s, 0, 0, -s, x, 0)))
        parts.append(pen.getCommands())
        x += gs[g].width * s
        if i < len(text) - 1:
            x += tracking
    return " ".join(parts), x


def cap_height(font_path, size):
    f = TTFont(font_path)
    return f["OS/2"].sCapHeight * size / f["head"].unitsPerEm


# --- emblem, drawn in a 100 x 100 box -------------------------------------------------
PAW = (
    # main pad: soft rounded triangle with a three-lobed base
    '<path d="M50 50.5C58.5 50.5 64.8 56 69.6 63.2C73.6 69.2 78 73.8 76.6 80.6C75.3 86.8 69.2 89.4 '
    '62.8 87.6C58.4 86.4 54.6 84.6 50 84.6C45.4 84.6 41.6 86.4 37.2 87.6C30.8 89.4 24.7 86.8 23.4 '
    '80.6C22 73.8 26.4 69.2 30.4 63.2C35.2 56 41.5 50.5 50 50.5Z"/>'
    '<ellipse cx="0" cy="0" rx="8.6" ry="11.2" transform="translate(22.5 47.5) rotate(-24)"/>'
    '<ellipse cx="0" cy="0" rx="9.2" ry="12.2" transform="translate(38.6 30.5) rotate(-8)"/>'
    '<ellipse cx="0" cy="0" rx="9.2" ry="12.2" transform="translate(61.4 30.5) rotate(8)"/>'
    '<ellipse cx="0" cy="0" rx="8.6" ry="11.2" transform="translate(77.5 47.5) rotate(24)"/>'
)


def emblem(uid):
    """Shopping bag with a paw print cut-out look; 100 x 100 units."""
    return (
        f'<defs><linearGradient id="bag{uid}" x1="0" y1="0" x2="0" y2="1">'
        f'<stop offset="0" stop-color="{ORANGE_HI}"/><stop offset="1" stop-color="{ORANGE_LO}"/>'
        f'</linearGradient></defs>'
        # handle
        f'<path d="M35 37V29.5C35 19.5 41.5 13 50 13C58.5 13 65 19.5 65 29.5V37" fill="none" '
        f'stroke="{ORANGE}" stroke-width="7.5" stroke-linecap="round"/>'
        # bag body: slightly tapered, soft corners
        f'<path d="M19.5 33H80.5C83.6 33 86.1 35.4 86.3 38.5L89.4 87.2C89.6 90.9 86.7 94 83 94H17'
        f'C13.3 94 10.4 90.9 10.6 87.2L13.7 38.5C13.9 35.4 16.4 33 19.5 33Z" fill="url(#bag{uid})"/>'
        # handle rivets
        f'<circle cx="35" cy="40" r="2.3" fill="{INK}" opacity="0.28"/>'
        f'<circle cx="65" cy="40" r="2.3" fill="{INK}" opacity="0.28"/>'
        # paw
        f'<g fill="{CREAM}" transform="translate(50 68) scale(0.5) translate(-50 -57)">{PAW}</g>'
    )


def svg(w, h, body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w:g}" height="{h:g}" '
            f'viewBox="0 0 {w:g} {h:g}">{body}</svg>\n')


def write(name, data):
    with open(os.path.join(UI, name), "w", encoding="utf-8") as f:
        f.write(data)


def png(svg_text, width, out=None, height=None):
    data = cairosvg.svg2png(bytestring=svg_text.encode(), output_width=width,
                            output_height=height)
    img = Image.open(io.BytesIO(data)).convert("RGBA")
    if out:
        img.save(os.path.join(UI, out) if not os.path.isabs(out) else out, optimize=True)
    return img


def lockup(dark_text=False):
    """Emblem left, PETISHOP + tagline right."""
    word_size = 150.0
    pe, pe_w = text_path(FONT_B, "PETI", word_size, tracking=3.0)
    sh, sh_w = text_path(FONT_B, "SHOP", word_size, tracking=3.0)
    cap = cap_height(FONT_B, word_size)
    tag, tag_w = text_path(FONT_S, "PET SHOP SIMULATOR", 38.0, tracking=9.5)
    mark = 168.0
    gap = 34.0
    x0 = mark + gap
    word_w = pe_w + 3.0 + sh_w
    top = 16.0
    base = top + cap
    tag_base = base + 54.0
    w = x0 + max(word_w, tag_w) + 6.0
    h = tag_base + 12.0
    mark_y = (h - mark) / 2.0 - 2.0
    first = INK if dark_text else CREAM
    body = (
        f'<g transform="translate(0 {mark_y:.1f}) scale({mark / 100:.4f})">{emblem("L")}</g>'
        f'<path transform="translate({x0:.1f} {base:.1f})" fill="{first}" d="{pe}"/>'
        f'<path transform="translate({x0 + pe_w + 3.0:.1f} {base:.1f})" fill="{ORANGE}" d="{sh}"/>'
        f'<path transform="translate({x0 + 2:.1f} {tag_base:.1f})" fill="{DIM if not dark_text else "#5C5850"}" d="{tag}"/>'
    )
    return svg(w, h, body), w, h


def app_icon(size=256, rounded=True):
    r = size * 0.18 if rounded else 0
    m = size * 0.15
    return svg(size, size,
               f'<defs><radialGradient id="bg" cx="0.5" cy="0.38" r="0.75">'
               f'<stop offset="0" stop-color="{INK_HI}"/><stop offset="1" stop-color="{INK}"/></radialGradient></defs>'
               f'<rect width="{size}" height="{size}" rx="{r:.1f}" fill="url(#bg)"/>'
               f'<g transform="translate({m:.1f} {m * 0.92:.1f}) scale({(size - 2 * m) / 100:.4f})">{emblem("I")}</g>')


def main():
    # vector files used by the game / editor
    mark_svg = svg(100, 100, emblem("M"))
    write("logo_mark.svg", mark_svg)
    lk, lw, lh = lockup()
    write("logo.svg", lk)
    write("icon.svg", app_icon(256))
    # raster: main menu logo and the Android launcher icons
    png(lk, 1400, "logo.png")
    png(mark_svg, 256, "logo_mark.png")
    png(app_icon(192), 192, "icon_192.png")
    # adaptive foreground: the bag stays inside the 264 px safe circle
    fg = svg(432, 432, f'<g transform="translate({216 - 50 * 2.3:.1f} {216 - 53.5 * 2.3:.1f}) scale(2.3)">{emblem("F")}</g>')
    png(fg, 432, "icon_fg_432.png")
    bg = svg(432, 432, f'<defs><radialGradient id="bg" cx="0.5" cy="0.4" r="0.75">'
                       f'<stop offset="0" stop-color="{INK_HI}"/><stop offset="1" stop-color="{INK}"/>'
                       f'</radialGradient></defs><rect width="432" height="432" fill="url(#bg)"/>')
    png(bg, 432, "icon_bg_432.png")
    print("logo %.0f x %.0f" % (lw, lh))


if __name__ == "__main__":
    main()
