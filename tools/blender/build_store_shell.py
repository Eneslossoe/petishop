"""Build the Petishop store architecture (shell) -> assets/models/store/store_shell.glb

    python3 tools/blender/build_store_shell.py

Layout (Godot metres): sales floor x 0..16, z 0..12, deck height 4.6 m.
Storefront at z = 0 faces the street (-z). Storeroom z 12.25..16.25.
Objects whose names end in "-col" get static trimesh collision in Godot.
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402  (before bmesh)
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

import lib  # noqa: E402
from lib import g  # noqa: E402

W, D, H = 16.0, 12.0, 4.6        # sales floor
T = 0.25                          # wall thickness
SR_D, SR_H = 4.0, 3.4             # storeroom depth / ceiling
Z_SR0, Z_SR1 = D + T, D + T + SR_D
DOOR_X = (7.0, 9.0)               # entrance double door
DOOR_H = 2.6
GLASS_Y = (0.45, 3.4)
BACKDOOR_X = (13.4, 14.6)         # sales floor -> storeroom
BACKDOOR_H = 2.2
SHUTTER_X = (2.0, 5.0)            # delivery roller shutter in storeroom back wall
SHUTTER_H = 3.0
WOOD_ZONES = [((0.0, 1.6), (3.4, 12.0)), ((12.6, 5.6), (16.0, 12.0))]  # (x0,z0),(x1,z1)

OUT = os.path.join(lib.ROOT, "assets", "models", "store")

M = {}


def mats():
    M["floor_concrete"] = lib.mat("floor_concrete", (0.55, 0.55, 0.55, 1))
    M["floor_wood"] = lib.mat("floor_wood", (0.55, 0.38, 0.22, 1))
    M["floor_storeroom"] = lib.mat("floor_storeroom", (0.4, 0.4, 0.4, 1))
    M["wall_plaster"] = lib.mat("wall_plaster", (0.85, 0.84, 0.8, 1))
    M["wall_storeroom"] = lib.mat("wall_storeroom", (0.7, 0.7, 0.7, 1))
    M["wall_wood"] = lib.mat("wall_wood", (0.45, 0.3, 0.18, 1))
    M["ceiling_dark"] = lib.mat("ceiling_dark", (0.06, 0.06, 0.06, 1))
    M["metal_black"] = lib.mat("metal_black", (0.03, 0.03, 0.03, 1))
    M["metal_frame"] = lib.mat("metal_frame", (0.03, 0.03, 0.035, 1))
    M["metal_brushed"] = lib.mat("metal_brushed", (0.7, 0.7, 0.7, 1))
    M["metal_galvanized"] = lib.mat("metal_galvanized", (0.6, 0.6, 0.6, 1))
    M["glass_clear"] = lib.mat("glass_clear", (0.7, 0.8, 0.8, 0.2))
    M["skirting"] = lib.mat("skirting", (0.1, 0.1, 0.1, 1))
    M["brick"] = lib.mat("brick", (0.5, 0.25, 0.2, 1))
    M["sidewalk"] = lib.mat("sidewalk", (0.5, 0.5, 0.48, 1))
    M["asphalt"] = lib.mat("asphalt", (0.2, 0.2, 0.2, 1))
    M["curb"] = lib.mat("curb", (0.55, 0.55, 0.55, 1))
    M["rubber_mat"] = lib.mat("rubber_mat", (0.05, 0.05, 0.05, 1))
    M["shutter"] = lib.mat("shutter", (0.5, 0.52, 0.55, 1))
    M["plaster_ceiling"] = lib.mat("plaster_ceiling", (0.9, 0.9, 0.9, 1))
    M["door_paint"] = lib.mat("door_paint", (0.2, 0.22, 0.24, 1))
    M["sign_face"] = lib.mat("sign_face", (0.05, 0.05, 0.05, 1))
    M["sign_letters"] = lib.mat("sign_letters", (1, 0.95, 0.85, 1))


# ----------------------------------------------------------------------------- helpers
class Builder:
    """Accumulates boxes per (object name, material) and emits joined meshes."""

    def __init__(self, name, coll=None, bevel=0.0):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []
        self.coll = coll
        self.bevel = bevel

    def _mi(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    def box(self, gmin, gmax, m):
        lib.bm_box(self.bm, gmin, gmax, self._mi(m))

    def cyl(self, center, r, h, m, axis="y", seg=12, cap=True):
        lib.bm_cylinder(self.bm, center, r, h, axis=axis, segments=seg, mat_index=self._mi(m), cap=cap)

    def quad(self, pts, m):
        v = [self.bm.verts.new(g(*p)) for p in pts]
        f = self.bm.faces.new(v)
        f.material_index = self._mi(m)
        return f

    def done(self, uv_scale=1.0):
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=1e-5)
        ob = lib.new_obj(self.name, self.bm, self.coll)
        for m in self.mats:
            ob.data.materials.append(m)
        if self.bevel > 0:
            lib.bevel_obj(ob, self.bevel)
        else:
            lib.shade_auto(ob)
        lib.world_uv(ob, uv_scale)
        return ob


def rect_cells(xcuts, zcuts):
    for i in range(len(xcuts) - 1):
        for j in range(len(zcuts) - 1):
            yield (xcuts[i], zcuts[j]), (xcuts[i + 1], zcuts[j + 1])


def in_zone(cell, zone):
    (x0, z0), (x1, z1) = cell
    (a0, b0), (a1, b1) = zone
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    return a0 <= cx <= a1 and b0 <= cz <= b1


# ----------------------------------------------------------------------------- parts
# The Mobile renderer lights each mesh with at most 8 omni + 8 spot lights, so large
# surfaces under the track lighting are split into tiles (UVs are world-space: seamless).
TILE_X = (0.0, 4.0, 8.0, 12.0, 16.0)
TILE_Z = (0.0, 3.0, 6.0, 9.0, 12.0)


def build_floor():
    xc = sorted({0.0, W} | {z[0][0] for z in WOOD_ZONES} | {z[1][0] for z in WOOD_ZONES} | set(TILE_X))
    zc = sorted({0.0, D} | {z[0][1] for z in WOOD_ZONES} | {z[1][1] for z in WOOD_ZONES} | set(TILE_Z))
    for (tx0, tz0), (tx1, tz1) in rect_cells(TILE_X, TILE_Z):
        fl = Builder(f"floor_sales_{int(tx0)}_{int(tz0)}")
        for cell in rect_cells(xc, zc):
            (x0, z0), (x1, z1) = cell
            if not (tx0 <= (x0 + x1) / 2 <= tx1 and tz0 <= (z0 + z1) / 2 <= tz1):
                continue
            wood = any(in_zone(cell, zn) for zn in WOOD_ZONES)
            fl.box((x0, -0.3, z0), (x1, 0.0, z1), M["floor_wood"] if wood else M["floor_concrete"])
        fl.done()
    col = Builder("floor_sales-colonly")
    col.box((0, -0.3, 0), (W, 0.0, D), M["floor_concrete"])
    col.box((DOOR_X[0] - 0.1, -0.3, -T), (DOOR_X[1] + 0.1, 0.0, 0.0), M["metal_brushed"])
    col.done()
    # threshold under the entrance doors
    th = Builder("floor_threshold")
    th.box((DOOR_X[0] - 0.1, -0.3, -T), (DOOR_X[1] + 0.1, 0.0, 0.0), M["metal_brushed"])
    th.done()

    # brushed transition strips between wood and concrete (3 cm, 2 mm proud)
    st = Builder("floor_strips", bevel=0.0015)
    for (x0, z0), (x1, z1) in WOOD_ZONES:
        edges = []
        if x0 > 0:
            edges.append(((x0 - 0.015, z0), (x0 + 0.015, z1)))
        if x1 < W:
            edges.append(((x1 - 0.015, z0), (x1 + 0.015, z1)))
        if z0 > 0:
            edges.append(((x0, z0 - 0.015), (x1, z0 + 0.015)))
        for (a0, b0), (a1, b1) in edges:
            st.box((a0, 0.0, b0), (a1, 0.002, b1), M["metal_brushed"])
    st.done()

    # storeroom floor
    sr = Builder("floor_storeroom-col")
    sr.box((0, -0.3, D), (W, 0.0, Z_SR1), M["floor_storeroom"])
    sr.done()

    # entrance rubber mat (recessed look: 8 mm)
    mt = Builder("entrance_mat", bevel=0.004)
    mt.box((DOOR_X[0] - 0.4, 0.0, 0.15), (DOOR_X[1] + 0.4, 0.008, 1.55), M["rubber_mat"])
    mt.done()


def build_walls():
    p = M["wall_plaster"]
    # left / right walls (full depth incl. storeroom), split along z for the light limit
    for side, (xa, xb) in (("left", (-T, 0)), ("right", (W, W + T))):
        cuts = (-T, 4.0, 8.0, D + T, Z_SR1 + T)
        for i in range(len(cuts) - 1):
            w = Builder(f"walls_{side}_{i}-col")
            w.box((xa, 0, cuts[i]), (xb, H, cuts[i + 1]), p)
            w.done()
    # back wall of sales floor with door opening
    w = Builder("walls_back_a-col")
    w.box((0, 0, D), (6.0, H, D + T), p)
    w.done()
    w = Builder("walls_back_b-col")
    w.box((6.0, 0, D), (BACKDOOR_X[0], H, D + T), p)
    w.box((BACKDOOR_X[1], 0, D), (W, H, D + T), p)
    w.box((BACKDOOR_X[0], BACKDOOR_H, D), (BACKDOOR_X[1], H, D + T), p)
    w.done()
    # front wall: stall riser + head above the glazing
    # (the riser stops at the door opening; the head runs across above it)
    for i, (xa, xb) in enumerate(((0, DOOR_X[0]), (DOOR_X[1], W))):
        w = Builder(f"walls_front_{i}-col")
        w.box((xa, 0, -T), (xb, GLASS_Y[0], 0), p)
        w.done()
    for i, (xa, xb) in enumerate(((0, 8.0), (8.0, W))):
        w = Builder(f"walls_front_head_{i}-col")
        w.box((xa, GLASS_Y[1], -T), (xb, H, 0), p)
        w.done()

    # storeroom back wall with roller shutter opening
    s = Builder("walls_storeroom-col")
    sp = M["wall_storeroom"]
    s.box((0, 0, Z_SR1), (SHUTTER_X[0], SR_H, Z_SR1 + T), sp)
    s.box((SHUTTER_X[1], 0, Z_SR1), (W, SR_H, Z_SR1 + T), sp)
    s.box((SHUTTER_X[0], SHUTTER_H, Z_SR1), (SHUTTER_X[1], SR_H, Z_SR1 + T), sp)
    # thin storeroom wall paint layer on left/right inner faces (2 mm skin)
    s.box((0, 0, D + T), (0.002, SR_H, Z_SR1), sp)
    s.box((W - 0.002, 0, D + T), (W, SR_H, Z_SR1), sp)
    s.box((0, 0, D + T), (BACKDOOR_X[0], SR_H, D + T + 0.002), sp)
    s.box((BACKDOOR_X[1], 0, D + T), (W, SR_H, D + T + 0.002), sp)
    s.done()

    # skirting boards (sales floor)
    sk = Builder("skirting", bevel=0.003)
    k = M["skirting"]
    h, d = 0.09, 0.012
    sk.box((0, 0, 0), (d, h, D), k)                    # left
    sk.box((W - d, 0, 0), (W, h, D), k)                # right
    sk.box((0, 0, D - d), (BACKDOOR_X[0], h, D), k)
    sk.box((BACKDOOR_X[1], 0, D - d), (W, h, D), k)
    sk.done()

    # ceilings (sales floor deck in tiles, see TILE_X)
    for i, (xa, xb) in enumerate(((-T, 8.0), (8.0, W + T))):
        for j, (za, zb) in enumerate(((-T, 6.0), (6.0, D + T))):
            ct = Builder(f"ceiling_{i}_{j}")
            ct.box((xa, H, za), (xb, H + 0.25, zb), M["ceiling_dark"])
            ct.done(uv_scale=1.0)
    c = Builder("ceiling")
    c.box((0, SR_H, D + T), (W, SR_H + 0.05, Z_SR1), M["plaster_ceiling"])
    c.box((0, SR_H + 0.05, D + T), (W, H, Z_SR1 + T), M["wall_storeroom"])
    c.done(uv_scale=1.0)

    # wood cladding behind the counter (vertical planks; plank grooves are in the texture)
    wc = Builder("wood_cladding", bevel=0.004)
    wc.box((W - 0.03, 0.09, 0.35), (W, 3.3, 5.1), M["wall_wood"])
    # black steel frame around cladding
    f = M["metal_black"]
    wc.box((W - 0.045, 3.3, 0.3), (W, 3.36, 5.15), f)
    wc.box((W - 0.045, 0.09, 0.3), (W, 3.36, 0.35), f)
    wc.box((W - 0.045, 0.09, 5.1), (W, 3.36, 5.15), f)
    wc.done()


def build_trusses():
    """Open-web steel joists spanning x, every 3 m, painted black."""
    t = Builder("trusses", bevel=0.004)
    m = M["metal_black"]
    top, bot = H - 0.06, H - 0.66
    for z in (1.5, 4.5, 7.5, 10.5):
        for sgn in (-1, 1):  # chords = back-to-back L angles (60 x 50 x 8 mm)
            zin = z + 0.012 * sgn              # inner face of the vertical leg
            zout = zin + 0.05 * sgn            # outer edge of the horizontal leg
            za, zb = sorted((zin, zout))
            zl0, zl1 = sorted((zin, zin + 0.008 * sgn))
            # top chord: vertical leg hangs down, horizontal leg on top
            t.box((0, top - 0.06, zl0), (W, top, zl1), m)
            t.box((0, top - 0.008, za), (W, top, zb), m)
            # bottom chord: vertical leg points up, horizontal leg at the bottom
            t.box((0, bot, zl0), (W, bot + 0.06, zl1), m)
            t.box((0, bot, za), (W, bot + 0.008, zb), m)
        # web: zig-zag round bars
        n = 16
        for i in range(n):
            x0, x1 = W * i / n, W * (i + 1) / n
            a = Vector((x0, bot + 0.06, z)) if i % 2 == 0 else Vector((x0, top - 0.06, z))
            b = Vector((x1, top - 0.06, z)) if i % 2 == 0 else Vector((x1, bot + 0.06, z))
            _rod(t, a, b, 0.011, m)
        # bearing seats at walls
        t.box((0, bot - 0.02, z - 0.08), (0.3, top, z + 0.08), m)
        t.box((W - 0.3, bot - 0.02, z - 0.08), (W, top, z + 0.08), m)
    # bridging angles along z between joists
    for x in (4.0, 8.0, 12.0):
        t.box((x - 0.02, top - 0.05, 0), (x + 0.02, top - 0.01, D), m)
    t.done()


def _rod(b, a, c, r, m, seg=8):
    """Cylinder between two Godot points (pure bmesh, oriented)."""
    a, c = Vector(a), Vector(c)
    axis = c - a
    length = axis.length
    d = axis.normalized()
    up = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
    u = d.cross(up).normalized()
    v = d.cross(u).normalized()
    ring0, ring1 = [], []
    for i in range(seg):
        ang = 2 * math.pi * i / seg
        off = (u * math.cos(ang) + v * math.sin(ang)) * r
        p0 = a + off
        p1 = a + off + d * length
        ring0.append(b.bm.verts.new(g(*p0)))
        ring1.append(b.bm.verts.new(g(*p1)))
    mi = b._mi(m)
    for i in range(seg):
        j = (i + 1) % seg
        f = b.bm.faces.new((ring0[i], ring0[j], ring1[j], ring1[i]))
        f.material_index = mi
        f.smooth = True


def storefront_mullions():
    xs = [0.15, 2.1, 4.05, 6.0, DOOR_X[0], DOOR_X[1], 10.0, 11.95, 13.9, W - 0.15]
    return xs


def build_storefront():
    fr = Builder("storefront_frame-col", bevel=0.003)
    f = M["metal_frame"]
    zf0, zf1 = -0.16, -0.04         # frame depth (in the wall opening)
    xs = storefront_mullions()
    for x in xs:
        fr.box((x - 0.035, GLASS_Y[0] if not (DOOR_X[0] <= x <= DOOR_X[1]) else 0.0, zf0),
               (x + 0.035, GLASS_Y[1], zf1), f)
    # sill and head
    fr.box((0, GLASS_Y[0] - 0.04, zf0 - 0.04), (DOOR_X[0], GLASS_Y[0] + 0.03, zf1), f)
    fr.box((DOOR_X[1], GLASS_Y[0] - 0.04, zf0 - 0.04), (W, GLASS_Y[0] + 0.03, zf1), f)
    fr.box((0, GLASS_Y[1] - 0.06, zf0), (W, GLASS_Y[1], zf1), f)
    # transom bar at door height across the whole front
    fr.box((0, DOOR_H, zf0), (W, DOOR_H + 0.07, zf1), f)
    fr.done()

    gl = Builder("storefront_glass")
    gz = -0.10
    for i in range(len(xs) - 1):
        x0, x1 = xs[i] + 0.035, xs[i + 1] - 0.035
        if abs(xs[i] - DOOR_X[0]) < 1e-3:
            # above the door only
            gl.quad([(x0, DOOR_H + 0.07, gz), (x1, DOOR_H + 0.07, gz), (x1, GLASS_Y[1] - 0.06, gz),
                     (x0, GLASS_Y[1] - 0.06, gz)], M["glass_clear"])
            continue
        for y0, y1 in ((GLASS_Y[0] + 0.03, DOOR_H), (DOOR_H + 0.07, GLASS_Y[1] - 0.06)):
            gl.quad([(x0, y0, gz), (x1, y0, gz), (x1, y1, gz), (x0, y1, gz)], M["glass_clear"])
    ob = gl.done()
    # double-sided quads: Godot material uses cull_disabled
    # glass collision (thin box) so players cannot walk through
    gc = Builder("storefront_glass_blocker-colonly")
    gc.box((0, 0, -0.12), (DOOR_X[0], GLASS_Y[1], -0.08), M["glass_clear"])
    gc.box((DOOR_X[1], 0, -0.12), (W, GLASS_Y[1], -0.08), M["glass_clear"])
    gc.done()

    # door leaves: hinge pivots at outer edges; swing inward (+z)
    for side, (hx, x0, x1) in {"left": (DOOR_X[0] + 0.04, DOOR_X[0] + 0.04, 8.0 - 0.005),
                               "right": (DOOR_X[1] - 0.04, 8.0 + 0.005, DOOR_X[1] - 0.04)}.items():
        d = Builder(f"door_{side}", bevel=0.003)
        z0, z1 = -0.13, -0.07
        d.box((x0, 0.01, z0), (x1, 0.12, z1), f)              # bottom rail
        d.box((x0, DOOR_H - 0.09, z0), (x1, DOOR_H - 0.005, z1), f)  # top rail
        d.box((x0, 0.01, z0), (x0 + 0.08, DOOR_H - 0.005, z1), f)    # stiles
        d.box((x1 - 0.08, 0.01, z0), (x1, DOOR_H - 0.005, z1), f)
        gx0, gx1 = x0 + 0.08, x1 - 0.08
        d.quad([(gx0, 0.12, -0.1), (gx1, 0.12, -0.1), (gx1, DOOR_H - 0.09, -0.1), (gx0, DOOR_H - 0.09, -0.1)],
               M["glass_clear"])
        # stainless pull handles (both faces), vertical bar near the meeting stile
        hxb = x1 - 0.16 if side == "left" else x0 + 0.16
        for zz, sg in ((z1, 1), (z0, -1)):
            d.cyl((hxb, 0.85, zz + sg * 0.07), 0.016, 0.7, M["metal_brushed"], axis="y", seg=12)
            d.cyl((hxb, 0.9, zz), 0.012, 0.07 * sg, M["metal_brushed"], axis="z", seg=8)
            d.cyl((hxb, 1.5, zz), 0.012, 0.07 * sg, M["metal_brushed"], axis="z", seg=8)
        ob = d.done()
        lib.set_origin(ob, (hx, 0, -0.1))


def build_storeroom_parts():
    # roller shutter (corrugated slats) + guide rails + box
    sh = Builder("roller_shutter-col", bevel=0.0)
    m = M["shutter"]
    zz = Z_SR1 + 0.05
    n = int(SHUTTER_H / 0.08)
    for i in range(n):
        y0 = i * 0.08
        sh.box((SHUTTER_X[0], y0, zz), (SHUTTER_X[1], y0 + 0.07, zz + 0.02), m)
        sh.box((SHUTTER_X[0], y0 + 0.07, zz + 0.005), (SHUTTER_X[1], y0 + 0.08, zz + 0.015), m)
    for x in (SHUTTER_X[0] - 0.06, SHUTTER_X[1]):
        sh.box((x, 0, zz - 0.03), (x + 0.06, SHUTTER_H + 0.1, zz + 0.06), M["metal_galvanized"])
    sh.box((SHUTTER_X[0] - 0.1, SHUTTER_H, zz - 0.2), (SHUTTER_X[1] + 0.1, SHUTTER_H + 0.35, zz + 0.05),
           M["metal_galvanized"])
    sh.done()

    # door frame + leaf between sales floor and storeroom
    fr = Builder("backdoor_frame", bevel=0.003)
    f = M["metal_black"]
    x0, x1 = BACKDOOR_X
    for zz in (D - 0.02, D + T + 0.02):
        fr.box((x0 - 0.06, 0, min(zz, D + T) - 0.0), (x0, BACKDOOR_H + 0.06, max(zz, D)), f)
        fr.box((x1, 0, min(zz, D + T)), (x1 + 0.06, BACKDOOR_H + 0.06, max(zz, D)), f)
        fr.box((x0 - 0.06, BACKDOOR_H, min(zz, D + T)), (x1 + 0.06, BACKDOOR_H + 0.06, max(zz, D)), f)
    fr.box((x0 - 0.002, 0, D), (x0, BACKDOOR_H, D + T), f)
    fr.box((x1, 0, D), (x1 + 0.002, BACKDOOR_H, D + T), f)
    fr.box((x0, BACKDOOR_H - 0.002, D), (x1, BACKDOOR_H, D + T), f)
    fr.done()

    dl = Builder("backdoor_leaf", bevel=0.004)
    dl.box((x0 + 0.005, 0.01, D + 0.08), (x1 - 0.005, BACKDOOR_H - 0.005, D + 0.125), M["door_paint"])
    # vision panel
    dl.box((x0 + 0.35, 1.35, D + 0.075), (x1 - 0.35, 1.85, D + 0.13), M["metal_black"])
    # kick plate + push plate
    dl.box((x0 + 0.03, 0.03, D + 0.074), (x1 - 0.03, 0.28, D + 0.131), M["metal_brushed"])
    dl.box((x1 - 0.2, 1.0, D + 0.074), (x1 - 0.1, 1.35, D + 0.131), M["metal_brushed"])
    ob = dl.done()
    lib.set_origin(ob, (x0 + 0.01, 0, D + 0.1))


def build_exterior():
    # own building facade (brick) around storefront; extends past neighbours
    ex = Builder("facade_brick-col")
    b = M["brick"]
    X0, X1, TOP = -12.0, W + 12.0, 10.0
    zf = -T - 0.02
    ex.box((X0, 0, zf - 0.3), (0, TOP, -T + 0.001), b)
    ex.box((W, 0, zf - 0.3), (X1, TOP, -T + 0.001), b)
    ex.box((0, GLASS_Y[1], zf - 0.3), (W, TOP, -T + 0.001), b)
    ex.box((0, 0, zf - 0.3), (DOOR_X[0] - 0.1, GLASS_Y[0] - 0.04, -T + 0.001), b)
    ex.box((DOOR_X[1] + 0.1, 0, zf - 0.3), (W, GLASS_Y[0] - 0.04, -T + 0.001), b)
    # side return walls of the recessed shopfront (reveals)
    ex.box((-0.3, 0, zf - 0.3), (0, GLASS_Y[1], -0.16), b)
    ex.box((W, 0, zf - 0.3), (W + 0.3, GLASS_Y[1], -0.16), b)
    ex.done(uv_scale=1.0)

    # sign band: black fascia with backlit letters (letters built from font)
    sb = Builder("sign_band", bevel=0.006)
    sb.box((1.0, 3.55, zf - 0.42), (W - 1.0, 4.35, zf - 0.3), M["sign_face"])
    sb.done()

    # sidewalk, curb, road, far curb & sidewalk
    gr = Builder("street_ground-col")
    gr.box((-30, -0.3, -5.0), (W + 30, -0.01, -T), M["sidewalk"])
    gr.box((-30, -0.3, -5.25), (W + 30, -0.01, -5.0), M["curb"])
    gr.box((-30, -0.5, -14.0), (W + 30, -0.16, -5.25), M["asphalt"])
    gr.box((-30, -0.3, -14.25), (W + 30, -0.01, -14.0), M["curb"])
    gr.box((-30, -0.3, -19.0), (W + 30, -0.01, -14.25), M["sidewalk"])
    gr.done(uv_scale=1.0)


def build_sign_letters():
    """3D channel letters 'PETISHOP' using Barlow Condensed Bold."""
    font_path = os.path.join(lib.ROOT, "assets", "fonts", "BarlowCondensed_700Bold.ttf")
    fnt = bpy.data.fonts.load(font_path)
    cu = bpy.data.curves.new("sign_text", "FONT")
    cu.body = "PETISHOP"
    cu.font = fnt
    cu.size = 0.62
    cu.extrude = 0.03
    cu.bevel_depth = 0.004
    cu.align_x = "CENTER"
    cu.align_y = "CENTER"
    cu.space_character = 1.12
    ob = bpy.data.objects.new("sign_letters", cu)
    bpy.context.scene.collection.objects.link(ob)
    zf = -T - 0.02 - 0.42
    ob.location = g(W / 2, 3.95, zf - 0.03)
    ob.rotation_euler = (math.radians(90), 0, math.radians(180))   # face the street (-z)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    bpy.ops.object.convert(target="MESH")
    ob = bpy.context.view_layer.objects.active
    ob.data.materials.clear()
    ob.data.materials.append(M["sign_letters"])
    lib.world_uv(ob)
    return ob


def main():
    lib.reset()
    mats()
    build_floor()
    build_walls()
    build_trusses()
    build_storefront()
    build_storeroom_parts()
    build_exterior()
    build_sign_letters()
    lib.export_glb(os.path.join(OUT, "store_shell.glb"))
    layout = {
        "size": [W, H, D], "wall": T, "storeroom": [Z_SR0, Z_SR1, SR_H],
        "door_x": DOOR_X, "door_h": DOOR_H, "backdoor_x": BACKDOOR_X, "backdoor_h": BACKDOOR_H,
        "shutter_x": SHUTTER_X, "glass_y": GLASS_Y, "wood_zones": WOOD_ZONES,
        "truss_z": [1.5, 4.5, 7.5, 10.5], "truss_bottom": H - 0.66,
    }
    json.dump(layout, open(os.path.join(OUT, "store_layout.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
