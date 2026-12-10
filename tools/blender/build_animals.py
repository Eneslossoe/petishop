"""Procedural aquarium fish -> assets/characters/animals/<species>.glb

    python3 -I tools/blender/build_animals.py [species ...]       (PREVIEW=<dir> renders QA shots)

Every species is built from measured proportions (body profile stations, fin / limb
outlines) and painted with its real colour pattern into a texture atlas (animal_kit.Atlas):
scale rows, fin rays, barring and spots are computed per texel, not stamped decals.

Fish are static meshes: the swimming undulation is a vertex shader in the game
(assets/shaders/fish_swim.gdshader) driven by scripts/animals/animal.gd.
"""
import math
import os
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Vector  # noqa: E402

import animal_kit as K  # noqa: E402

OUT = os.path.join(K.ROOT, "assets", "characters", "animals")

# atlas layout for fish (u0, v0, u1, v1), v from the top
FR = {
    "body": (0.0, 0.0, 0.62, 1.0),
    "caudal": (0.62, 0.0, 1.0, 0.5),
    "dorsal": (0.62, 0.5, 0.81, 0.75),
    "anal": (0.81, 0.5, 1.0, 0.75),
    "paired": (0.62, 0.75, 0.81, 1.0),
    "eye": (0.81, 0.75, 1.0, 1.0),
}


# =============================================================================== fish
def spline(pts, t):
    """Piecewise-smooth interpolation through (t, value) control points."""
    ts = [p[0] for p in pts]
    vs = [p[1] for p in pts]
    return float(np.interp(t, ts, vs)) if t <= ts[1] or t >= ts[-2] else _catmull(ts, vs, t)


def _catmull(ts, vs, t):
    i = max(0, min(len(ts) - 2, int(np.searchsorted(ts, t)) - 1))
    p0 = vs[max(0, i - 1)]
    p1, p2 = vs[i], vs[i + 1]
    p3 = vs[min(len(vs) - 1, i + 2)]
    u = (t - ts[i]) / (ts[i + 1] - ts[i])
    return 0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u
                  + (-p0 + 3 * p1 - 3 * p2 + p3) * u ** 3)


