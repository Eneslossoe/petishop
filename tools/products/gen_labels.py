#!/usr/bin/env python3
"""Generate packaging artwork (albedo atlases) for every product in data/products.json
and the shared ORM map for each packaging type.

    python3 tools/products/gen_labels.py

Output: assets/products/labels/<id>.png and assets/products/orm/<mesh>.png
UV atlas layouts (Blender convention, v = 0 at the bottom) are shared with
tools/blender/build_products.py through LAYOUTS below.
"""
import json
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FONTS = os.path.join(ROOT, "assets", "fonts")
OUT = os.path.join(ROOT, "assets", "products")
SS = 2  # supersampling for crisp vector shapes

# region name -> (u0, v0, u1, v1) in Blender UV space (v up)
LAYOUTS = {
    "bag": {"front": (0.0, 0.0, 0.5, 1.0), "back": (0.5, 0.0, 1.0, 1.0)},
    "can": {"label": (0.0, 0.0, 1.0, 0.75), "lid": (0.0, 0.75, 0.25, 1.0), "rim": (0.25, 0.75, 0.5, 1.0)},
    "box": {"front": (0.0, 0.3, 0.5, 1.0), "back": (0.5, 0.3, 1.0, 1.0), "left": (0.0, 0.0, 0.25, 0.3),
            "right": (0.25, 0.0, 0.5, 0.3), "top": (0.5, 0.0, 0.75, 0.3), "bottom": (0.75, 0.0, 1.0, 0.3)},
    "canister": {"label": (0.0, 0.0, 1.0, 0.8), "cap": (0.0, 0.8, 0.5, 1.0), "lid": (0.5, 0.8, 1.0, 1.0)},
    "bottle": {"label": (0.0, 0.0, 1.0, 0.7), "body": (0.0, 0.7, 0.5, 1.0), "cap": (0.5, 0.7, 1.0, 1.0)},
    "ball": {"all": (0.0, 0.0, 1.0, 1.0)},
    "rope": {"all": (0.0, 0.0, 1.0, 1.0)},
    "card": {"front": (0.0, 0.0, 0.5, 1.0), "back": (0.5, 0.0, 0.9, 1.0), "strap": (0.9, 0.0, 1.0, 0.5),
             "metal": (0.9, 0.5, 1.0, 1.0)},
    "bowl": {"all": (0.0, 0.0, 1.0, 1.0)},
}
MESH_LAYOUT = {
    "bag_large": "bag", "bag_medium": "bag", "bag_litter": "bag", "pouch_standup": "bag", "can": "can",
    "can_small": "can", "box_carton": "box", "box_cage": "box", "canister": "canister", "bottle": "bottle", "ball": "ball",
    "rope_toy": "rope", "card_leash": "card", "card_collar": "card", "bowl": "bowl",
}
# physical panel sizes (w, h) in metres, used to keep artwork proportions correct
PANEL = {
    "bag_large": (0.36, 0.56), "bag_medium": (0.26, 0.40), "bag_litter": (0.40, 0.50), "pouch_standup": (0.16, 0.24),
    "can": (math.pi * 0.085, 0.112), "can_small": (math.pi * 0.074, 0.044), "box_carton": (0.21, 0.13), "box_cage": (0.44, 0.34),
    "canister": (math.pi * 0.075, 0.11), "bottle": (math.pi * 0.066, 0.13), "card_leash": (0.11, 0.3),
    "card_collar": (0.11, 0.24),
}
ATLAS = 1024


def font(name, size):
    return ImageFont.truetype(os.path.join(FONTS, name), int(size))


def hexc(h, a=255):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (a,)


def mix(c1, c2, t):
    return tuple(int(c1[i] * (1 - t) + c2[i] * t) for i in range(3)) + (255,)


def region_px(reg, size=ATLAS):
    u0, v0, u1, v1 = reg
    return (int(u0 * size), int((1 - v1) * size), int(u1 * size), int((1 - v0) * size))


