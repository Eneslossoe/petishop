"""Build the walkable city district around the store (no photographs anywhere).

    python3 tools/blender/build_city.py

Outputs (assets/models/city/):
  * city_buildings.glb  facades assembled from Poly Haven's CC0 modular urban
                        apartment kit (+ shopfronts, signs, awnings, roofs, party
                        walls); one mesh per ~25 m of street so culling/LOD work
  * city_ground.glb     roads, kerbs, pavements, crossings, lane paint, tree pits,
                        the park (lawns, paths, fountain)
  * city_skyline.glb    distant tower blocks (procedural window shader in Godot)
  * city_collision.glb  invisible collision (building footprints, kerb ramps)
  * city_layout.json    prop anchors (lamps, trees, cars, benches, AC units...)
                        consumed by tools/godot/build_store.gd
Everything is authored in Godot coordinates (x along the main street, -z toward the
street, +y up). The store itself (x 0..16, z -0.25..16.5) is built elsewhere;
this script adds the two storeys of flats above it.
"""
import json
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import city_kit as K  # noqa: E402
import lib  # noqa: E402
from lib import g  # noqa: E402

OUT = os.path.join(lib.ROOT, "assets", "models", "city")
RNG = random.Random(1907)

# ------------------------------------------------------------------ layout (Godot coords)
SW = 4.75                    # pavement width incl. kerb
CURB = 0.25
Y_WALK = -0.01               # pavement top (store floor is 0)
Y_ROAD = -0.16               # carriageway top
MAIN = (-14.0, -5.0)         # main road z range
A_LINE = -0.25               # building line on the store side (faces -z)
B_LINE = -18.75              # building line across the street (faces +z)
WROAD = (-48.55, -39.55)     # west side street x range
EROAD = (55.55, 64.55)       # east side street
X_W, X_E = -92.0, 110.0      # main street closed by buildings at both ends
Z_N, Z_S = 22.0, -46.0       # side streets closed by buildings
PARK = (-0.3, 16.3, -40.0, B_LINE)   # x0, x1, z0 (back), z1 (front)
STORE = (-0.3, 16.3)         # store frontage (its own brick shopfront)
FLOOR_H = 3.0
GF_TOP = 3.2                 # ground floor (3 m) + string course

M = {}


def mats():
    for n in ("sidewalk", "curb", "asphalt", "road_paint", "road_paint_yellow", "granite_curb", "lawn",
              "paving_park", "mulch", "metal_black", "building_core", "roof_gravel", "roof_membrane",
              "wall_side_plaster", "wall_side_brick", "awning_green", "awning_red", "awning_stripe",
              "shop_sign", "stone_basin", "water_still", "metal_galvanized", "kit_objects",
              "window_shop", "city_brick", "city_brick_dark", "kit_plaster", "kit_plaster_ochre",
              "kit_plaster_rose", "city_plaster_white", "city_plaster_grey", "city_plaster_cream",
              "skyline", "sign_letters"):
        M[n] = lib.mat(n)


WALL_VARIANTS = ["kit_plaster", "kit_plaster_ochre", "kit_plaster_rose", "city_plaster_white",
                 "city_plaster_grey", "city_plaster_cream", "city_brick", "city_brick_dark"]
SIDE_FOR = {v: ("wall_side_brick" if "brick" in v else "wall_side_plaster") for v in WALL_VARIANTS}

# window families for upper floors (wall_window_<k> + window_<k>)
UPPER = ["centered_large_02", "centered_double_02", "centered_small_02", "offset_small_03",
         "offset_small_04", "centered_large_01", "centered_double_01", "centered_small_01"]
GROUND_WIN = ["centered_large_02", "centered_double_02", "centered_small_02"]

# fictional shop names: row index in assets/textures/generated/city/shop_signs.png
SIGNS = ["NOVA CAFÉ", "ECZANE", "KİTAPEVİ", "BERBER", "ÇİÇEKÇİ", "OPTİK", "MARKET", "FIRIN"]
SIGN_ROWS = 8
SIGN_ASPECT = 16.0           # atlas row width / height