FISH = {
    # L: body length (nose to tail base), profile: (t, half-height/L, half-width/L, centre z/L)
    "goldfish": dict(
        L=0.075,
        profile=[(0.0, 0.0, 0.0, -0.01), (0.04, 0.09, 0.07, -0.005), (0.14, 0.17, 0.12, 0.0), (0.32, 0.215, 0.135, 0.01),
                 (0.52, 0.205, 0.12, 0.01), (0.74, 0.14, 0.08, 0.0), (0.9, 0.085, 0.045, 0.0), (1.0, 0.07, 0.03, 0.0)],
        caudal=dict(kind="fork", span=0.62, length=0.42, notch=0.55, droop=0.0),
        dorsal=dict(t0=0.3, t1=0.78, h=0.2), anal=dict(t0=0.72, t1=0.86, h=0.12),
        pectoral=0.17, pelvic=0.15, eye=dict(t=0.13, r=0.045, iris=(0.85, 0.6, 0.15)),
        fin_alpha=0.75),
    "neon_tetra": dict(
        L=0.03,
        profile=[(0.0, 0.0, 0.0, -0.01), (0.05, 0.08, 0.06, 0.0), (0.16, 0.13, 0.09, 0.005), (0.4, 0.15, 0.085, 0.01),
                 (0.62, 0.13, 0.07, 0.005), (0.82, 0.08, 0.045, 0.0), (1.0, 0.055, 0.025, 0.0)],
        caudal=dict(kind="fork", span=0.5, length=0.3, notch=0.75, droop=0.0),
        dorsal=dict(t0=0.45, t1=0.62, h=0.15), anal=dict(t0=0.62, t1=0.92, h=0.09),
        pectoral=0.12, pelvic=0.09, eye=dict(t=0.12, r=0.06, iris=(0.55, 0.65, 0.75)),
        fin_alpha=0.35),
    "guppy": dict(
        L=0.03,
        profile=[(0.0, 0.0, 0.0, 0.0), (0.05, 0.07, 0.06, 0.0), (0.18, 0.12, 0.09, 0.005), (0.4, 0.13, 0.085, 0.0),
                 (0.66, 0.1, 0.065, 0.0), (0.86, 0.07, 0.04, 0.0), (1.0, 0.065, 0.03, 0.0)],
        caudal=dict(kind="fan", span=0.95, length=0.85, notch=0.0, droop=0.0),
        dorsal=dict(t0=0.55, t1=0.85, h=0.22), anal=dict(t0=0.66, t1=0.8, h=0.1),
        pectoral=0.1, pelvic=0.07, eye=dict(t=0.11, r=0.06, iris=(0.7, 0.62, 0.3)),
        fin_alpha=0.85),
    "betta": dict(
        L=0.05,
        profile=[(0.0, 0.0, 0.0, 0.01), (0.05, 0.08, 0.07, 0.01), (0.18, 0.13, 0.1, 0.0), (0.4, 0.14, 0.09, 0.0),
                 (0.66, 0.12, 0.07, 0.0), (0.88, 0.09, 0.045, 0.0), (1.0, 0.08, 0.035, 0.0)],
        caudal=dict(kind="veil", span=1.2, length=0.95, notch=0.0, droop=0.25),
        dorsal=dict(t0=0.5, t1=0.98, h=0.45, trail=0.3), anal=dict(t0=0.32, t1=0.98, h=0.55, trail=0.35),
        pectoral=0.1, pelvic=0.3, eye=dict(t=0.11, r=0.05, iris=(0.15, 0.12, 0.1)),
        fin_alpha=0.9),
    "angelfish": dict(
        L=0.07,
        profile=[(0.0, 0.0, 0.0, 0.0), (0.05, 0.12, 0.05, 0.02), (0.18, 0.3, 0.07, 0.03), (0.38, 0.4, 0.075, 0.02),
                 (0.6, 0.34, 0.06, 0.0), (0.82, 0.17, 0.035, 0.0), (1.0, 0.09, 0.022, 0.0)],
        caudal=dict(kind="lyre", span=0.75, length=0.5, notch=0.35, droop=0.0),
        dorsal=dict(t0=0.3, t1=0.86, h=0.62, swept=0.75), anal=dict(t0=0.36, t1=0.86, h=0.62, swept=0.75),
        pectoral=0.12, pelvic=0.55, eye=dict(t=0.14, r=0.05, iris=(0.7, 0.2, 0.15)),
        fin_alpha=0.6),
}


def fish_profile(spec, t):
    pr = spec["profile"]
    h = spline([(p[0], p[1]) for p in pr], t)
    w = spline([(p[0], p[2]) for p in pr], t)
    z = spline([(p[0], p[3]) for p in pr], t)
    return max(h, 0.0), max(w, 0.0), z


def caudal_outline(c, L):
    """Tail fin outline in (u back from the peduncle, v up) metres."""
    span, length = c["span"] * L, c["length"] * L
    pts = []
    if c["kind"] == "fork":
        n = c["notch"]
        pts = [(0, 0.12 * span), (length * 0.6, 0.42 * span), (length, 0.5 * span), (length * (1 - 0.35 * n), 0.06 * span),
               (length * (1 - 0.5 * n), 0.0), (length * (1 - 0.35 * n), -0.06 * span), (length, -0.5 * span),
               (length * 0.6, -0.42 * span), (0, -0.12 * span)]
    elif c["kind"] == "lyre":
        pts = [(0, 0.12 * span), (length * 0.5, 0.35 * span), (length * 1.25, 0.62 * span), (length * 0.85, 0.2 * span),
               (length * 0.72, 0.0), (length * 0.85, -0.2 * span), (length * 1.25, -0.62 * span),
               (length * 0.5, -0.35 * span), (0, -0.12 * span)]
    else:   # fan / veil: rounded, wide, the veil droops
        k = 14
        for i in range(k + 1):
            a = -math.pi / 2 + math.pi * i / k
            r = 1.0 if c["kind"] == "fan" else (1.0 + 0.12 * math.sin(3 * a))
            pts.append((length * r * math.cos(a) ** 0.8, 0.5 * span * math.sin(a)))
        pts = [(0, -0.1 * span)] + pts + [(0, 0.1 * span)]
        pts = pts[::-1]
    return pts