# ----------------------------------------------------------------------------- icons
def icon(draw, kind, cx, cy, s, col, bg):
    """Minimal flat silhouettes (s = overall size in px)."""
    e = lambda x0, y0, x1, y1, c=col: draw.ellipse((cx + x0 * s, cy + y0 * s, cx + x1 * s, cy + y1 * s), fill=c)
    p = lambda pts, c=col: draw.polygon([(cx + x * s, cy + y * s) for x, y in pts], fill=c)
    if kind == "dog":
        # retriever head in profile, facing right
        p([(-0.30, 0.02), (0.10, 0.06), (0.24, 0.50), (-0.40, 0.50)])          # neck / chest
        e(-0.30, -0.34, 0.16, 0.10)                                             # skull
        draw.rounded_rectangle((cx + 0.02 * s, cy - 0.16 * s, cx + 0.47 * s, cy + 0.06 * s),
                               radius=0.08 * s, fill=col)                       # muzzle
        p([(-0.02, -0.30), (0.12, -0.22), (0.10, -0.14), (-0.04, -0.18)])       # stop / brow
        e(0.40, -0.17, 0.50, -0.07)                                             # nose
        e(0.045, -0.20, 0.095, -0.15, bg)                                       # eye
        draw.line((cx + 0.18 * s, cy + 0.03 * s, cx + 0.42 * s, cy + 0.0 * s), fill=bg, width=max(1, int(0.012 * s)))
        p([(-0.20, -0.30), (-0.02, -0.27), (-0.06, 0.08), (-0.26, 0.10)], bg)  # ear outline gap
        p([(-0.19, -0.28), (-0.04, -0.26), (-0.08, 0.06), (-0.24, 0.08)])       # drop ear
        e(-0.25, -0.02, -0.07, 0.14)                                            # rounded ear tip
    elif kind == "cat":
        e(-0.3, 0.0, 0.3, 0.5)                              # body
        e(-0.2, -0.38, 0.2, 0.02)                           # head
        p([(-0.2, -0.24), (-0.17, -0.5), (-0.04, -0.34)])
        p([(0.2, -0.24), (0.17, -0.5), (0.04, -0.34)])
        e(-0.1, -0.22, -0.04, -0.16, bg)
        e(0.04, -0.22, 0.1, -0.16, bg)
        draw.arc((cx + 0.12 * s, cy + 0.05 * s, cx + 0.62 * s, cy + 0.55 * s), 200, 20, fill=col, width=int(0.07 * s))
    elif kind == "fish":
        e(-0.42, -0.2, 0.25, 0.2)
        p([(0.18, 0.0), (0.48, -0.24), (0.42, 0.0), (0.48, 0.24)])
        p([(-0.15, -0.17), (0.05, -0.36), (0.12, -0.16)])
        e(-0.3, -0.07, -0.22, 0.01, bg)
    elif kind == "bird":
        e(-0.3, -0.12, 0.25, 0.32)
        e(-0.38, -0.36, -0.02, -0.02)
        p([(-0.38, -0.22), (-0.5, -0.17), (-0.37, -0.13)])
        p([(0.18, 0.05), (0.5, 0.32), (0.22, 0.28)])
        e(-0.27, -0.25, -0.21, -0.19, bg)
    elif kind == "rabbit":
        e(-0.3, 0.0, 0.32, 0.48)
        e(-0.28, -0.3, 0.06, 0.06)
        e(-0.24, -0.72, -0.1, -0.2)
        e(-0.08, -0.7, 0.06, -0.2)
        e(-0.16, -0.17, -0.1, -0.11, bg)
    elif kind == "lizard":
        # gecko from above, head up, tail curling down-right
        e(-0.13, -0.30, 0.13, 0.22)                                   # body
        e(-0.11, -0.50, 0.11, -0.24)                                  # head
        for sx in (-1, 1):                                            # splayed legs + toe pads
            p([(0.08 * sx, -0.16), (0.36 * sx, -0.30), (0.40 * sx, -0.25), (0.10 * sx, -0.08)])
            p([(0.08 * sx, 0.10), (0.36 * sx, 0.26), (0.32 * sx, 0.31), (0.06 * sx, 0.18)])
            e(0.34 * sx - 0.05, -0.34, 0.34 * sx + 0.05, -0.24)
            e(0.34 * sx - 0.05, 0.24, 0.34 * sx + 0.05, 0.34)
        draw.arc((cx - 0.02 * s, cy + 0.10 * s, cx + 0.40 * s, cy + 0.52 * s), 90, 330, fill=col, width=int(0.07 * s))
        e(-0.07, -0.44, -0.02, -0.39, bg)
        e(0.02, -0.44, 0.07, -0.39, bg)
    elif kind == "snake":
        # S-curved snake gliding left, tail tapering to the right
        pts = [(cx + (0.42 - 0.84 * t) * s, cy + 0.16 * s * math.sin(t * math.pi * 2.2) + 0.04 * s)
               for t in [i / 40 for i in range(41)]]
        for i in range(40):
            t = i / 40
            w = int((0.025 + 0.075 * min(1.0, t * 1.8)) * s)
            draw.line((pts[i], pts[i + 1]), fill=col, width=w)
            draw.ellipse((pts[i + 1][0] - w / 2, pts[i + 1][1] - w / 2, pts[i + 1][0] + w / 2, pts[i + 1][1] + w / 2), fill=col)
        hx, hy = pts[-1]
        draw.ellipse((hx - 0.13 * s, hy - 0.075 * s, hx + 0.03 * s, hy + 0.075 * s), fill=col)
        draw.ellipse((hx - 0.085 * s, hy - 0.045 * s, hx - 0.05 * s, hy - 0.01 * s), fill=bg)
        draw.line((hx - 0.13 * s, hy + 0.01 * s, hx - 0.21 * s, hy + 0.01 * s), fill=col, width=max(1, int(0.012 * s)))
    else:  # paw
        e(-0.22, -0.02, 0.22, 0.34)
        for (x, y) in ((-0.3, -0.24), (-0.1, -0.4), (0.1, -0.4), (0.3, -0.24)):
            e(x - 0.09, y - 0.11, x + 0.09, y + 0.11)


