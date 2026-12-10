"""Packaging meshes -> assets/models/products/<mesh>.glb (+ dims in products.json)

    python3 tools/blender/build_products.py

Each mesh has ONE material slot "product" whose UVs follow the atlas layouts in
assets/products/uv_layouts.json (written by tools/products/gen_labels.py), so any
SKU can be rendered with its own label atlas. Origin = bottom centre (cards: hang
point), front faces +z (Godot).
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
import bmesh  # noqa: E402

import lib  # noqa: E402
from lib import g  # noqa: E402

OUT = os.path.join(lib.ROOT, "assets", "models", "products")
LAYOUTS = json.load(open(os.path.join(lib.ROOT, "assets", "products", "uv_layouts.json")))["layouts"]


def ruv(region, s, t):
    """Map local (s, t) in 0..1 into an atlas region (u0, v0, u1, v1)."""
    u0, v0, u1, v1 = region
    return (u0 + (u1 - u0) * s, v0 + (v1 - v0) * t)


class MeshBuild:
    def __init__(self):
        self.verts, self.faces, self.uvs = [], [], []   # uvs per face corner

    def v(self, gx, gy, gz):
        self.verts.append(g(gx, gy, gz))
        return len(self.verts) - 1

    def f(self, idx, uv):
        self.faces.append(idx)
        self.uvs.append(uv)

    def grid(self, rows, uv_rows, flip=False):
        """rows: list of lists of vertex indices; uv_rows matching uv tuples."""
        for j in range(len(rows) - 1):
            for i in range(len(rows[j]) - 1):
                a, b, c, d = rows[j][i], rows[j][i + 1], rows[j + 1][i + 1], rows[j + 1][i]
                ua, ub, uc, ud = uv_rows[j][i], uv_rows[j][i + 1], uv_rows[j + 1][i + 1], uv_rows[j + 1][i]
                if flip:
                    self.f([a, d, c, b], [ua, ud, uc, ub])
                else:
                    self.f([a, b, c, d], [ua, ub, uc, ud])

    def build(self, name, smooth=True, sharp_deg=50):
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        me.update()
        uvl = me.uv_layers.new(name="UVMap")
        li = 0
        for poly, uvs in zip(me.polygons, self.uvs):
            for k, loop in enumerate(poly.loop_indices):
                uvl.data[loop].uv = uvs[k]
            li += 1
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        ob.data.materials.append(lib.mat("product"))
        # merge seams, fix normals
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(me)
        bm.free()
        if smooth:
            lib.shade_auto(ob, sharp_deg)
        return ob


def smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


# ----------------------------------------------------------------------------- bags
def bag(name, w, h, d, seal=0.06, nu=18, nv=26, pouch=False):
    lay = LAYOUTS["bag"]
    mb = MeshBuild()
    edge = 0.003
    panels = {}
    for side, sign, reg in (("front", 1, lay["front"]), ("back", -1, lay["back"])):
        rows, uvr = [], []
        for j in range(nv + 1):
            t = j / nv
            row, ur = [], []
            for i in range(nu + 1):
                s = i / nu
                # pillow profile; bottom gusset gives full depth, top tapers into the seal
                env = 1.0 - smoothstep(1.0 - seal * 2.6, 1.0 - seal, t)
                env *= 1.0 + 0.06 * (1.0 - t)                      # contents settle to the bottom
                prof = math.sin(math.pi * s) ** (0.45 if not pouch else 0.35)
                z = sign * (edge + (d / 2 - edge) * prof * env)
                narrow = 1.0 - 0.025 * math.sin(math.pi * t) * (1 - prof)
                x = (s - 0.5) * w * narrow * (1 if sign > 0 else -1)
                y = t * h
                row.append(mb.v(x, y, z))
                ur.append(ruv(reg, s, t))
            rows.append(row)
            uvr.append(ur)
        mb.grid(rows, uvr, flip=(sign < 0))
        panels[side] = rows
    # side seams + top seal strips (map to the front's border colour)
    fr, bk = panels["front"], panels["back"]
    strip = ruv(lay["front"], 0.01, 0.5)
    for j in range(nv):
        for (fi, bi) in ((0, nu), (nu, 0)):
            a, b2, c, d2 = fr[j][fi], fr[j + 1][fi], bk[j + 1][bi], bk[j][bi]
            q = [a, d2, c, b2] if fi == 0 else [a, b2, c, d2]
            mb.f(q, [strip] * 4)
    top = ruv(lay["front"], 0.5, 0.995)
    for i in range(nu):
        mb.f([fr[nv][i], fr[nv][i + 1], bk[nv][nu - i - 1], bk[nv][nu - i]], [top] * 4)
    # flat bottom gusset (fan from both edges)
    centre = mb.v(0, 0, 0)
    bu = ruv(lay["front"], 0.5, 0.004)
    for i in range(nu):
        mb.f([centre, fr[0][i + 1], fr[0][i]], [bu] * 3)
        mb.f([centre, bk[0][i + 1], bk[0][i]], [bu] * 3)
    mb.f([centre, fr[0][0], bk[0][nu]], [bu] * 3)
    mb.f([centre, fr[0][nu], bk[0][0]], [bu] * 3)
    return mb.build(name, sharp_deg=70)


# ----------------------------------------------------------------------------- lathe
def lathe(name, profile, segs=40, caps=True, mb=None, centre=(0.0, 0.0), axis_flip=False):
    """profile: [(radius, y, (region, t))]. Revolves around Y. Returns MeshBuild."""
    mb = mb or MeshBuild()
    cx, cz = centre
    rings = []
    for (r, y, _uv) in profile:
        ring = []
        for k in range(segs + 1):
            a = 2 * math.pi * k / segs
            # a = 0 at +z (front) so the label front faces the customer
            ring.append(mb.v(cx + r * math.sin(a), y, cz + r * math.cos(a)))
        rings.append(ring)
    for j in range(len(profile) - 1):
        reg0, t0 = profile[j][2]
        reg1, t1 = profile[j + 1][2]
        for k in range(segs):
            # label front panel is centred at u = 0.25 of the wrap; a = 0 faces the customer (+z)
            s0 = round((0.25 + k / segs) % 1.0, 9)
            s1 = s0 + 1.0 / segs
            a, b2, c, d2 = rings[j][k], rings[j][k + 1], rings[j + 1][k + 1], rings[j + 1][k]
            mb.f([a, b2, c, d2], [ruv(reg0, s0, t0), ruv(reg0, s1, t0), ruv(reg1, s1, t1), ruv(reg1, s0, t1)])
    if caps:
        for idx, (r, y, (reg, _t)) in ((0, profile[0]), (-1, profile[-1])):
            if r < 1e-4:
                continue
            c = mb.v(cx, y, cz)
            ring = rings[idx]
            for k in range(segs):
                a0 = 2 * math.pi * k / segs
                a1 = 2 * math.pi * (k + 1) / segs
                uc = ruv(reg, 0.5, 0.5)
                u0 = ruv(reg, 0.5 + 0.45 * math.sin(a0), 0.5 + 0.45 * math.cos(a0))
                u1 = ruv(reg, 0.5 + 0.45 * math.sin(a1), 0.5 + 0.45 * math.cos(a1))
                if idx == 0:
                    mb.f([c, ring[k + 1], ring[k]], [uc, u1, u0])
                else:
                    mb.f([c, ring[k], ring[k + 1]], [uc, u0, u1])
    return mb


def can(name, r, h):
    L = LAYOUTS["can"]
    lab, lid, rim = L["label"], L["lid"], L["rim"]
    b = 0.006
    prof = [
        (r - b * 0.9, 0.0, (rim, 0.0)), (r - b * 0.2, 0.002, (rim, 0.3)), (r, b, (rim, 1.0)),
        (r, b + 0.0005, (lab, 0.0)),
    ]
    beads = 5
    for i in range(1, beads + 1):  # subtle body beads
        y = b + (h - 2 * b) * i / (beads + 1)
        prof += [(r, y - 0.002, (lab, (y - 0.002 - b) / (h - 2 * b))),
                 (r - 0.0008, y, (lab, (y - b) / (h - 2 * b))),
                 (r, y + 0.002, (lab, (y + 0.002 - b) / (h - 2 * b)))]
    prof += [(r, h - b - 0.0005, (lab, 1.0)), (r, h - b, (rim, 0.0)), (r - b * 0.15, h - 0.002, (rim, 0.4)),
             (r - b * 0.1, h, (rim, 0.6)), (r - b * 0.9, h, (rim, 0.8)), (r - b * 0.9, h - 0.003, (lid, 1.0))]
    mb = lathe(name, prof, segs=44, caps=True)
    # bottom cap uses rim colour; top cap (recessed lid) uses the lid region (set via profile order)
    return mb.build(name, sharp_deg=40)


def canister(name, r, h):
    L = LAYOUTS["canister"]
    lab, cap, lid = L["label"], L["cap"], L["lid"]
    ch = 0.03
    prof = [(r - 0.004, 0.0, (cap, 0.0)), (r, 0.004, (cap, 0.3)), (r, 0.006, (lab, 0.0)),
            (r, h - ch, (lab, 1.0)), (r + 0.0015, h - ch, (cap, 0.0)), (r + 0.0015, h - 0.006, (cap, 0.7)),
            (r - 0.003, h, (cap, 1.0)), (r * 0.55, h, (lid, 0.2)), (r * 0.55, h + 0.002, (lid, 0.5)),
            (r * 0.2, h + 0.002, (lid, 0.8)), (0.0, h + 0.002, (lid, 1.0))]
    return lathe(name, prof, segs=40).build(name, sharp_deg=45)


def bottle(name, r, h):
    L = LAYOUTS["bottle"]
    lab, body, cap = L["label"], L["body"], L["cap"]
    lh = h * 0.62
    prof = [(r - 0.006, 0.0, (body, 0.0)), (r - 0.001, 0.003, (body, 0.1)), (r, 0.012, (lab, 0.0)),
            (r, 0.012 + lh, (lab, 1.0)), (r * 0.97, 0.012 + lh + 0.01, (body, 0.2)),
            (r * 0.75, h * 0.83, (body, 0.5)), (r * 0.42, h * 0.89, (body, 0.8)), (r * 0.40, h * 0.9, (cap, 0.0)),
            (r * 0.42, h * 0.9 + 0.002, (cap, 0.1)), (r * 0.42, h - 0.004, (cap, 0.8)),
            (r * 0.36, h, (cap, 0.9)), (0.0, h, (cap, 1.0))]
    return lathe(name, prof, segs=36).build(name, sharp_deg=50)


def bowl(name, r=0.105, h=0.06):
    reg = LAYOUTS["bowl"]["all"]
    prof = [(0.0, 0.004, (reg, 0.0)), (r * 0.62, 0.004, (reg, 0.2)), (r * 0.72, 0.0, (reg, 0.25)),
            (r * 0.95, h * 0.85, (reg, 0.5)), (r, h, (reg, 0.6)), (r * 0.98, h + 0.002, (reg, 0.65)),
            (r * 0.93, h * 0.9, (reg, 0.7)), (r * 0.6, 0.012, (reg, 0.9)), (0.0, 0.012, (reg, 1.0))]
    return lathe(name, prof, segs=48, caps=False).build(name, sharp_deg=60)


# ----------------------------------------------------------------------------- simple
def box_carton(name, w, h, d):
    L = LAYOUTS["box"]
    mb = MeshBuild()
    x0, x1, y0, y1, z0, z1 = -w / 2, w / 2, 0.0, h, -d / 2, d / 2
    P = lambda x, y, z: mb.v(x, y, z)
    faces = {
        "front": ([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]),
        "back": ([(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)]),
        "left": ([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)]),
        "right": ([(x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1)]),
        "top": ([(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)]),
        "bottom": ([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)]),
    }
    for k, pts in faces.items():
        idx = [P(*p) for p in pts]
        reg = L[k]
        mb.f(idx, [ruv(reg, 0, 0), ruv(reg, 1, 0), ruv(reg, 1, 1), ruv(reg, 0, 1)])
    ob = mb.build(name, smooth=False)
    lib.bevel_obj(ob, 0.0012, segments=1)
    return ob


def ball(name, r=0.0325):
    reg = LAYOUTS["ball"]["all"]
    mb = MeshBuild()
    nu, nv = 32, 16
    rows, uvr = [], []
    for j in range(nv + 1):
        th = math.pi * j / nv
        row, ur = [], []
        for i in range(nu + 1):
            ph = 2 * math.pi * i / nu
            row.append(mb.v(r * math.sin(th) * math.sin(ph), r - r * math.cos(th), r * math.sin(th) * math.cos(ph)))
            ur.append(ruv(reg, i / nu, 1 - j / nv))
        rows.append(row)
        uvr.append(ur)
    mb.grid(rows, uvr, flip=True)
    return mb.build(name, sharp_deg=89)


def rope_toy(name, length=0.34, r=0.014):
    reg = LAYOUTS["rope"]["all"]
    mb = MeshBuild()
    n, k = 60, 12
    knots = (0.08, 0.5, 0.92)
    rows, uvr = [], []
    for j in range(n + 1):
        t = j / n
        rad = r * (1.0 + 1.1 * sum(math.exp(-((t - c) / 0.045) ** 2) for c in knots))
        if t < 0.03 or t > 0.97:
            rad *= 1.25  # frayed ends
        x = (t - 0.5) * length
        row, ur = [], []
        for i in range(k + 1):
            a = 2 * math.pi * i / k
            tw = 0.0015 * math.sin(a * 3 + t * 60)  # strand twist relief
            row.append(mb.v(x, rad + (rad + tw) * math.cos(a), (rad + tw) * math.sin(a)))
            ur.append(ruv(reg, t, i / k))
        rows.append(row)
        uvr.append(ur)
    mb.grid(rows, uvr)
    return mb.build(name, sharp_deg=89)


def thin_box(mb, x0, y0, z0, x1, y1, z1, reg_front, reg_back=None, reg_edge=None):
    reg_back = reg_back or reg_front
    reg_edge = reg_edge or reg_front
    P = [mb.v(x, y, z) for (x, y, z) in ((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1),
                                         (x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0))]
    full = lambda r: [ruv(r, 0, 0), ruv(r, 1, 0), ruv(r, 1, 1), ruv(r, 0, 1)]
    mb.f([P[0], P[1], P[2], P[3]], full(reg_front))
    mb.f([P[5], P[4], P[7], P[6]], full(reg_back))
    e = [ruv(reg_edge, 0.98, 0.5)] * 4
    for q in ((4, 5, 1, 0), (3, 2, 6, 7), (4, 0, 3, 7), (1, 5, 6, 2)):
        mb.f([P[i] for i in q], e)


def card(name, w, h, kind):
    """Header card on a peg (origin = hang hole) with a strap product below it."""
    L = LAYOUTS["card"]
    mb = MeshBuild()
    t = 0.0012
    top, bot = 0.016, 0.016 - h
    thin_box(mb, -w / 2, bot, -t / 2, w / 2, top, t / 2, L["front"], L["back"], L["back"])
    strap, metal = L["strap"], L["metal"]
    loops = 5 if kind == "leash" else 1
    cy = bot + h * (0.34 if kind == "leash" else 0.38)
    rx, ry = w * 0.40, h * (0.17 if kind == "leash" else 0.2)
    sw, st = (0.02 if kind == "leash" else 0.025), 0.003
    seg = 48
    for lp in range(loops):
        zoff = t / 2 + 0.0015 + lp * 0.0042
        sc = 1.0 - lp * 0.035
        rows, uvr = [], []
        for prof_i, (dz, dr) in enumerate(((0, -sw / 2), (0, sw / 2), (st, sw / 2), (st, -sw / 2), (0, -sw / 2))):
            row, ur = [], []
            for k in range(seg + 1):
                a = 2 * math.pi * k / seg
                row.append(mb.v((rx * sc + dr) * math.cos(a), cy + (ry * sc + dr) * math.sin(a), zoff + dz))
                ur.append(ruv(strap, k / seg, prof_i / 4))
            rows.append(row)
            uvr.append(ur)
        mb.grid(rows, uvr)
    zf = t / 2 + 0.0015 + loops * 0.0042
    if kind == "leash":   # snap hook resting on the coil
        thin_box(mb, -0.009, bot + h * 0.06, zf, 0.009, bot + h * 0.06 + 0.045, zf + 0.007, metal)
        thin_box(mb, -0.004, bot + h * 0.06 + 0.045, zf + 0.001, 0.004, bot + h * 0.06 + 0.06, zf + 0.006, metal)
    else:                 # buckle on the collar
        thin_box(mb, rx - 0.004, cy - 0.016, zf - 0.002, rx + 0.018, cy + 0.016, zf + 0.003, metal)
        thin_box(mb, -rx - 0.008, cy - 0.006, zf - 0.002, -rx + 0.008, cy + 0.006, zf + 0.004, metal)
    return mb.build(name, sharp_deg=40)


SPECS = {
    "bag_large": lambda n: bag(n, 0.36, 0.56, 0.15),
    "bag_medium": lambda n: bag(n, 0.26, 0.40, 0.10),
    "bag_litter": lambda n: bag(n, 0.40, 0.50, 0.14, seal=0.05),
    "pouch_standup": lambda n: bag(n, 0.16, 0.24, 0.07, seal=0.08, pouch=True),
    "can": lambda n: can(n, 0.0425, 0.112),
    "can_small": lambda n: can(n, 0.037, 0.044),
    "box_carton": lambda n: box_carton(n, 0.21, 0.13, 0.075),
    "box_cage": lambda n: box_carton(n, 0.44, 0.34, 0.26),
    "canister": lambda n: canister(n, 0.0375, 0.11),
    "bottle": lambda n: bottle(n, 0.033, 0.20),
    "ball": lambda n: ball(n),
    "rope_toy": lambda n: rope_toy(n),
    "card_leash": lambda n: card(n, 0.11, 0.30, "leash"),
    "card_collar": lambda n: card(n, 0.11, 0.24, "collar"),
    "bowl": lambda n: bowl(n),
}


def main():
    names = sys.argv[1:] or list(SPECS)
    dims = {}
    path = os.path.join(OUT, "products_meshes.json")
    if os.path.exists(path):
        dims = json.load(open(path))
    for n in names:
        lib.reset()
        ob = SPECS[n](n)
        bpy.context.view_layer.update()
        lo = [min((ob.matrix_world @ v.co)[i] for v in ob.data.vertices) for i in range(3)]
        hi = [max((ob.matrix_world @ v.co)[i] for v in ob.data.vertices) for i in range(3)]
        # Blender (x, y, z) -> Godot size (x, z, y)
        dims[n] = {"size": [round(hi[0] - lo[0], 4), round(hi[2] - lo[2], 4), round(hi[1] - lo[1], 4)],
                   "hang": n.startswith("card_")}
        lib.export_glb(os.path.join(OUT, f"{n}.glb"), [ob])
    json.dump(dims, open(path, "w"), indent=1, sort_keys=True)


if __name__ == "__main__":
    main()