def fin_outline(t0, t1, h, L, trail=0.0, swept=0.0, down=False):
    """Dorsal / anal fin along the body from t0..t1 (u along the body, v away from it)."""
    a, b = t0 * L, t1 * L
    H = h * L
    sgn = -1 if down else 1
    pts = [(a, 0.0)]
    if swept:
        tip = b + swept * L * 0.55
        pts += [(a + (tip - a) * 0.45, sgn * H * 0.55), (tip - 0.03 * L, sgn * H * 0.97), (tip, sgn * H),
                (tip - 0.02 * L, sgn * H * 0.85), (b + (tip - b) * 0.25, sgn * H * 0.2)]
    else:
        pts += [(a + (b - a) * 0.25, sgn * H * 0.95), (a + (b - a) * 0.55, sgn * H),
                (b + trail * L, sgn * H * (0.7 if trail else 0.45))]
    pts += [(b, 0.0)]
    return pts if not down else pts[::-1]


chaikin = K.chaikin


# ------------------------------------------------------------------- fish painting
def paint_fish(name, spec):
    A = K.Atlas(1024, 512)
    L = spec["L"]
    girth = math.pi * L * 0.2

    def body(t, s):
        n = K.noise2(t, s, 6, seed=zlib.crc32(name.encode()) % 1000)
        sc = K.hex_scales(t * L, s * girth, L / 48.0)
        edge = K.smoothstep(0.6, 1.0, sc) * 0.55 * K.smoothstep(0.04, 0.2, t) * (1 - K.smoothstep(0.9, 1.0, t))
        belly = K.smoothstep(0.55, 0.95, s)
        back = 1.0 - K.smoothstep(0.0, 0.45, s)
        rgb = np.zeros(t.shape + (3,), dtype=np.float32)
        rough = np.full(t.shape, 0.32, dtype=np.float32)
        if name == "goldfish":
            base = np.stack([0.93 + 0.04 * n, 0.36 + 0.12 * n, 0.03 + 0 * t], -1)
            base = base * (1 - 0.25 * back[..., None]) + np.array([0.98, 0.72, 0.4]) * belly[..., None] * 0.55
            rgb = base * (1 - 0.3 * edge[..., None]) + 0.1 * (1 - edge[..., None]) * np.array([1.0, 0.85, 0.5])
        elif name == "neon_tetra":
            stripe = np.exp(-((s - 0.36 - 0.03 * t) / 0.07) ** 2) * K.smoothstep(0.08, 0.16, t) * (1 - K.smoothstep(0.78, 0.86, t))
            red = K.smoothstep(0.42, 0.5, t) * K.smoothstep(0.42, 0.55, s) * (1 - K.smoothstep(0.92, 1.0, t))
            silver = np.array([0.78, 0.8, 0.82])
            rgb = silver * (0.75 + 0.25 * n[..., None]) * (1 - 0.45 * back[..., None])
            rgb = rgb * (1 - red[..., None]) + np.array([0.85, 0.08, 0.1]) * red[..., None]
            rgb = rgb * (1 - stripe[..., None]) + np.array([0.08, 0.6, 0.95]) * stripe[..., None]
            rough = rough - 0.15 * stripe
            rgb = rgb * (1 - 0.12 * edge[..., None])
        elif name == "guppy":
            spots = K.smoothstep(0.58, 0.66, K.noise2(t, s, 14, seed=7)) * K.smoothstep(0.45, 0.6, t)
            base = np.array([0.55, 0.56, 0.5]) * (0.8 + 0.3 * n[..., None])
            base = base * (1 - 0.3 * back[..., None]) + np.array([0.85, 0.85, 0.8]) * belly[..., None] * 0.5
            rgb = base * (1 - spots[..., None]) + np.array([0.95, 0.45, 0.1]) * spots[..., None]
            blue = np.exp(-((t - 0.7) / 0.08) ** 2) * np.exp(-((s - 0.45) / 0.15) ** 2)
            rgb = rgb * (1 - blue[..., None]) + np.array([0.15, 0.45, 0.85]) * blue[..., None]
            rgb = rgb * (1 - 0.15 * edge[..., None])
        elif name == "betta":
            irid = 0.5 + 0.5 * np.sin(t * 40 + s * 12 + n * 4)
            rgb = np.array([0.05, 0.12, 0.55]) * (0.7 + 0.3 * irid[..., None]) + np.array([0.3, 0.02, 0.05]) * back[..., None]
            rgb = rgb * (1 - 0.3 * edge[..., None]) + np.array([0.1, 0.3, 0.8]) * (1 - edge[..., None]) * 0.25
            rough = rough - 0.1
        elif name == "angelfish":
            bars = np.zeros_like(t)
            for c, w in ((0.13, 0.025), (0.4, 0.045), (0.72, 0.04), (0.95, 0.025)):
                bars = np.maximum(bars, np.exp(-((t - c - 0.02 * (s - 0.5)) / w) ** 4))
            base = np.array([0.78, 0.78, 0.74]) * (0.85 + 0.2 * n[..., None])
            base = base * (1 - 0.15 * back[..., None]) + np.array([0.6, 0.55, 0.4]) * back[..., None] * 0.2
            rgb = base * (1 - bars[..., None] * 0.92) + np.array([0.05, 0.05, 0.05]) * bars[..., None]
            rgb = rgb * (1 - 0.08 * edge[..., None])
        # gill line
        gill = np.exp(-((t - 0.2 + 0.12 * (s - 0.5) ** 2) / 0.008) ** 2) * K.smoothstep(0.08, 0.3, s) * (1 - K.smoothstep(0.75, 0.95, s))
        rgb = rgb * (1 - 0.18 * gill[..., None])
        # lateral line and a soft sheen band that catches the light
        lat = np.exp(-((s - 0.4 - 0.05 * t) / 0.01) ** 2) * K.smoothstep(0.22, 0.3, t) * (1 - K.smoothstep(0.92, 1.0, t))
        rgb = rgb * (1 - 0.08 * lat[..., None])
        rough = rough - 0.12 * np.exp(-((s - 0.35) / 0.18) ** 2)
        return rgb, np.ones_like(t), rough

    def fin(region):
        def f(t, s):
            n = K.noise2(t, s, 8, seed=3)
            if region == "caudal":
                ang = np.arctan2(s - 0.5, t + 0.05)
                rays = (0.5 + 0.5 * np.cos(ang * 46 + n * 2.0)) ** 3
                dist = np.clip(np.sqrt(t * t + (s - 0.5) ** 2) * 1.2, 0, 1)
            else:
                rays = (0.5 + 0.5 * np.cos((t + 0.35 * s) * 55 + n * 2.0)) ** 3
                dist = 1 - s if region != "anal" else s
            a = spec["fin_alpha"] * (0.45 + 0.55 * rays) * (0.8 + 0.2 * n) * (1 - 0.5 * K.smoothstep(0.5, 1.0, dist))
            if name == "goldfish":
                rgb = np.stack([0.98 + 0 * t, 0.46 + 0.2 * dist, 0.08 + 0.25 * dist], -1)
            elif name == "neon_tetra":
                rgb = np.stack([0.85 + 0 * t, 0.85 + 0 * t, 0.85 + 0 * t], -1)
                if region == "caudal":
                    red = np.exp(-(t / 0.25) ** 2)
                    rgb = rgb * (1 - red[..., None]) + np.array([0.8, 0.1, 0.1]) * red[..., None]
            elif name == "guppy":
                spots = K.smoothstep(0.52, 0.62, K.noise2(t, s, 9, seed=11)) * K.smoothstep(0.15, 0.4, t)
                rgb = np.array([0.95, 0.45, 0.08]) * (1 - spots[..., None]) + np.array([0.1, 0.25, 0.75]) * spots[..., None]
                rgb = rgb * (0.85 + 0.25 * rays[..., None])
                a = a * 0 + 0.85
            elif name == "betta":
                rgb = np.array([0.07, 0.18, 0.7]) * (0.75 + 0.35 * rays[..., None]) \
                    + np.array([0.45, 0.02, 0.06]) * K.smoothstep(0.1, 0.5, dist)[..., None] * 0.6
                edge_glow = K.smoothstep(0.75, 0.95, dist)
                rgb = rgb + np.array([0.2, 0.4, 0.9]) * edge_glow[..., None] * 0.4
                a = a * 0 + 0.88
            else:   # angelfish
                rgb = np.array([0.8, 0.8, 0.76]) * (0.8 + 0.2 * rays[..., None])
                bar = np.exp(-((t - 0.5) / 0.12) ** 4) if region in ("dorsal", "anal") else np.zeros_like(t)
                rgb = rgb * (1 - bar[..., None] * 0.9)
            rgb = rgb * (0.9 + 0.12 * rays[..., None])
            return rgb, a, np.full(t.shape, 0.35)
        return f

    def eye(t, s):
        # sphere UV: s = 0 at the pupil pole
        iris = np.array(spec["eye"]["iris"])
        pupil = 1 - K.smoothstep(0.17, 0.21, s)
        ring = K.smoothstep(0.17, 0.21, s) * (1 - K.smoothstep(0.36, 0.42, s))
        iris = iris * (0.75 + 0.35 * K.noise2(t, s, 20, seed=5)[..., None])
        rgb = np.zeros(t.shape + (3,), dtype=np.float32) + np.array([0.6, 0.6, 0.6])
        rgb = rgb * (1 - ring[..., None]) + iris * ring[..., None]
        rgb = rgb * (1 - pupil[..., None]) + np.array([0.01, 0.01, 0.012]) * pupil[..., None]
        return rgb, np.ones_like(t), np.full(t.shape, 0.05)

    A.region(FR["body"], body)
    for r in ("caudal", "dorsal", "anal", "paired"):
        A.region(FR[r], fin(r))
    A.region(FR["eye"], eye)
    return A