def paw(draw, cx, cy, s, col):
    icon(draw, "paw", cx, cy, s, col, col)


# ----------------------------------------------------------------------------- text helpers
def text_c(draw, cx, y, txt, f, fill, tracking=0):
    if tracking:
        widths = [draw.textlength(ch, font=f) + tracking for ch in txt]
        x = cx - sum(widths) / 2
        for ch, w in zip(txt, widths):
            draw.text((x, y), ch, font=f, fill=fill)
            x += w
    else:
        w = draw.textlength(txt, font=f)
        draw.text((cx - w / 2, y), txt, font=f, fill=fill)


def fit_font(draw, txt, name, max_w, start):
    size = start
    while size > 8:
        f = font(name, size)
        if draw.textlength(txt, font=f) <= max_w:
            return f
        size -= 2
    return font(name, 8)


def wrap(draw, txt, f, max_w):
    words, lines, cur = txt.split(), [], ""
    for w in words:
        t = (cur + " " + w).strip()
        if draw.textlength(t, font=f) <= max_w:
            cur = t
        else:
            lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines


# ----------------------------------------------------------------------------- barcode
_L = ["0001101", "0011001", "0010011", "0111101", "0100011", "0110001", "0101111", "0111011", "0110111", "0001011"]
_G = ["0100111", "0110011", "0011011", "0100001", "0011101", "0111001", "0000101", "0010001", "0001001", "0010111"]
_R = ["1110010", "1100110", "1101100", "1000010", "1011100", "1001110", "1010000", "1000100", "1001000", "1110100"]
_P = ["LLLLLL", "LLGLGG", "LLGGLG", "LLGGGL", "LGLLGG", "LGGLLG", "LGGGLL", "LGLGLG", "LGLGGL", "LGGLGL"]