# ------------------------------------------------------------------ small mesh builder
class Mesh:
    """Boxes/quads in Godot coords with per-face materials; world-metre UVs."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []
        self.uv_unit = {}      # material -> metres per UV unit

    def _mi(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    def box(self, gmin, gmax, m, faces=None):
        fs = lib.bm_box(self.bm, gmin, gmax, self._mi(m))
        if faces is not None:   # per-face material override: dict normal-axis -> material
            for f in fs:
                n = f.normal
                key = ("+y" if n.z > 0.5 else "-y" if n.z < -0.5 else "side")
                if key in faces:
                    f.material_index = self._mi(faces[key])
        return fs

    def quad(self, pts, m, uvs=None):
        # explicit UVs are kept through world_uv (own layer: bmesh ops leave f.tag set);
        # the layer must exist before the face, adding one invalidates face refs
        kl = (self.bm.faces.layers.int.get("keep_uv") or self.bm.faces.layers.int.new("keep_uv")) if uvs else None
        v = [self.bm.verts.new(g(*p)) for p in pts]
        f = self.bm.faces.new(v)
        f.material_index = self._mi(m)
        if uvs:
            lay = self.bm.loops.layers.uv.verify()
            for loop, uv in zip(f.loops, uvs):
                loop[lay].uv = uv
            f[kl] = 1
        return f

    def done(self, coll=None, uv_scale=1.0, kit_scale=None):
        lay = self.bm.loops.layers.uv.verify()
        kl = self.bm.faces.layers.int.get("keep_uv")
        self.bm.faces.index_update()
        keep = {f.index: [tuple(l[lay].uv) for l in f.loops] for f in self.bm.faces if kl and f[kl]}
        ob = lib.new_obj(self.name, self.bm, coll)
        for m in self.mats:
            ob.data.materials.append(m)
        lib.shade_auto(ob, 30)
        lib.world_uv(ob, uv_scale)
        # kit-textured faces use one UV unit per 3 m module
        if kit_scale:
            uvl = ob.data.uv_layers.active.data
            for p in ob.data.polygons:
                mn = ob.data.materials[p.material_index].name[2:]
                if mn in kit_scale:
                    for li in p.loop_indices:
                        uvl[li].uv = (uvl[li].uv[0] / kit_scale[mn], uvl[li].uv[1] / kit_scale[mn])
        if keep:
            uvl = ob.data.uv_layers.active.data
            for p in ob.data.polygons:
                if p.index in keep:
                    for li, uv in zip(p.loop_indices, keep[p.index]):
                        uvl[li].uv = uv
        return ob


def to_mesh_data(mesh_builder):
    ob = mesh_builder.done()
    me = ob.data
    bpy.data.objects.remove(ob)
    return me


# ------------------------------------------------------------------ facade assembly
def ends(facing, a, b, line):
    """Left / right end of a facade (Godot points) seen from outside."""
    if facing == "-z":
        return Vector((b, 0, line)), Vector((a, 0, line))
    if facing == "+z":
        return Vector((a, 0, line)), Vector((b, 0, line))
    if facing == "+x":
        return Vector((line, 0, b)), Vector((line, 0, a))
    return Vector((line, 0, a)), Vector((line, 0, b))


def outward(facing):
    return Vector({"-z": (0, 0, -1), "+z": (0, 0, 1), "-x": (-1, 0, 0), "+x": (1, 0, 0)}[facing])


class Facade:
    """One street face of a building: pier | modules | pier, ground floor + uppers + crown."""

    def __init__(self, bld, facing, a, b, line):
        self.bld = bld
        self.facing = facing
        self.pl, self.pr = ends(facing, a, b, line)
        self.right = Vector(K.right_of(facing))
        self.out = outward(facing)
        self.width = (self.pr - self.pl).length
        self.n = max(1, int((self.width - 0.5) // 3.0))
        self.fill = self.width - 0.5 - 3.0 * self.n
        self.line = line
        self.a, self.b = a, b

    def mod_origin(self, i, y):
        p = self.pl + self.right * (0.25 + self.fill / 2 + 3.0 * (i + 1))
        return (p.x, y, p.z)

    def mod_left(self, i):
        return self.pl + self.right * (0.25 + self.fill / 2 + 3.0 * i)

    def kit(self, part, i, y, wall_mat=None):
        self.bld.kit.add(part, K.frame(self.mod_origin(i, y), self.facing), wall_mat)


def plaster_box(mesh, p0, p1, y0, y1, out, depth, front_off, m):
    """Box along a facade between points p0..p1 (Godot), projecting `front_off`
    in front of the facade plane and `depth` behind it."""
    a = p0 + out * front_off
    b = p1 - out * depth
    lo = (min(a.x, b.x), y0, min(a.z, b.z))
    hi = (max(a.x, b.x), y1, max(a.z, b.z))
    mesh.box(lo, hi, m)


class Building:
    def __init__(self, name, rect, sides, floors, wall, gf="res", shop=None, awning=None, y0=0.0,
                 window=None, depth_core=None):
        self.name = name
        self.rect = rect               # x0, z0, x1, z1
        self.sides = sides
        self.floors = floors           # upper floors
        self.wall = wall               # wall material variant
        self.gf = gf                   # "shop" | "res" | "shutter" | "none"
        self.shop = shop               # sign index
        self.awning = awning           # "green" | "red" | None
        self.y0 = y0                   # base height (store flats start above the shop)
        self.window = window or [RNG.choice(UPPER)]
        self.kit = K.Instances()
        self.extra = Mesh(name + "_x")
        self.top = y0 + (GF_TOP if gf != "none" else 0.2) + floors * FLOOR_H

    def facades(self):
        x0, z0, x1, z1 = self.rect
        out = []
        for s in self.sides:
            if s == "-z":
                out.append(Facade(self, s, x0, x1, z0))
            elif s == "+z":
                out.append(Facade(self, s, x0, x1, z1))
            elif s == "-x":
                out.append(Facade(self, s, z0, z1, x0))
            else:
                out.append(Facade(self, s, z0, z1, x1))
        return out


def build_ground_floor(B, F, main):
    wm = M[B.wall]
    kit_wall = "M_" + B.wall
    gf = B.gf if main else "res"
    y = B.y0
    if gf == "none":
        return
    n = F.n
    door_at = n // 2 if n > 1 else -1
    for i in range(n):
        if gf in ("shop", "shutter"):
            shopfront(B, F, i, shutter=(gf == "shutter"), door=(i == door_at or n == 1))
        elif i == door_at:
            F.kit("wall_door_centered_large_01", i, y, kit_wall)
            F.kit("door_centered_large_01", i, y)
            F.kit("dado_door_centered_large_01", i, y)
        else:
            k = B.gwin if hasattr(B, "gwin") else GROUND_WIN[0]
            F.kit("wall_window_" + k, i, y, kit_wall)
            F.kit("window_" + k, i, y)
            F.kit("dado_standard_standard_01", i, y)
        F.kit("cornice_standard_standard_01", i, y + 3.0)
    if gf == "shop" and B.shop is not None:
        sign(B, F, B.shop)
        if B.awning:
            awning(B, F, B.awning)
    _ = wm


def shopfront(B, F, i, shutter=False, door=False):
    """Glazed shop module (own geometry): plaster pilasters + fascia, black frame,
    interior-mapped shop glass; or a closed roller shutter."""
    y = B.y0
    L = F.mod_left(i)
    R = L + F.right * 3.0
    o = F.out
    wm = M[B.wall]
    e = B.extra
    # pilasters + fascia + stall riser (kit-textured plaster, 1 UV / 3 m)
    plaster_box(e, L, L + F.right * 0.28, y, y + 3.0, o, 0.25, 0.04, wm)
    plaster_box(e, R - F.right * 0.28, R, y, y + 3.0, o, 0.25, 0.04, wm)
    plaster_box(e, L + F.right * 0.28, R - F.right * 0.28, y + 2.45, y + 3.0, o, 0.25, 0.06, wm)
    gl, gr = L + F.right * 0.28, R - F.right * 0.28
    if shutter:
        e2 = B.extra
        plaster_box(e2, gl, gr, y, y + 2.45, o, 0.3, -0.12, M["metal_galvanized"])
        B.kit.add("rollershutter_door", K.frame(tuple((gr - o * 0.02) + Vector((0, y, 0))), F.facing)
                  @ Matrix.Scale((gr - gl).length / 3.08, 4, Vector((1, 0, 0)))
                  @ Matrix.Scale(2.45 / 2.4, 4, Vector((0, 0, 1))))
        return
    plaster_box(e, gl, gr, y, y + 0.38, o, 0.25, -0.02, M["city_plaster_grey"])
    fr = M["metal_black"]
    t = 0.05
    plaster_box(e, gl, gr, y + 0.38, y + 0.38 + t, o, 0.14, -0.06, fr)
    plaster_box(e, gl, gr, y + 2.40, y + 2.45, o, 0.14, -0.06, fr)
    plaster_box(e, gl, gl + F.right * t, y + 0.38, y + 2.45, o, 0.14, -0.06, fr)
    plaster_box(e, gr - F.right * t, gr, y + 0.38, y + 2.45, o, 0.14, -0.06, fr)
    if door:
        dl = gr - F.right * 1.0
        plaster_box(e, dl - F.right * t, dl, y + 0.0, y + 2.45, o, 0.14, -0.06, fr)
        plaster_box(e, dl, gr, y, y + 0.05, o, 0.14, -0.06, fr)          # threshold
        plaster_box(e, dl, gr, y + 0.95, y + 1.0, o, 0.12, -0.07, M["metal_galvanized"])  # push bar
    else:
        mid = gl + F.right * ((gr - gl).length / 2)
        plaster_box(e, mid - F.right * 0.025, mid + F.right * 0.025, y + 0.38, y + 2.45, o, 0.14, -0.06, fr)
    # glass (interior-mapped shop): a quad 8 cm behind the facade plane
    z_in = -o * 0.08
    p0 = gl + F.right * t + z_in
    p1 = gr - F.right * t + z_in
    y0, y1 = y + (0.05 if door else 0.43), y + 2.40
    e.quad([(p0.x, y0, p0.z), (p1.x, y0, p1.z), (p1.x, y1, p1.z), (p0.x, y1, p0.z)], M["window_shop"])


def sign(B, F, idx):
    """Fascia sign spanning the shop frontage; UVs pick a row of the sign atlas."""
    y = B.y0
    L = F.pl + F.right * 0.6
    R = F.pr - F.right * 0.6
    o = F.out
    h = 0.42
    w = (R - L).length
    if w > SIGN_ASPECT * h:            # keep the lettering's proportions
        mid = L + F.right * (w / 2)
        w = SIGN_ASPECT * h
        L, R = mid - F.right * (w / 2), mid + F.right * (w / 2)
    y0, y1 = y + 2.5, y + 2.5 + h
    plaster_box(B.extra, L, R, y0 - 0.02, y1 + 0.02, o, 0.0, 0.12, M["metal_black"])
    a, b = L + o * 0.125, R + o * 0.125
    v0 = 1.0 - (idx + 1) / SIGN_ROWS
    v1 = 1.0 - idx / SIGN_ROWS
    span = min(1.0, (w / h) / SIGN_ASPECT)
    u0, u1 = 0.5 - span / 2, 0.5 + span / 2
    B.extra.quad([(a.x, y0, a.z), (b.x, y0, b.z), (b.x, y1, b.z), (a.x, y1, a.z)], M["shop_sign"],
                 uvs=[(u0, v0 + 0.004), (u1, v0 + 0.004), (u1, v1 - 0.004), (u0, v1 - 0.004)])


def awning(B, F, colour):
    """Striped fabric awning over the shop windows (sloped, with a valance)."""
    y = B.y0
    o = F.out
    L = F.pl + F.right * 0.4
    R = F.pr - F.right * 0.4
    w = (R - L).length
    n = max(2, int(w / 0.5))
    top, low, reach = y + 2.42, y + 2.05, 1.35
    for k in range(n):
        a = L + F.right * (w * k / n)
        b = L + F.right * (w * (k + 1) / n)
        m = M["awning_" + colour] if k % 2 == 0 else M["awning_stripe"]
        pa, pb = a + o * 0.02, b + o * 0.02
        qa, qb = a + o * reach, b + o * reach
        B.extra.quad([(pa.x, top, pa.z), (qa.x, low, qa.z), (qb.x, low, qb.z), (pb.x, top, pb.z)], m)
        B.extra.quad([(pa.x, top - 0.01, pa.z), (pb.x, top - 0.01, pb.z), (qb.x, low - 0.01, qb.z),
                      (qa.x, low - 0.01, qa.z)], m)
        B.extra.quad([(qa.x, low, qa.z), (qa.x, low - 0.25, qa.z), (qb.x, low - 0.25, qb.z), (qb.x, low, qb.z)], m)
        B.extra.quad([(qb.x, low, qb.z), (qb.x, low - 0.25, qb.z), (qa.x, low - 0.25, qa.z), (qa.x, low, qa.z)], m)
    # side cheeks + steel arms
    for p in (L, R):
        p0, p1 = p + o * 0.02, p + o * reach
        B.extra.quad([(p0.x, top, p0.z), (p1.x, low, p1.z), (p1.x, low - 0.25, p1.z), (p0.x, low - 0.05, p0.z)],
                     M["awning_" + colour])
        B.extra.quad([(p0.x, low - 0.05, p0.z), (p1.x, low - 0.25, p1.z), (p1.x, low, p1.z), (p0.x, top, p0.z)],
                     M["awning_" + colour])


def build_uppers(B, F, layout):
    kit_wall = "M_" + B.wall
    y = B.y0 + (GF_TOP if B.gf != "none" else 0.2)
    fam = B.window
    for fl in range(B.floors):
        for i in range(F.n):
            k = fam[(i + fl * (len(fam) > 2)) % len(fam)]
            F.kit("wall_window_" + k, i, y, kit_wall)
            F.kit("window_" + k, i, y)
            # outdoor AC units hang under some windows (anchors for Godot props)
            if RNG.random() < 0.12 and fl < B.floors:
                p = F.mod_left(i) + F.right * RNG.uniform(0.5, 2.5) + F.out * 0.2
                layout["ac_units"].append({"pos": [round(p.x, 3), round(y + 0.12, 3), round(p.z, 3)],
                                           "facing": F.facing})
        y += FLOOR_H
    for i in range(F.n):
        F.kit("crown_standard_standard_01", i, y, None)
    # piers (full height) + crown piers at both ends
    for end in (F.pl + F.right * 0.125, F.pr - F.right * 0.125):
        yy = B.y0
        while yy < y - 0.01:
            h = min(3.0, y - yy)
            B.kit.add("wall_pier_standard_01",
                      K.frame((end.x, yy, end.z), F.facing) @ Matrix.Scale(h / 3.0, 4, Vector((0, 0, 1))), kit_wall)
            yy += h
        B.kit.add("crown_end_01" if end is not None else "crown_end_02", K.frame((end.x, y, end.z), F.facing), None)
    # filler strips beside the modules (kit plaster, world UVs per 3 m)
    if F.fill > 0.02:
        for s0 in (F.pl + F.right * 0.25, F.pr - F.right * (0.25 + F.fill / 2)):
            s1 = s0 + F.right * (F.fill / 2)
            plaster_box(B.extra, s0, s1, B.y0, y, F.out, 0.25, 0.0, M[B.wall])
            for yy in (B.y0 + 3.0,):
                plaster_box(B.extra, s0, s1, yy, yy + 0.2, F.out, 0.25, 0.04, M[B.wall])
            plaster_box(B.extra, s0, s1, y, y + 0.75, F.out, 0.25, 0.1, M[B.wall])
    return y


def build_shell(B, top):
    """Roof, core (hidden), party walls where exposed, parapet."""
    x0, z0, x1, z1 = B.rect
    ins = 0.2
    lo = (x0 + (ins if "-x" in B.sides else 0), B.y0, z0 + (ins if "-z" in B.sides else 0))
    hi = (x1 - (ins if "+x" in B.sides else 0), top + 0.35, z1 - (ins if "+z" in B.sides else 0))
    B.extra.box(lo, hi, M["building_core"], faces={"+y": M["roof_gravel"], "side": M[SIDE_FOR[B.wall]]})
    # parapet behind the crown + roof clutter boxes (vents / hatches)
    for k in range(RNG.randint(1, 3)):
        cx = RNG.uniform(lo[0] + 1.5, max(lo[0] + 1.6, hi[0] - 1.5))
        cz = RNG.uniform(lo[2] + 1.5, max(lo[2] + 1.6, hi[2] - 1.5))
        s = RNG.uniform(0.6, 1.4)
        B.extra.box((cx - s / 2, top + 0.35, cz - s / 2), (cx + s / 2, top + 0.35 + RNG.uniform(0.4, 1.1), cz + s / 2),
                    M["roof_membrane"])


# ------------------------------------------------------------------ city plan
def make_buildings():
    blds = []
    walls = list(WALL_VARIANTS)
    shops = list(range(len(SIGNS)))
    RNG.shuffle(shops)

    def add(name, rect, sides, floors=None, gf="res", main=False, **kw):
        wall = kw.pop("wall", None) or RNG.choice(walls)
        fl = floors if floors is not None else RNG.randint(2, 4)
        fam = RNG.sample(UPPER, RNG.choice((1, 1, 2)))
        if gf == "auto":
            r = RNG.random()
            gf = "shop" if (r < 0.62 and shops) else ("shutter" if r < 0.8 else "res")
        shop = shops.pop() if gf == "shop" else None
        aw = RNG.choice(("green", "red", None)) if gf == "shop" else None
        b = Building(name, rect, sides, fl, wall, gf=gf, shop=shop, awning=aw, window=fam, **kw)
        b.gwin = RNG.choice(GROUND_WIN)
        b.main = main
        blds.append(b)
        return b

    def row(prefix, x_from, x_to, z_line, facing, depth, widths, corner_w=None, corner_e=None, main=True):
        """Split [x_from, x_to] into buildings with the given widths (last absorbs the rest)."""
        xs = [x_from]
        for w in widths:
            xs.append(min(x_to, xs[-1] + w))
        xs[-1] = x_to
        for i in range(len(xs) - 1):
            a, b = xs[i], xs[i + 1]
            sides = [facing]
            d = depth
            if i == 0 and corner_w:
                sides.append("-x")
                d = corner_w
            if i == len(xs) - 2 and corner_e:
                sides.append("+x")
                d = corner_e
            if facing == "-z":
                rect = (a, z_line, b, z_line + d)
            else:
                rect = (a, z_line - d, b, z_line)
            add(f"{prefix}_{i}", rect, sides, gf="auto" if main else "res", main=main)

    # Block A (store side): west part, store, east part
    row("A_w", -34.8, STORE[0], A_LINE, "-z", 14.0, [12.5, 9.5, 12.5], corner_w=Z_N - A_LINE)
    row("A_e", STORE[1], 50.8, A_LINE, "-z", 14.0, [9.5, 12.5, 12.5], corner_e=Z_N - A_LINE)
    # Block B (across): west part, park, east part
    row("B_w", -34.8, PARK[0], B_LINE, "+z", 14.0, [12.5, 9.5, 12.5], corner_w=B_LINE - Z_S)
    row("B_e", PARK[1], 50.8, B_LINE, "+z", 14.0, [9.5, 12.5, 12.5], corner_e=B_LINE - Z_S)
    # buildings flanking the park get a side facing into it
    for b in blds:
        x0, z0, x1, z1 = b.rect
        if b.name.startswith("B_w") and abs(x1 - PARK[0]) < 0.01:
            b.rect = (x0, PARK[2], x1, z1)
            b.sides.append("+x")
        if b.name.startswith("B_e") and abs(x0 - PARK[1]) < 0.01:
            b.rect = (x0, PARK[2], x1, z1)
            b.sides.append("-x")
    add("park_back", (PARK[0], PARK[2] - 12.0, PARK[1], PARK[2]), ["+z"], floors=4, gf="res")
    # Blocks C / D beyond the side streets
    row("C_n", X_W, WROAD[0] - SW, A_LINE, "-z", 14.0, [12.5, 12.5, 12.5], corner_e=Z_N - A_LINE)
    row("C_s", X_W, WROAD[0] - SW, B_LINE, "+z", 14.0, [12.5, 12.5, 12.5], corner_e=B_LINE - Z_S)
    row("D_n", EROAD[1] + SW, X_E, A_LINE, "-z", 14.0, [12.5, 12.5, 12.5], corner_w=Z_N - A_LINE)
    row("D_s", EROAD[1] + SW, X_E, B_LINE, "+z", 14.0, [12.5, 12.5, 12.5], corner_w=B_LINE - Z_S)
    # closing rows (end the views down every street)
    for nm, x0, x1 in (("W", WROAD[0] - SW, WROAD[1] + SW), ("E", EROAD[0] - SW, EROAD[1] + SW)):
        add(f"close_{nm}_n", (x0, Z_N, x1, Z_N + 12.0), ["-z"], floors=RNG.randint(3, 5))
        add(f"close_{nm}_s", (x0, Z_S - 12.0, x1, Z_S), ["+z"], floors=RNG.randint(3, 5))
    add("close_main_w", (X_W - 12.0, B_LINE, X_W, A_LINE), ["+x"], floors=5)
    add("close_main_e", (X_E, B_LINE, X_E + 12.0, A_LINE), ["-x"], floors=5)
    # the flats above the store (brick, like its shopfront)
    st = Building("store_flats", (STORE[0], -0.45, STORE[1], 16.5), ["-z"], 2, "city_brick", gf="none",
                  y0=4.85, window=["centered_large_02", "centered_double_02"])
    st.main = True
    blds.append(st)
    return blds


# ------------------------------------------------------------------ ground
def build_ground(layout):
    gm = Mesh("city_ground")
    pv, cb, asp = M["sidewalk"], M["granite_curb"], M["asphalt"]

    def walk(x0, z0, x1, z1):
        gm.box((x0, -0.3, z0), (x1, Y_WALK, z1), pv)
        GROUND_COL["walk"].append((x0, z0, x1, z1))

    def road(x0, z0, x1, z1):
        gm.box((x0, -0.5, z0), (x1, Y_ROAD, z1), asp)

    # carriageways
    road(X_W + SW, MAIN[0], X_E - SW, MAIN[1])
    for r in (WROAD, EROAD):
        road(r[0], Z_S + SW, r[1], MAIN[0])
        road(r[0], MAIN[1], r[1], Z_N - SW)
    # pavement slabs (also under the buildings)
    for (x0, x1) in ((X_W, WROAD[0]), (WROAD[1], EROAD[0]), (EROAD[1], X_E)):
        walk(x0, MAIN[1], x1, Z_N)
        walk(x0, Z_S, x1, MAIN[0])
    for r in (WROAD, EROAD):
        walk(r[0], Z_N - SW, r[1], Z_N)
        walk(r[0], Z_S, r[1], Z_S + SW)
    walk(X_W, MAIN[0], X_W + SW, MAIN[1])
    walk(X_E - SW, MAIN[0], X_E, MAIN[1])
    # granite kerb stones along every road edge
    def kerb_x(x0, x1, z, inward):
        za, zb = (z, z + CURB) if inward > 0 else (z - CURB, z)
        gm.box((x0, Y_ROAD - 0.02, za), (x1, Y_WALK + 0.004, zb), cb)
        GROUND_COL["kerb"].append(("x", x0, x1, z, inward))

    def kerb_z(z0, z1, x, inward):
        xa, xb = (x, x + CURB) if inward > 0 else (x - CURB, x)
        gm.box((xa, Y_ROAD - 0.02, z0), (xb, Y_WALK + 0.004, z1), cb)
        GROUND_COL["kerb"].append(("z", z0, z1, x, inward))

    segs = ((X_W + SW, WROAD[0]), (WROAD[1], EROAD[0]), (EROAD[1], X_E - SW))
    for x0, x1 in segs:
        kerb_x(x0, x1, MAIN[1], +1)
        kerb_x(x0, x1, MAIN[0], -1)
    for r in (WROAD, EROAD):
        for z0, z1 in ((Z_S + SW, MAIN[0]), (MAIN[1], Z_N - SW)):
            kerb_z(z0, z1, r[0], -1)
            kerb_z(z0, z1, r[1], +1)
        kerb_x(r[0], r[1], Z_N - SW, +1)
        kerb_x(r[0], r[1], Z_S + SW, -1)
    kerb_z(MAIN[0], MAIN[1], X_W + SW, -1)
    kerb_z(MAIN[0], MAIN[1], X_E - SW, +1)

    # lane paint: dashed centre line, parking ticks, zebra crossings, stop lines
    paint = M["road_paint"]
    yp = Y_ROAD + 0.004
    zc = (MAIN[0] + MAIN[1]) / 2
    x = X_W + SW + 2.0
    while x < X_E - SW - 4.0:
        if not any(r[0] - 3 < x < r[1] + 3 for r in (WROAD, EROAD)) and not (3.0 < x < 13.5):
            gm.box((x, Y_ROAD, zc - 0.06), (x + 3.0, yp, zc + 0.06), paint)
        x += 6.0
    for r in (WROAD, EROAD):
        xc = (r[0] + r[1]) / 2
        for z0, z1 in ((Z_S + SW + 2, MAIN[0] - 6), (MAIN[1] + 6, Z_N - SW - 2)):
            z = z0
            while z < z1 - 3:
                gm.box((xc - 0.06, Y_ROAD, z), (xc + 0.06, yp, z + 3.0), paint)
                z += 6.0

    def zebra_x(xc, z0, z1, width=3.0):           # crossing the main road (stripes along x)
        n = int((z1 - z0 - 0.3) / 1.0)
        for k in range(n):
            za = z0 + 0.4 + k * 1.0
            gm.box((xc - width / 2, Y_ROAD, za), (xc + width / 2, yp, za + 0.5), paint)

    def zebra_z(zc_, x0, x1, width=3.0):           # crossing a side street
        n = int((x1 - x0 - 0.3) / 1.0)
        for k in range(n):
            xa = x0 + 0.4 + k * 1.0
            gm.box((xa, Y_ROAD, zc_ - width / 2), (xa + 0.5, yp, zc_ + width / 2), paint)

    zebra_x(8.0, MAIN[0], MAIN[1])                 # store door -> park
    for r in (WROAD, EROAD):
        zebra_z(MAIN[1] + 2.4, r[0], r[1])
        zebra_z(MAIN[0] - 2.4, r[0], r[1])
        zebra_x(r[0] - 2.4, MAIN[0], MAIN[1])
        zebra_x(r[1] + 2.4, MAIN[0], MAIN[1])
    # parking bays (ticks) along both kerbs, cars recorded for Godot
    layout["cars"] = []
    for side, zk, zcar, rot in (("n", MAIN[1], MAIN[1] - 1.1, 90.0), ("s", MAIN[0], MAIN[0] + 1.1, -90.0)):
        x = X_W + SW + 6.0
        while x < X_E - SW - 6.0:
            blocked = any(r[0] - 6.5 < x < r[1] + 6.5 for r in (WROAD, EROAD)) or (2.0 < x < 15.0)
            if not blocked:
                gm.box((x - 0.06, Y_ROAD, zk - 2.1 if side == "n" else zk), (x + 0.06, yp,
                       zk if side == "n" else zk + 2.1), paint)
                if RNG.random() < 0.55:
                    layout["cars"].append({"pos": [round(x + 2.75, 2), Y_ROAD, round(zcar, 2)],
                                           "rot": rot + RNG.uniform(-1.5, 1.5),
                                           "kind": RNG.choice(("suv_parked", "covered_car", "suv_parked"))})
            x += 5.5
    for r in (WROAD, EROAD):
        for z in (Z_S + SW + 8.0, Z_S + SW + 15.0, MAIN[1] + 9.0, Z_N - SW - 6.0):
            if RNG.random() < 0.8:
                layout["cars"].append({"pos": [round(r[0] + 1.1, 2), Y_ROAD, round(z, 2)], "rot": 0.0,
                                       "kind": RNG.choice(("suv_parked", "covered_car"))})

    # street trees in mulch pits, lamps, benches, bins (anchors only)
    layout["trees"], layout["lamps"], layout["benches"], layout["bins"] = [], [], [], []
    layout["hydrants"], layout["planters"] = [], []

    def pit(x, z):
        gm.box((x - 0.65, Y_WALK - 0.05, z - 0.65), (x + 0.65, Y_WALK + 0.012, z + 0.65), cb)
        gm.box((x - 0.55, Y_WALK - 0.06, z - 0.55), (x + 0.55, Y_WALK + 0.016, z + 0.55), M["mulch"])
        layout["trees"].append({"pos": [x, Y_WALK, z], "kind": "park_tree",
                                "rot": RNG.uniform(0, 360), "scale": RNG.uniform(0.66, 0.82)})

    for zline, zt, zl, lamp_rot in ((MAIN[1], MAIN[1] + 1.05, MAIN[1] + 0.45, 0.0),
                                     (MAIN[0], MAIN[0] - 1.05, MAIN[0] - 0.45, 180.0)):
        for (x0, x1) in segs:
            x = x0 + 5.0
            k = 0
            while x < x1 - 4.0:
                near_store = (-2.5 < x < 18.5) and zline == MAIN[1]
                if k % 2 == 0 and not near_store and not (4.5 < x < 11.5):
                    pit(round(x, 2), zt)
                elif k % 2 == 1 and not near_store:
                    layout["lamps"].append({"pos": [round(x, 2), Y_WALK, zl], "rot": lamp_rot})
                    if RNG.random() < 0.5:
                        layout["bins"].append({"pos": [round(x + 1.2, 2), Y_WALK, zl + (0.2 if zline == MAIN[1] else -0.2)],
                                               "rot": lamp_rot})
                x += 9.0
                k += 1
    for r in (WROAD, EROAD):
        for xs, rot in ((r[0] - 0.45, 90.0), (r[1] + 0.45, -90.0)):
            for z in (MAIN[1] + 8.0, Z_N - SW - 4.0, MAIN[0] - 8.0, Z_S + SW + 4.0):
                layout["lamps"].append({"pos": [round(xs, 2), Y_WALK, z], "rot": rot})
    layout["hydrants"] += [{"pos": [-20.0, Y_WALK, MAIN[1] + 0.5]}, {"pos": [30.0, Y_WALK, MAIN[0] - 0.5]}]

    # ---- the park (lawns in granite-edged beds, paving, a round fountain)
    px0, px1, pz0, pz1 = PARK
    gm.box((px0, Y_WALK - 0.02, pz0), (px1, Y_WALK + 0.006, pz1), M["paving_park"])
    cx, cz = (px0 + px1) / 2, (pz0 + pz1) / 2 - 1.0
    beds = []
    for (xa, xb) in ((px0 + 0.8, 6.6), (9.4, px1 - 0.8)):
        beds.append(((xa, cz + 3.8), (xb, pz1 - 2.4)))       # front beds (street side)
        beds.append(((xa, pz0 + 0.8), (xb, cz - 3.8)))       # back beds
    for (a0, b0), (a1, b1) in beds:
        gm.box((a0, Y_WALK, b0), (a1, Y_WALK + 0.16, b1), cb)
        GROUND_COL["beds"].append((a0, b0, a1, b1))
        gm.box((a0 + 0.18, Y_WALK, b0 + 0.18), (a1 - 0.18, Y_WALK + 0.13, b1 - 0.18), M["lawn"])
    seg = 32
    r_out, r_in = 2.4, 2.1
    # fountain basin (granite ring) + water + central bowl
    ring = bmesh.new()
    for k in range(seg):
        a0, a1 = 2 * math.pi * k / seg, 2 * math.pi * (k + 1) / seg
        for (ra, rb, h) in ((r_in, r_out, 0.55),):
            pts = [(cx + ra * math.cos(a0), cz + ra * math.sin(a0)), (cx + rb * math.cos(a0), cz + rb * math.sin(a0)),
                   (cx + rb * math.cos(a1), cz + rb * math.sin(a1)), (cx + ra * math.cos(a1), cz + ra * math.sin(a1))]
            gm.quad([(pts[0][0], h, pts[0][1]), (pts[3][0], h, pts[3][1]), (pts[2][0], h, pts[2][1]),
                     (pts[1][0], h, pts[1][1])], M["stone_basin"])
            gm.quad([(pts[1][0], Y_WALK, pts[1][1]), (pts[1][0], h, pts[1][1]), (pts[2][0], h, pts[2][1]),
                     (pts[2][0], Y_WALK, pts[2][1])], M["stone_basin"])
            gm.quad([(pts[0][0], h, pts[0][1]), (pts[0][0], 0.1, pts[0][1]), (pts[3][0], 0.1, pts[3][1]),
                     (pts[3][0], h, pts[3][1])], M["stone_basin"])
        gm.quad([(cx, 0.42, cz), (cx + r_in * math.cos(a1), 0.42, cz + r_in * math.sin(a1)),
                 (cx + r_in * math.cos(a0), 0.42, cz + r_in * math.sin(a0))], M["water_still"])
        for (r0, r1, y0, y1) in ((0.18, 0.22, 0.42, 1.25), (0.22, 0.9, 1.25, 1.35)):
            gm.quad([(cx + r1 * math.cos(a0), y1, cz + r1 * math.sin(a0)), (cx + r1 * math.cos(a1), y1, cz + r1 * math.sin(a1)),
                     (cx + r0 * math.cos(a1), y0, cz + r0 * math.sin(a1)), (cx + r0 * math.cos(a0), y0, cz + r0 * math.sin(a0))],
                    M["stone_basin"])
        gm.quad([(cx, 1.33, cz), (cx + 0.86 * math.cos(a1), 1.33, cz + 0.86 * math.sin(a1)),
                 (cx + 0.86 * math.cos(a0), 1.33, cz + 0.86 * math.sin(a0))], M["water_still"])
    ring.free()
    layout["fountain"] = [cx, 0.0, cz]
    for (a0, b0), (a1, b1) in beds:
        mx, mz = (a0 + a1) / 2, (b0 + b1) / 2
        layout["trees"].append({"pos": [round(mx + RNG.uniform(-0.6, 0.6), 2), Y_WALK + 0.13, round(mz, 2)],
                                "kind": "park_tree", "rot": RNG.uniform(0, 360), "scale": RNG.uniform(0.85, 1.1)})
        for zz in (b0 + 1.2, b1 - 1.2):
            layout["planters"].append({"pos": [round(mx + RNG.uniform(-1.4, 1.4), 2), Y_WALK + 0.13, round(zz, 2)],
                                       "kind": RNG.choice(("shrub_04", "shrub_03")), "rot": RNG.uniform(0, 360)})
    for zz in (pz0 + 2.5, pz0 + 5.5, cz + 5.5):
        layout["benches"].append({"pos": [round(7.25, 2), Y_WALK, zz], "rot": 90.0})
        layout["benches"].append({"pos": [round(8.75, 2), Y_WALK, zz], "rot": -90.0})
    for x in (px0 + 1.2, px1 - 1.2):
        layout["lamps"].append({"pos": [x, Y_WALK, pz1 - 1.0], "rot": 0.0})
        layout["lamps"].append({"pos": [x, Y_WALK, pz0 + 1.2], "rot": 0.0})
    layout["bins"] += [{"pos": [6.9, Y_WALK, pz1 - 1.2], "rot": 0.0}, {"pos": [9.1, Y_WALK, pz0 + 2.0], "rot": 0.0}]
    return gm.done(uv_scale=1.0)


# ------------------------------------------------------------------ skyline
def build_skyline():
    """Tall blocks 120-320 m away, seen above the street roofs and through fog.
    Vertex colour R = random tint, G = window seed; the shader draws windows."""
    sk = Mesh("city_skyline")
    rng = random.Random(77)
    pieces = []
    for k in range(70):
        ang = rng.uniform(0, 2 * math.pi)
        dist = rng.uniform(140, 330)
        cx, cz = 8 + math.cos(ang) * dist, -9 + math.sin(ang) * dist * 0.8
        w, d = rng.uniform(16, 36), rng.uniform(16, 30)
        h = rng.choice((24, 30, 36, 45, 54, 66, 80)) * rng.uniform(0.85, 1.15)
        pieces.append((cx, cz, w, d, h))
        sk.box((cx - w / 2, 0, cz - d / 2), (cx + w / 2, h, cz + d / 2), M["skyline"])
    ob = sk.done(uv_scale=1.0)
    # per-building random tint/seed stored in the UVs (the shader takes its window
    # grid from world position, so UVs are free; vertex colours are dropped by the
    # glTF exporter when no node uses them)
    me = ob.data
    uv = me.uv_layers.active
    for p in me.polygons:
        c = Vector((0, 0, 0))
        for li in p.loop_indices:
            c += me.vertices[me.loops[li].vertex_index].co
        c /= len(p.loop_indices)
        best = min(range(len(pieces)), key=lambda i: (pieces[i][0] - c.x) ** 2 + (pieces[i][1] + c.y) ** 2)
        r = random.Random(best).random()
        s = random.Random(best * 7 + 3).random()
        for li in p.loop_indices:
            uv.data[li].uv = (r, s)
    return ob


# ------------------------------------------------------------------ collision
GROUND_COL = {"walk": [], "kerb": [], "beds": []}
RAMP = 0.32         # kerb ramp run (m): 15 cm over 32 cm = 25 deg, walkable


def build_collision(blds):
    """Static collision for the whole district: building blocks, the road base,
    pavement slabs, lawn beds and, along every kerb, an invisible wedge so the
    player walks on and off the pavement (the visible kerb stays a crisp step)."""
    cm = Mesh("city_collision-colonly")
    mat = M["building_core"]
    for b in blds:
        x0, z0, x1, z1 = b.rect
        if b.name == "store_flats":
            continue
        cm.box((x0, b.y0, z0), (x1, b.top + 0.5, z1), mat)
    cm.box((X_W, -0.7, Z_S), (X_E, Y_ROAD, Z_N), mat)
    for (x0, z0, x1, z1) in GROUND_COL["walk"]:
        cm.box((x0, -0.3, z0), (x1, Y_WALK, z1), mat)
    for (a0, b0, a1, b1) in GROUND_COL["beds"]:
        cm.box((a0, Y_WALK, b0), (a1, Y_WALK + 0.45, b1), mat)
    for k in GROUND_COL["kerb"]:
        kerb_ramp(cm, k, mat)
    return cm.done()


def kerb_ramp(cm, k, mat):
    """Slope from road level RAMP metres out to pavement level at the kerb face."""
    axis, a0, a1, c, inward = k
    yw, yr = Y_WALK, Y_ROAD
    if axis == "x":                         # kerb runs along x at z = c
        zr = c - RAMP if inward > 0 else c + RAMP
        p = [(a0, yw, c), (a1, yw, c), (a1, yr, zr), (a0, yr, zr)]
    else:                                   # kerb runs along z at x = c
        xr = c - RAMP if inward > 0 else c + RAMP
        p = [(c, yw, a0), (c, yw, a1), (xr, yr, a1), (xr, yr, a0)]
    # both windings: the trimesh collides from above whatever the orientation
    cm.quad(p, mat)
    cm.quad(list(reversed(p)), mat)


# ------------------------------------------------------------------ main
def chunked(objs, length=26.0):
    """Join building objects in streets into chunks of about `length` metres."""
    groups = {}
    for o in objs:
        c = o["centre"]
        key = (round(c[0] / length), round(c[2] / length))
        groups.setdefault(key, []).append(o["ob"])
    out = []
    for key, obs in groups.items():
        if len(obs) == 1:
            out.append(obs[0])
            continue
        j = lib.join(obs, f"city_{key[0]}_{key[1]}")
        out.append(j)
    return out


def main():
    lib.reset()
    mats()
    K.load()
    # Poly Haven roller shutter as an extra kit piece (closed shops)
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(lib.ROOT, "tools", "_cache", "polyhaven", "models",
                                                    "rollershutter_door", "rollershutter_door.gltf"))
    sh = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    bpy.context.view_layer.update()
    rs = lib.join(sh, "rollershutter_door") if len(sh) > 1 else sh[0]
    rs.data.transform(rs.matrix_world)
    rs.matrix_world = Matrix()
    lo = Vector([min((v.co[i] for v in rs.data.vertices)) for i in range(3)])
    hi = Vector([max((v.co[i] for v in rs.data.vertices)) for i in range(3)])
    # origin: bottom-right seen from outside (kit convention), outside = -Y
    rs.data.transform(Matrix.Translation((-hi.x, -(lo.y + hi.y) / 2, -lo.z)))
    K.PARTS["rollershutter_door"] = rs.data
    for o in [o for o in bpy.data.objects if o not in before]:
        bpy.data.objects.remove(o)

    layout = {"ac_units": []}
    blds = make_buildings()
    out_objs = []
    instances = {}
    for b in blds:
        tops = []
        for F in b.facades():
            main_st = F.facing in ("-z", "+z") and b.main
            if b.gf != "none":
                build_ground_floor(b, F, main_st)
            tops.append(build_uppers(b, F, layout))
        top = max(tops) if tops else b.top
        b.top = top
        build_shell(b, top)
        for part, wall, mb in b.kit.items:
            t = K.to_godot(mb)
            region = ("W" if t[9] < -37 else "E" if t[9] > 53 else "C") + ("n" if t[11] > -9.5 else "s")
            key = f"{part}|{(wall or '')[2:]}"
            instances.setdefault(region, {}).setdefault(key, []).append(t)
        j = b.extra.done(uv_scale=1.0, kit_scale={v: 3.0 for v in WALL_VARIANTS})
        j.name = b.name
        x0, z0, x1, z1 = b.rect
        out_objs.append({"ob": j, "centre": ((x0 + x1) / 2, 0, (z0 + z1) / 2)})
    used = {k.split("|")[0] for r in instances.values() for k in r}
    parts = K.export_parts(os.path.join(OUT, "facade_kit.glb"), used)
    lib.export_glb(os.path.join(OUT, "facade_kit.glb"), parts)
    for o in parts:
        bpy.data.objects.remove(o)
    with open(os.path.join(OUT, "city_kit_instances.json"), "w") as f:
        json.dump(instances, f, separators=(",", ":"))
    n_inst = sum(len(v) for r in instances.values() for v in r.values())
    tri = {k: sum(len(p.vertices) - 2 for p in K.PARTS[k].polygons) for k in used}
    print("kit instances:", n_inst, "kit tris drawn:",
          sum(tri[k.split("|")[0]] * len(v) for r in instances.values() for k, v in r.items()))
    city = chunked(out_objs)
    print("extra tris:", sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in city))
    lib.export_glb(os.path.join(OUT, "city_buildings.glb"), city)
    for o in city:
        bpy.data.objects.remove(o)

    ground = build_ground(layout)
    lib.export_glb(os.path.join(OUT, "city_ground.glb"), [ground])
    bpy.data.objects.remove(ground)

    sky = build_skyline()
    lib.export_glb(os.path.join(OUT, "city_skyline.glb"), [sky])
    bpy.data.objects.remove(sky)

    col = build_collision(blds)
    lib.export_glb(os.path.join(OUT, "city_collision.glb"), [col])

    layout["buildings"] = [{"name": b.name, "rect": [round(v, 3) for v in b.rect], "top": round(b.top, 2),
                            "sides": b.sides} for b in blds]
    with open(os.path.join(OUT, "city_layout.json"), "w") as f:
        json.dump(layout, f, indent=1)
    tris = 0
    print("buildings:", len(blds), "ac:", len(layout["ac_units"]), "cars:", len(layout["cars"]),
          "trees:", len(layout["trees"]), "lamps:", len(layout["lamps"]))
    _ = tris


if __name__ == "__main__":
    main()