def build_fish(name):
    spec = FISH[name]
    L = spec["L"]
    A = paint_fish(name, spec)
    img = A.image(f"{name}_albedo")
    rimg = A.rough_image(f"{name}_rough")
    m_body = K.pbr_material(f"{name}_body", img, rimg, spec=0.6)
    m_fin = K.pbr_material(f"{name}_fin", img, rimg, blend="blend", double=True)
    m_eye = K.pbr_material(f"{name}_eye", img, None, spec=0.8)
    M = K.Mesh()
    # body: nose at -Y
    secs = []
    n = 34
    for i in range(n + 1):
        t = i / n
        t2 = t ** 1.6 if t < 0.25 else 0.25 ** 1.6 + (t - 0.25) * (1 - 0.25 ** 1.6) / 0.75
        h, w, z = fish_profile(spec, t2)
        blunt = math.sqrt(max(t2, 0.0) / 0.06) if t2 < 0.06 else 1.0   # rounded snout
        h = max(h * (0.55 + 0.45 * blunt) if t2 < 0.06 else h, 0.02 * blunt) * L
        w = max(w * (0.55 + 0.45 * blunt) if t2 < 0.06 else w, 0.015 * blunt) * L
        y = -L * 0.5 + t2 * L
        secs.append((Vector((0, y, z * L)), w, h, (Vector((1, 0, 0)), Vector((0, 0, 1))), 2.2))
    K.loft(M, secs, m_body, FR["body"], ring=22)
    tail = Vector((0, L * 0.5, fish_profile(spec, 1.0)[2] * L))
    c = spec["caudal"]
    droop = c.get("droop", 0.0)
    tail_pts = caudal_outline(c, L)
    if droop:   # long veil tails hang: the far edge sags
        ln = c["length"] * L
        tail_pts = [(u, v - droop * L * (u / ln) ** 2) for u, v in tail_pts]
    K.plate(M, chaikin(tail_pts), tail - Vector((0, L * 0.02, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)), m_fin, FR["caudal"],
            bend=lambda u, v: 0.06 * L * math.sin(u / L * 4.0))
    # dorsal on the back, anal on the belly (planes through the body's mid-plane)
    d = spec["dorsal"]
    top_z = lambda t: (fish_profile(spec, t)[2] + fish_profile(spec, t)[0] * 0.92) * L  # noqa: E731
    bot_z = lambda t: (fish_profile(spec, t)[2] - fish_profile(spec, t)[0] * 0.92) * L  # noqa: E731
    out = fin_outline(d["t0"], d["t1"], d["h"], L, d.get("trail", 0.0), d.get("swept", 0.0))
    out = [(u, v + top_z(min(max(u / L, 0), 1)) - 0.004 * L) for u, v in chaikin(out)]
    K.plate(M, out, Vector((0, -L * 0.5, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)), m_fin, FR["dorsal"])
    a = spec["anal"]
    out = fin_outline(a["t0"], a["t1"], a["h"], L, a.get("trail", 0.0), a.get("swept", 0.0), down=True)
    out = [(u, v + bot_z(min(max(u / L, 0), 1)) + 0.004 * L) for u, v in chaikin(out)]
    K.plate(M, out, Vector((0, -L * 0.5, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)), m_fin, FR["anal"])
    # pectorals behind the gills, pelvics under the belly
    for side in (1, -1):
        h, w, z = fish_profile(spec, 0.24)
        o = Vector((side * w * L * 0.9, -L * 0.5 + 0.24 * L, (z - h * 0.35) * L))
        pl = spec["pectoral"] * L
        K.plate(M, chaikin([(0, 0.15 * pl), (pl * 0.9, pl * 0.35), (pl, 0.0), (pl * 0.7, -pl * 0.3), (0, -0.1 * pl)]), o,
                Vector((side * 0.45, 0.89, 0)).normalized(), Vector((0, 0, 1)), m_fin, FR["paired"])
        h, w, z = fish_profile(spec, 0.42)
        o = Vector((side * w * L * 0.5, -L * 0.5 + 0.42 * L, (z - h * 0.9) * L))
        pv = spec["pelvic"] * L
        K.plate(M, chaikin([(0, 0.1 * pv), (pv * 0.6, -pv * 0.15), (pv, -pv * 0.6), (pv * 0.3, -pv * 0.25), (0, -0.1 * pv)]), o,
                Vector((side * 0.3, 0.95, 0)).normalized(), Vector((side * 0.3, 0, -1)).normalized(), m_fin, FR["paired"])
    # eyes
    e = spec["eye"]
    h, w, z = fish_profile(spec, e["t"])
    for side in (1, -1):
        hz = 0.22
        sx = w * (1 - hz ** 2.2) ** (1 / 2.2)          # body surface at that height (p = 2.2)
        cen = Vector((side * (sx * L - e["r"] * L * 0.45), -L * 0.5 + e["t"] * L, (z + h * hz) * L))
        K.sphere(M, cen, e["r"] * L, m_eye, FR["eye"], seg=14, rings=8, pole=Vector((side, -0.15, 0.05)))
    ob = M.obj(name)
    K.clean(ob, 1e-6)
    return ob


# =============================================================================== main
BUILDERS = {k: build_fish for k in FISH}


def main(names):
    pdir = os.environ.get("PREVIEW")
    for n in names:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        ob = BUILDERS[n](n)
        K.export(os.path.join(OUT, f"{n}.glb"), [ob])
        if pdir:
            os.makedirs(pdir, exist_ok=True)
            L = FISH[n]["L"] if n in FISH else 0.3
            K.preview([ob], os.path.join(pdir, f"{n}.png"), size=(700, 460),
                      cam_loc=(L * 2.4, -L * 0.9, L * 0.35), target=(0, L * 0.15, 0), lens=55)


if __name__ == "__main__":
    main(sys.argv[1:] or list(BUILDERS))