def ean13(code12):
    s = sum(int(d) * (3 if i % 2 else 1) for i, d in enumerate(code12))
    full = code12 + str((10 - s % 10) % 10)
    bits = "101"
    for i, d in enumerate(full[1:7]):
        bits += (_L if _P[int(full[0])][i] == "L" else _G)[int(d)]
    bits += "01010"
    for d in full[7:]:
        bits += _R[int(d)]
    return full, bits + "101"


def barcode(draw, x, y, w, h, seed):
    r = random.Random(seed)
    full, bits = ean13("5" + "".join(str(r.randint(0, 9)) for _ in range(11)))
    draw.rectangle((x - 6, y - 6, x + w + 6, y + h + 26), fill=(255, 255, 255, 255))
    mw = w / len(bits)
    for i, b in enumerate(bits):
        if b == "1":
            guard = i < 3 or 45 <= i < 50 or i >= len(bits) - 3
            draw.rectangle((x + i * mw, y, x + (i + 1) * mw - 0.2, y + h + (10 if guard else 0)), fill=(15, 15, 15, 255))
    f = font("Inter_500Medium.ttf", max(10, h * 0.22))
    text_c(draw, x + w / 2, y + h + 4, f"{full[0]} {full[1:7]} {full[7:]}", f, (15, 15, 15, 255))


# ----------------------------------------------------------------------------- panels
def noise_overlay(im, strength=10, seed=0):
    r = random.Random(seed)
    n = Image.effect_noise(im.size, strength).convert("L").filter(ImageFilter.GaussianBlur(0.6))
    tint = Image.merge("RGBA", (n, n, n, Image.new("L", im.size, 18)))
    return Image.alpha_composite(im, tint) if r else im


def front_panel(p, w_m, h_m, px_per_m=1800):
    W, H = int(w_m * px_per_m) * SS, int(h_m * px_per_m) * SS
    c0, c1, c2 = hexc(p["palette"][0]), hexc(p["palette"][1]), hexc(p["palette"][2])
    im = Image.new("RGBA", (W, H), c0)
    d = ImageDraw.Draw(im)
    for y in range(H):  # soft vertical gradient
        t = y / H
        d.line((0, y, W, y), fill=mix(mix(c0, (255, 255, 255), 0.08), c0, min(1, t * 1.6)))
    m = W * 0.07
    # brand block
    fb = fit_font(d, p["brand"].upper(), "BarlowCondensed_700Bold.ttf", W - 2 * m, H * 0.1)
    text_c(d, W / 2, H * 0.045, p["brand"].upper(), fb, c1, tracking=W * 0.008)
    ft = font("Inter_500Medium.ttf", H * 0.018)
    tag = {"toys": "MADE FOR PLAY", "accessories": "OUTDOOR GEAR", "care": "GROOMING ESSENTIALS",
           "litter": "CLEAN HOME CARE", "aquatics": "AQUARIUM SCIENCE", "reptiles": "EXOTIC NUTRITION",
           "habitats": "HOMES FOR SMALL PETS"}.get(p["category"], "CRAFTED NUTRITION")
    text_c(d, W / 2, H * 0.045 + fb.size * 1.12, f"{tag}  ·  EST. 2009", ft, mix(c1, c0, 0.35))
    d.rectangle((m, H * 0.19, W - m, H * 0.19 + H * 0.006), fill=c2)
    # hero window
    top, bot = H * 0.23, H * 0.70
    d.rounded_rectangle((m, top, W - m, bot), radius=W * 0.06, fill=c1)
    if H < W * 1.3:
        # compact (cans, short tins): icon left, product line right
        ih = bot - top
        icon(d, p["art"], m + ih * 0.55, top + ih * 0.5, ih * 0.62, c0, c1)
        tx = m + ih * 1.05
        fl = fit_font(d, p["line"], "BarlowCondensed_700Bold.ttf", W - tx - m * 1.4, ih * 0.36)
        d.text((tx, top + ih * 0.2), p["line"], font=fl, fill=c0)
        fv = fit_font(d, p["variant"], "Inter_600SemiBold.ttf", W - tx - m * 1.4, ih * 0.12)
        d.text((tx, top + ih * 0.2 + fl.size * 1.1), p["variant"], font=fv, fill=mix(c0, c1, 0.25))
    else:
        icon(d, p["art"], W * 0.5, top + (bot - top) * 0.36, min(W, H) * 0.38, c0, c1)
        fl = fit_font(d, p["line"], "BarlowCondensed_700Bold.ttf", W - 2.6 * m, H * 0.085)
        text_c(d, W / 2, top + (bot - top) * 0.66, p["line"], fl, c0)
        fv = fit_font(d, p["variant"], "Inter_600SemiBold.ttf", W - 2.8 * m, H * 0.03)
        text_c(d, W / 2, top + (bot - top) * 0.66 + fl.size * 1.1, p["variant"], fv, mix(c0, c1, 0.25))
    # badge
    if p.get("badge") and H >= W * 1.3:
        r = W * 0.12
        bx, by = W - m - r * 0.55, top + r * 0.75
        d.ellipse((bx - r, by - r, bx + r, by + r), fill=c2)
        d.ellipse((bx - r * 0.9, by - r * 0.9, bx + r * 0.9, by + r * 0.9), outline=c1, width=max(2, int(r * 0.03)))
        words = p["badge"].split()
        fbd = fit_font(d, max(words, key=len), "BarlowCondensed_700Bold.ttf", r * 1.45, r * 0.5)
        lh = fbd.size * 1.0
        y0 = by - lh * len(words) / 2
        for i, wd in enumerate(words):
            text_c(d, bx, y0 + i * lh - fbd.size * 0.1, wd, fbd, c1)
    # footer
    fs = fit_font(d, p["size_label"], "BarlowCondensed_700Bold.ttf", W * 0.5, H * 0.075)
    d.text((m, H * 0.76), p["size_label"], font=fs, fill=c1)
    fsm = font("Inter_500Medium.ttf", H * 0.017)
    desc = {"dog_food": "Complete food for dogs", "cat_food": "Complete food for cats", "treats": "Complementary treat",
            "litter": "Natural clumping clay", "aquatics": "For tropical aquariums", "birds_small": "Daily nutrition",
            "care": "Dermatologically tested", "toys": "Durable play", "accessories": "Built to last",
            "reptiles": "For insect- and meat-eating reptiles",
            "habitats": "Easy tool-free assembly"}[p["category"]]
    tail = ". Built from recyclable materials." if p["category"] == "habitats" else ". Made with responsibly sourced ingredients."
    for i, line in enumerate(wrap(d, desc + tail, fsm, W * 0.5)):
        d.text((m, H * 0.76 + fs.size * 1.15 + i * fsm.size * 1.3), line, font=fsm, fill=mix(c1, c0, 0.25))
    paw(d, W - m - H * 0.06, H * 0.86, H * 0.11, c2)
    d.rectangle((0, H - H * 0.035, W, H), fill=c2)
    im = noise_overlay(im, 12, 1)
    return im.resize((W // SS, H // SS), Image.LANCZOS)


INGREDIENTS = {
    "dog_food": "Deboned chicken (28%), dried chicken protein (20%), brown rice (14%), oats, chicken fat, beet pulp, "
                "salmon oil (2%), dried egg, linseed, brewers yeast, minerals, chicory root (FOS), yucca extract.",
    "cat_food": "Fresh turkey (26%), dried poultry protein (22%), rice, animal fat, pea protein, dried cranberries (1%), "
                "fish oil, cellulose, minerals, taurine (0.2%), psyllium husk, marigold extract.",
    "treats": "Cereals, meat and animal derivatives (chicken 18%), vegetable protein extracts, oils and fats, minerals, "
              "derivatives of vegetable origin, yeasts, glycerol, natural antioxidants.",
    "litter": "100% natural bentonite clay. Low tracking granules. Free from fragrance and dyes.",
    "aquatics": "Fish meal, shrimp, spirulina algae (5%), wheat germ, yeast, lecithin, astaxanthin, vitamins A, D3, E, C.",
    "birds_small": "Canary seed, white millet, red millet, oat groats, linseed, niger seed, iodine grit, vitamins.",
    "care": "Aqua, sodium laureth sulfate, cocamidopropyl betaine, colloidal oatmeal (2%), glycerin, aloe vera, "
            "panthenol, citric acid, preservative.",
    "toys": "Natural rubber / cotton. Supervise play. Replace when worn.",
    "accessories": "Nylon webbing, zinc alloy hardware. Hand wash only.",
    "habitats": "Powder-coated steel wire, recyclable polypropylene base, glass (aquarium). Contents: frame, base tray, "
                "feeders, perches / filter, assembly guide. Not a toy. Keep small parts away from children.",
    "reptiles": "Whole insects / whole prey, nothing added. Thaw frozen items at room temperature before feeding. "
                "Do not refreeze. Keep out of reach of children.",
}


def back_panel(p, w_m, h_m, px_per_m=1800):
    W, H = int(w_m * px_per_m) * SS, int(h_m * px_per_m) * SS
    c0, c1, c2 = hexc(p["palette"][0]), hexc(p["palette"][1]), hexc(p["palette"][2])
    im = Image.new("RGBA", (W, H), c1)
    d = ImageDraw.Draw(im)
    m = W * 0.07
    d.rectangle((0, 0, W, H * 0.12), fill=c0)
    fb = fit_font(d, p["brand"].upper(), "BarlowCondensed_700Bold.ttf", W * 0.6, H * 0.06)
    d.text((m, H * 0.03), p["brand"].upper(), font=fb, fill=c1)
    fh = font("BarlowCondensed_700Bold.ttf", H * 0.03)
    fp = font("Inter_400Regular.ttf", H * 0.0145)
    y = H * 0.15
    feed_head = "FEEDING GUIDE" if p["category"] == "reptiles" else "FEEDING GUIDE (g/day)"
    sections = (("INGREDIENTS", INGREDIENTS[p["category"]]),
                ("ANALYTICAL CONSTITUENTS", "Protein 28%, Fat content 16%, Crude fibre 3%, Crude ash 7.5%, "
                                            "Moisture 8%, Calcium 1.2%, Phosphorus 0.9%, Omega-3 0.6%."))
    if p["category"] == "habitats":
        feed_head = "SPECIFICATIONS"
        sections = (("MATERIALS & CONTENTS", INGREDIENTS["habitats"]),
                    ("CARE", "Wipe clean with warm water and a mild detergent. Place away from draughts, "
                             "direct sunlight and radiators."))
    for head, body in sections:
        d.text((m, y), head, font=fh, fill=c0)
        y += fh.size * 1.25
        for line in wrap(d, body, fp, W - 2 * m):
            d.text((m, y), line, font=fp, fill=mix(c0, c1, 0.15))
            y += fp.size * 1.35
        y += fp.size
    # feeding table
    d.text((m, y), feed_head, font=fh, fill=c0)
    y += fh.size * 1.3
    rows = [("Weight", "Low activity", "Active"), ("5 kg", "85", "105"), ("10 kg", "140", "175"),
            ("20 kg", "235", "290"), ("30 kg", "320", "395")]
    if p["category"] == "habitats":
        rows = [("", "", "")] + [(a, b, "") for a, b in p.get("specs", [])]
    if p["category"] == "reptiles":
        rows = [("Animal", "Juvenile", "Adult"), ("Gecko", "5-8 daily", "6-10 / 2 days"),
                ("Chameleon", "5-10 daily", "8-12 / 2 days"), ("Ball python", "1 / 5 days", "1-2 / 10 days"),
                ("Turtle", "3-5 daily", "5-8 / 2 days")]
    cw = (W - 2 * m) / 3
    for i, row in enumerate(rows):
        if i % 2 == 0:
            d.rectangle((m, y - 2, W - m, y + fp.size * 1.5), fill=mix(c1, c0, 0.08))
        for j, cell in enumerate(row):
            d.text((m + j * cw + 6, y), cell, font=fp, fill=c0)
        y += fp.size * 1.6
    # barcode + lot
    bw, bh = W * 0.42, H * 0.07
    barcode(d, W - m - bw, H - bh - H * 0.08, bw, bh, p["id"])
    fsm = font("Inter_400Regular.ttf", H * 0.012)
    if p["category"] == "habitats":
        d.text((m, H - H * 0.1), f"MODEL {p['id'].upper()}  ·  2-YEAR WARRANTY", font=fsm, fill=c0)
        d.text((m, H - H * 0.08), "Assembly guide inside. Keep packaging for transport.", font=fsm, fill=c0)
    else:
        d.text((m, H - H * 0.1), f"LOT {abs(hash(p['id'])) % 99999:05d}  BEST BEFORE 06/2028", font=fsm, fill=c0)
        d.text((m, H - H * 0.08), "Store in a cool, dry place. Keep fresh water available.", font=fsm, fill=c0)
    d.rectangle((0, H - H * 0.035, W, H), fill=c2)
    return im.resize((W // SS, H // SS), Image.LANCZOS)


def solid(im, reg, col):
    ImageDraw.Draw(im).rectangle(region_px(reg), fill=col)


def paste(im, reg, panel):
    x0, y0, x1, y1 = region_px(reg)
    im.paste(panel.resize((x1 - x0, y1 - y0), Image.LANCZOS), (x0, y0))


# ----------------------------------------------------------------------------- per layout
def build_atlas(p):
    mesh = p["mesh"]
    lay = LAYOUTS[MESH_LAYOUT[mesh]]
    c0, c1, c2 = hexc(p["palette"][0]), hexc(p["palette"][1]), hexc(p["palette"][2])
    im = Image.new("RGBA", (ATLAS, ATLAS), c0)
    kind = MESH_LAYOUT[mesh]
    if kind in ("bag", "card"):
        w, h = PANEL[mesh]
        paste(im, lay["front"], front_panel(p, w, h))
        paste(im, lay["back"], back_panel(p, w, h))
        if kind == "card":
            solid(im, lay["strap"], c2)
            solid(im, lay["metal"], (170, 172, 176, 255))
    elif kind in ("can", "canister", "bottle"):
        w, h = PANEL[mesh]
        lab = Image.new("RGBA", (int(w * 2000), int(h * 2000)), c0)
        fr = front_panel(p, w / 2.2, h)
        bk = back_panel(p, w / 2.2, h)
        lab.paste(fr.resize((lab.width // 2, lab.height)), (0, 0))
        lab.paste(bk.resize((lab.width - lab.width // 2, lab.height)), (lab.width // 2, 0))
        paste(im, lay["label"], lab)
        if kind == "can":
            solid(im, lay["lid"], (196, 198, 202, 255))
            solid(im, lay["rim"], (168, 170, 174, 255))
        elif kind == "canister":
            solid(im, lay["cap"], c2)
            solid(im, lay["lid"], c1)
        else:
            solid(im, lay["body"], c1)
            solid(im, lay["cap"], c2)
    elif kind == "box":
        w, h = PANEL[mesh]
        paste(im, lay["front"], front_panel(p, w, h * 1.9))
        paste(im, lay["back"], back_panel(p, w, h * 1.9))
        for k in ("left", "right", "top", "bottom"):
            side = Image.new("RGBA", (400, 300), c0)
            sd = ImageDraw.Draw(side)
            f = fit_font(sd, p["brand"].upper(), "BarlowCondensed_700Bold.ttf", 360, 90)
            text_c(sd, 200, 80, p["brand"].upper(), f, c1)
            text_c(sd, 200, 190, p["line"], font("Inter_600SemiBold.ttf", 34), c2)
            paste(im, lay[k], side)
    elif kind == "ball":
        d = ImageDraw.Draw(im)
        im.paste(c0, (0, 0, ATLAS, ATLAS))
        for i in range(6):  # seams
            y = int(ATLAS * (0.18 + i * 0.13))
            d.line((0, y, ATLAS, y + int(ATLAS * 0.03 * math.sin(i))), fill=c1, width=10)
        f = font("BarlowCondensed_700Bold.ttf", 120)
        text_c(d, ATLAS * 0.5, ATLAS * 0.44, p["brand"].upper(), f, c1)
    elif kind == "rope":
        d = ImageDraw.Draw(im)
        for i in range(16):  # twisted colour bands along the rope
            col = (c0, c1, c2)[i % 3]
            x = int(i * ATLAS / 16)
            d.polygon([(x, ATLAS), (x + ATLAS / 16, ATLAS), (x + ATLAS / 16 + 200, 0), (x + 200, 0)], fill=col)
        d.rectangle((0, 0, ATLAS, ATLAS // 2), fill=None)
    elif kind == "bowl":
        im.paste((190, 192, 196, 255), (0, 0, ATLAS, ATLAS))
    return im.convert("RGB")


def build_orm(kind):
    """Shared ORM (R = AO, G = roughness, B = metallic) per layout."""
    im = Image.new("RGB", (256, 256), (255, 110, 0))
    lay = LAYOUTS[kind]
    s = 256

    def fill(reg, rough, metal):
        u0, v0, u1, v1 = reg
        ImageDraw.Draw(im).rectangle((u0 * s, (1 - v1) * s, u1 * s, (1 - v0) * s), fill=(255, int(rough * 255),
                                                                                          int(metal * 255)))
    if kind == "bag":
        fill((0, 0, 1, 1), 0.38, 0.0)
    elif kind == "can":
        fill(lay["label"], 0.32, 0.55)
        fill(lay["lid"], 0.22, 1.0)
        fill(lay["rim"], 0.25, 1.0)
    elif kind == "box":
        fill((0, 0, 1, 1), 0.62, 0.0)
    elif kind == "canister":
        fill(lay["label"], 0.3, 0.0)
        fill(lay["cap"], 0.4, 0.0)
        fill(lay["lid"], 0.45, 0.0)
    elif kind == "bottle":
        fill((0, 0, 1, 1), 0.28, 0.0)
    elif kind == "ball":
        fill((0, 0, 1, 1), 0.55, 0.0)
    elif kind == "rope":
        fill((0, 0, 1, 1), 0.95, 0.0)
    elif kind == "card":
        fill(lay["front"], 0.55, 0.0)
        fill(lay["back"], 0.6, 0.0)
        fill(lay["strap"], 0.7, 0.0)
        fill(lay["metal"], 0.25, 1.0)
    elif kind == "bowl":
        fill((0, 0, 1, 1), 0.34, 1.0)
    return im


def main():
    data = json.load(open(os.path.join(ROOT, "data", "products.json")))
    os.makedirs(os.path.join(OUT, "labels"), exist_ok=True)
    os.makedirs(os.path.join(OUT, "orm"), exist_ok=True)
    for p in data["products"]:
        build_atlas(p).save(os.path.join(OUT, "labels", f"{p['id']}.png"), optimize=True)
        print("label", p["id"])
    for kind in LAYOUTS:
        build_orm(kind).save(os.path.join(OUT, "orm", f"{kind}.png"))
    json.dump({"layouts": LAYOUTS, "mesh_layout": MESH_LAYOUT},
              open(os.path.join(OUT, "uv_layouts.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
