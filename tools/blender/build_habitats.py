"""Animal habitats -> assets/models/fixtures/<name>.glb

    python3 tools/blender/build_habitats.py [name ...]

Hard-surface models of the live-animal enclosures the shop can buy (Godot coords,
origin on the floor, +z = customer-facing front). Their gameplay metadata (living
volume, perches, bowl / bottle positions, natural decor from Poly Haven) lives next
to the furniture entry in data/furniture.json ("habitat").

  aquarium      120 l glass tank on a cabinet: gravel bed, plants, filter, LED hood
  bird_cage     powder-coated wire cage on a stand: tray, perches, swing, seed / water cups
  parrot_cage   wrought-iron dome cage on castors: thick perches, steel bowls
  small_cage    plastic-base rodent cage with wire top on a side table: bedding, house, wheel, bottle
  terrarium     front-opening glass terrarium on a cabinet: sand, mesh lid, heat lamp, water dish
  pet_pen       low glass-walled display pen for kittens and puppies: fleece floor, bowls
  pet_carrier   plastic carrier a sold animal leaves in (a checkout item: assets/models/products)
Food / water contents are separate objects (<habitat>_food, <habitat>_water) so the
game can show them empty or full.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402,F401
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

import lib  # noqa: E402
from build_store_shell import Builder, _rod  # noqa: E402
from lib import g  # noqa: E402

OUT = os.path.join(lib.ROOT, "assets", "models", "fixtures")
M = {}


def mats():
    for n, c in {
        "metal_black": (0.03, 0.03, 0.03, 1), "metal_white": (0.85, 0.85, 0.85, 1), "metal_chrome": (0.9, 0.9, 0.9, 1),
        "metal_brushed": (0.7, 0.7, 0.7, 1), "plastic_black": (0.03, 0.03, 0.03, 1), "plastic_white": (0.8, 0.8, 0.8, 1),
        "plastic_grey": (0.3, 0.3, 0.3, 1), "plastic_teal": (0.1, 0.4, 0.42, 1), "plastic_clear": (0.9, 0.95, 0.95, 0.3),
        "glass_tank": (0.8, 0.9, 0.9, 0.1), "water_tank": (0.5, 0.7, 0.7, 0.2), "gravel_fine": (0.5, 0.45, 0.4, 1),
        "sand_terrarium": (0.8, 0.7, 0.5, 1), "bedding": (0.85, 0.75, 0.55, 1), "fleece": (0.7, 0.6, 0.5, 1),
        "wood_dark": (0.3, 0.2, 0.12, 1), "wood_slat": (0.7, 0.55, 0.4, 1), "perch_wood": (0.5, 0.35, 0.2, 1),
        "plant_aquatic": (0.2, 0.45, 0.15, 1), "plant_aquatic_red": (0.5, 0.2, 0.1, 1),
        "backdrop_aqua": (0.02, 0.05, 0.08, 1), "ceramic_white": (0.9, 0.9, 0.88, 1), "light_led_cool": (1, 1, 1, 1),
        "light_heat": (1, 0.7, 0.4, 1), "rubber_mat": (0.03, 0.03, 0.03, 1), "mesh_screen": (0.05, 0.05, 0.05, 1),
        "seed_mix": (0.7, 0.6, 0.4, 1), "water_still": (0.6, 0.75, 0.8, 0.4),
    }.items():
        M[n] = lib.mat(n, c)


def fresh():
    lib.reset()
    mats()


def save(name):
    lib.export_glb(os.path.join(OUT, f"{name}.glb"))


# ----------------------------------------------------------------------------- helpers
def lathe(b, profile, centre, m, seg=24, cap_bottom=True, cap_top=False):
    """Surface of revolution: profile = [(radius, y)] around a vertical axis, outward normals
    while the profile climbs (a profile that comes back down faces the axis: bowl insides)."""
    cx, cy, cz = centre
    rings = []
    for r, y in profile:
        ring = []
        for i in range(seg):
            a = 2 * math.pi * i / seg
            ring.append(b.bm.verts.new(g(cx + math.cos(a) * r, cy + y, cz + math.sin(a) * r)))
        rings.append(ring)
    mi = b._mi(m)
    for k in range(len(rings) - 1):
        for i in range(seg):
            j = (i + 1) % seg
            f = b.bm.faces.new((rings[k][i], rings[k + 1][i], rings[k + 1][j], rings[k][j]))
            f.material_index = mi
            f.smooth = True
    if cap_bottom and profile[0][0] > 1e-4:
        f = b.bm.faces.new(rings[0])
        f.material_index = mi
    if cap_top and profile[-1][0] > 1e-4:
        f = b.bm.faces.new(rings[-1][::-1])
        f.material_index = mi


def disc(b, centre, r, m, seg=24, y_up=True):
    cx, cy, cz = centre
    vs = [b.bm.verts.new(g(cx + math.cos(2 * math.pi * i / seg) * r, cy, cz + math.sin(2 * math.pi * i / seg) * r))
          for i in range(seg)]
    f = b.bm.faces.new(vs[::-1] if y_up else vs)
    f.material_index = b._mi(m)
    return f


def heightfield(b, x0, x1, z0, z1, y_fn, m, nx=24, nz=12):
    """Uneven top surface (gravel / sand / bedding), normals up."""
    vs = [[b.bm.verts.new(g(x0 + (x1 - x0) * i / nx, y_fn(x0 + (x1 - x0) * i / nx, z0 + (z1 - z0) * k / nz),
                             z0 + (z1 - z0) * k / nz)) for k in range(nz + 1)] for i in range(nx + 1)]
    mi = b._mi(m)
    for i in range(nx):
        for k in range(nz):
            f = b.bm.faces.new((vs[i][k], vs[i][k + 1], vs[i + 1][k + 1], vs[i + 1][k]))
            f.material_index = mi
            f.smooth = True


def wire_box(b, x0, x1, y0, y1, z0, z1, pitch, r, m, rings=(), door=None, seg=6):
    """Vertical bars on all four sides + horizontal rings at the given heights.
    door = (x0, x1, y0, y1): a framed hatch drawn just outside the front bars."""
    def bars(p0, p1, n):
        for i in range(n + 1):
            p = Vector(p0).lerp(Vector(p1), i / n)
            _rod(b, (p.x, y0, p.z), (p.x, y1, p.z), r, m, seg)
    nx = max(2, int((x1 - x0) / pitch))
    nz = max(2, int((z1 - z0) / pitch))
    bars((x0, 0, z1), (x1, 0, z1), nx)
    bars((x0, 0, z0), (x1, 0, z0), nx)
    bars((x0, 0, z0), (x0, 0, z1), nz)
    bars((x1, 0, z0), (x1, 0, z1), nz)
    for y in list(rings) + [y0 + 0.004, y1]:
        for a, c in (((x0, y, z0), (x1, y, z0)), ((x0, y, z1), (x1, y, z1)), ((x0, y, z0), (x0, y, z1)), ((x1, y, z0), (x1, y, z1))):
            _rod(b, a, c, r * 1.4, m, seg)
    if door:
        dx0, dx1, dy0, dy1 = door
        zf = z1 + r * 2.2
        for a, c in (((dx0, dy0, zf), (dx1, dy0, zf)), ((dx0, dy1, zf), (dx1, dy1, zf)),
                     ((dx0, dy0, zf), (dx0, dy1, zf)), ((dx1, dy0, zf), (dx1, dy1, zf))):
            _rod(b, a, c, r * 1.8, m, seg)
        _rod(b, (dx0 - 0.01, dy1 - 0.01, zf + r), (dx0 + 0.01, dy1 - 0.01, zf + r), r * 1.5, m, seg)


def wire_roof(b, x0, x1, z0, z1, y, rise, pitch, r, m, seg=6):
    """Arched roof: bars across x following an arc in z."""
    n = max(2, int((x1 - x0) / pitch))
    k = 10
    for i in range(n + 1):
        x = x0 + (x1 - x0) * i / n
        pts = [(x, y + rise * math.sin(math.pi * j / k), z0 + (z1 - z0) * j / k) for j in range(k + 1)]
        for a, c in zip(pts, pts[1:]):
            _rod(b, a, c, r, m, seg)
    for j in range(1, 10):
        z = z0 + (z1 - z0) * j / 10
        yy = y + rise * math.sin(math.pi * j / 10)
        _rod(b, (x0, yy, z), (x1, yy, z), r * 1.2, m, seg)


def plant_blades(b, base, n, h, w, m, seed=1, spread=0.35):
    """Aquatic plant: a fan of curved strap leaves (double sided via the material)."""
    import random
    rnd = random.Random(seed)
    bx, by, bz = base
    for i in range(n):
        a = rnd.uniform(0, 2 * math.pi)
        lean = rnd.uniform(0.1, spread)
        hh = h * rnd.uniform(0.6, 1.0)
        ww = w * rnd.uniform(0.7, 1.1)
        k = 6
        dirx, dirz = math.cos(a), math.sin(a)
        side = (-dirz, dirx)
        left, right = [], []
        for j in range(k + 1):
            t = j / k
            off = lean * hh * t * t
            y = by + hh * t
            cx, cz = bx + dirx * off, bz + dirz * off
            half = ww * (0.35 + 0.65 * math.sin(math.pi * min(t * 1.1, 1.0))) * 0.5 * (1 - t * 0.6)
            left.append(b.bm.verts.new(g(cx + side[0] * half, y, cz + side[1] * half)))
            right.append(b.bm.verts.new(g(cx - side[0] * half, y, cz - side[1] * half)))
        mi = b._mi(m)
        for j in range(k):
            f = b.bm.faces.new((left[j], right[j], right[j + 1], left[j + 1]))
            f.material_index = mi
            f.smooth = True


def bowl(b, centre, r, h, m):
    lathe(b, [(r * 0.78, 0.0), (r * 0.92, h * 0.2), (r, h), (r * 0.9, h * 1.02), (r * 0.8, h * 0.35), (r * 0.6, h * 0.25)],
          centre, m, seg=28, cap_top=True)


def water_bottle(b, top, h, r, inward):
    """Drinking bottle hung outside the wires: clear body, teal cap, steel spout bent in along `inward` (dx, dz)."""
    x, y, z = top
    ix, iz = inward
    lathe(b, [(r * 0.98, -h), (r, -h + 0.01), (r, -0.015), (r * 0.6, 0.0), (0.002, 0.003)], (x, y, z), M["plastic_clear"], seg=20)
    lathe(b, [(r * 0.75, -h - 0.022), (r * 0.9, -h - 0.012), (r * 0.9, -h + 0.002)], (x, y, z), M["plastic_teal"], seg=20)
    _rod(b, (x, y - h - 0.02, z), (x + ix, y - h - 0.075, z + iz), 0.0035, M["metal_chrome"], 10)
    _rod(b, (x - ix * 0.45, y - h * 0.5, z - iz * 0.45), (x + ix * 0.55, y - h * 0.5, z + iz * 0.55), 0.0012, M["metal_chrome"], 6)


# ============================================================================= habitats
def aquarium():
    fresh()
    W, D = 1.0, 0.42
    y0, y1 = 0.76, 1.26
    c = Builder("aquarium_cabinet-col", bevel=0.004)
    c.box((-W / 2, 0.0, -D / 2), (W / 2, 0.74, D / 2), M["wood_dark"])
    c.box((-W / 2 + 0.01, 0.0, D / 2), (W / 2 - 0.01, 0.06, D / 2 + 0.005), M["plastic_black"])      # plinth
    c.box((-W / 2 + 0.03, 0.09, D / 2 + 0.0005), (-0.01, 0.7, D / 2 + 0.006), M["wood_dark"])         # doors
    c.box((0.01, 0.09, D / 2 + 0.0005), (W / 2 - 0.03, 0.7, D / 2 + 0.006), M["wood_dark"])
    c.done()
    h = Builder("aquarium_handles")
    for x in (-0.04, 0.04):
        _rod(h, (x, 0.35, D / 2 + 0.02), (x, 0.47, D / 2 + 0.02), 0.005, M["metal_brushed"], 10)
        _rod(h, (x, 0.35, D / 2 + 0.006), (x, 0.35, D / 2 + 0.02), 0.004, M["metal_brushed"], 8)
        _rod(h, (x, 0.47, D / 2 + 0.006), (x, 0.47, D / 2 + 0.02), 0.004, M["metal_brushed"], 8)
    h.done()
    # glass box with black silicone trims
    t = 0.008
    gl = Builder("aquarium_glass")
    gm = M["glass_tank"]
    gl.box((-W / 2, y0, D / 2 - t), (W / 2, y1, D / 2), gm)
    gl.box((-W / 2, y0, -D / 2), (W / 2, y1, -D / 2 + t), gm)
    gl.box((-W / 2, y0, -D / 2 + t), (-W / 2 + t, y1, D / 2 - t), gm)
    gl.box((W / 2 - t, y0, -D / 2 + t), (W / 2, y1, D / 2 - t), gm)
    gl.done()
    tr = Builder("aquarium_trim", bevel=0.002)
    for y in (y0 - 0.02, y1 - 0.004):
        hh = 0.022 if y < 1 else 0.012
        tr.box((-W / 2 - 0.004, y, D / 2 - 0.004), (W / 2 + 0.004, y + hh, D / 2 + 0.004), M["plastic_black"])
        tr.box((-W / 2 - 0.004, y, -D / 2 - 0.004), (W / 2 + 0.004, y + hh, -D / 2 + 0.004), M["plastic_black"])
        tr.box((-W / 2 - 0.004, y, -D / 2), (-W / 2 + 0.004, y + hh, D / 2), M["plastic_black"])
        tr.box((W / 2 - 0.004, y, -D / 2), (W / 2 + 0.004, y + hh, D / 2), M["plastic_black"])
    tr.box((-W / 2 + t, y0 - 0.02, -D / 2 + t), (W / 2 - t, y0, D / 2 - t), M["plastic_black"])          # bottom pane
    # hood with LED bar
    tr.box((-W / 2 - 0.006, y1 + 0.008, -D / 2 - 0.006), (W / 2 + 0.006, y1 + 0.052, D / 2 + 0.006), M["plastic_black"])
    tr.box((-W / 2 + 0.004, y0, -D / 2 - 0.003), (W / 2 - 0.004, y1, -D / 2 - 0.0015), M["backdrop_aqua"])     # printed backdrop
    tr.done()
    led = Builder("aquarium_led")
    led.box((-W / 2 + 0.04, y1 + 0.004, -0.03), (W / 2 - 0.04, y1 + 0.008, 0.03), M["light_led_cool"])
    led.done()
    # water volume (inner), gravel bed
    wa = Builder("aquarium_water")
    wa.box((-W / 2 + t, y0 + 0.002, -D / 2 + t), (W / 2 - t, y1 - 0.045, D / 2 - t), M["water_tank"])
    wa.done()
    gr = Builder("aquarium_gravel")
    heightfield(gr, -W / 2 + t + 0.001, W / 2 - t - 0.001, -D / 2 + t + 0.001, D / 2 - t - 0.001,
                lambda x, z: y0 + 0.035 + 0.025 * (0.5 - z / D) + 0.006 * math.sin(x * 9) * math.cos(z * 13), M["gravel_fine"], 40, 14)
    gr.box((-W / 2 + t, y0, -D / 2 + t), (W / 2 - t, y0 + 0.024, D / 2 - t), M["gravel_fine"])
    gr.done()
    # plants: tall background clumps, low foreground carpet
    pl = Builder("aquarium_plants")
    clumps = (  # x, z, blades, height, leaf width, lean  (vallisneria strands at the back, swords mid, carpet front)
        (-0.42, -0.15, 22, 0.42, 0.011, 0.25), (-0.3, -0.16, 18, 0.4, 0.01, 0.2), (-0.12, -0.165, 20, 0.43, 0.01, 0.22),
        (0.05, -0.16, 16, 0.38, 0.011, 0.2), (0.4, -0.15, 24, 0.42, 0.011, 0.25), (0.28, -0.16, 18, 0.4, 0.01, 0.2),
        (-0.33, -0.04, 12, 0.2, 0.045, 0.55), (0.22, -0.05, 11, 0.22, 0.05, 0.55), (0.42, 0.05, 9, 0.12, 0.035, 0.6),
        (-0.43, 0.08, 10, 0.07, 0.016, 0.7), (-0.2, 0.12, 9, 0.05, 0.014, 0.8), (0.1, 0.13, 8, 0.05, 0.014, 0.8),
    )
    for i, (x, z, n, hh, w, lean) in enumerate(clumps):
        plant_blades(pl, (x, y0 + 0.045, z), n, hh, w, M["plant_aquatic"] if i % 3 else M["plant_aquatic_red"], seed=i + 3,
                     spread=lean)
    pl.done()
    # filter intake, heater (back glass)
    eq = Builder("aquarium_equipment")
    _rod(eq, (0.3, y0 + 0.06, -D / 2 + 0.03), (0.3, y1 - 0.03, -D / 2 + 0.03), 0.008, M["plastic_clear"], 12)
    lathe(eq, [(0.014, 0.0), (0.016, 0.004), (0.016, 0.06), (0.012, 0.065)], (0.3, y0 + 0.055, -D / 2 + 0.03), M["plastic_black"], 16)
    _rod(eq, (-0.3, y0 + 0.1, -D / 2 + 0.025), (-0.3, y0 + 0.32, -D / 2 + 0.025), 0.009, M["plastic_clear"], 12)
    _rod(eq, (-0.3, y0 + 0.32, -D / 2 + 0.025), (-0.3, y1 - 0.02, -D / 2 + 0.025), 0.01, M["plastic_black"], 12)
    eq.done()
    save("aquarium")


def _stand_legs(b, x, z, y_top, m, r=0.012):
    for sx in (-1, 1):
        for sz in (-1, 1):
            _rod(b, (sx * x, 0.04, sz * z), (sx * x * 0.92, y_top, sz * z * 0.92), r, m, 10)
            lathe(b, [(0.022, 0.0), (0.024, 0.01), (0.018, 0.04)], (sx * x, 0.0, sz * z), M["plastic_black"], 14)


def bird_cage():
    fresh()
    W, D = 0.6, 0.4
    st = Builder("bird_cage_stand")
    _stand_legs(st, 0.26, 0.17, 0.8, M["metal_white"])
    for y in (0.3,):
        for a, c in (((-0.25, y, -0.16), (0.25, y, -0.16)), ((-0.25, y, 0.16), (0.25, y, 0.16)),
                     ((-0.25, y, -0.16), (-0.25, y, 0.16)), ((0.25, y, -0.16), (0.25, y, 0.16))):
            _rod(st, a, c, 0.006, M["metal_white"], 8)
    st.box((-0.24, 0.302, -0.15), (0.24, 0.31, 0.15), M["metal_white"])                          # shelf
    st.done()
    tray = Builder("bird_cage_tray-col", bevel=0.004)
    tray.box((-W / 2, 0.8, -D / 2), (W / 2, 0.9, D / 2), M["plastic_white"])
    tray.box((-W / 2 + 0.02, 0.84, D / 2), (W / 2 - 0.02, 0.88, D / 2 + 0.004), M["plastic_grey"])  # pull-out drawer
    tray.done()
    gb = Builder("bird_cage_grit")
    gb.box((-W / 2 + 0.012, 0.895, -D / 2 + 0.012), (W / 2 - 0.012, 0.9, D / 2 - 0.012), M["sand_terrarium"])
    gb.done()
    wb = Builder("bird_cage_wire")
    wire_box(wb, -W / 2 + 0.006, W / 2 - 0.006, 0.9, 1.42, -D / 2 + 0.006, D / 2 - 0.006, 0.012, 0.0013, M["metal_white"],
             rings=(1.08, 1.25), door=(-0.08, 0.08, 1.0, 1.16), seg=5)
    wire_roof(wb, -W / 2 + 0.006, W / 2 - 0.006, -D / 2 + 0.006, D / 2 - 0.006, 1.42, 0.08, 0.02, 0.0013, M["metal_white"], seg=5)
    # carry handle
    for x0, x1 in ((-0.06, 0.06),):
        pts = [(x0 + (x1 - x0) * i / 8, 1.5 + 0.035 * math.sin(math.pi * i / 8), 0.0) for i in range(9)]
        for a, c in zip(pts, pts[1:]):
            _rod(wb, a, c, 0.003, M["metal_white"], 8)
    wb.done()
    pe = Builder("bird_cage_perches")
    for (a, c) in (((-W / 2 + 0.01, 1.05, 0.04), (0.02, 1.05, 0.04)), ((-0.02, 1.2, -0.06), (W / 2 - 0.01, 1.2, -0.06))):
        _rod(pe, a, c, 0.0075, M["perch_wood"], 12)
    # swing
    _rod(pe, (-0.07, 1.42, 0.0), (-0.07, 1.31, 0.0), 0.001, M["metal_white"], 4)
    _rod(pe, (0.07, 1.42, 0.0), (0.07, 1.31, 0.0), 0.001, M["metal_white"], 4)
    _rod(pe, (-0.075, 1.31, 0.0), (0.075, 1.31, 0.0), 0.005, M["perch_wood"], 10)
    pe.done()
    # seed and water cups hooked inside the front bars, small mirror toy
    cu = Builder("bird_cage_cups", bevel=0.002)
    for x, m, n in ((-0.2, M["seed_mix"], "food"), (0.2, M["water_still"], "water")):
        cu.box((x - 0.045, 0.98, D / 2 - 0.05), (x + 0.045, 0.985, D / 2 - 0.008), M["plastic_white"])
        cu.box((x - 0.045, 0.985, D / 2 - 0.05), (x - 0.04, 1.035, D / 2 - 0.008), M["plastic_white"])
        cu.box((x + 0.04, 0.985, D / 2 - 0.05), (x + 0.045, 1.035, D / 2 - 0.008), M["plastic_white"])
        cu.box((x - 0.04, 0.985, D / 2 - 0.05), (x + 0.04, 1.035, D / 2 - 0.046), M["plastic_white"])
        cu.box((x - 0.04, 0.985, D / 2 - 0.012), (x + 0.04, 1.035, D / 2 - 0.008), M["plastic_white"])
        # contents: own object so the game can show the cup empty / full
        fill = Builder("bird_cage_" + n)
        fill.box((x - 0.04, 0.986, D / 2 - 0.046), (x + 0.04, 1.03, D / 2 - 0.012), m)
        fill.done()
    cu.done()
    mi = Builder("bird_cage_mirror")
    disc(mi, (0.2, 1.33, -0.16), 0.03, M["plastic_teal"], 20)
    mi.done()
    save("bird_cage")


def parrot_cage():
    fresh()
    W, D = 0.78, 0.62
    base = Builder("parrot_cage_base-col", bevel=0.006)
    base.box((-W / 2, 0.12, -D / 2), (W / 2, 0.16, D / 2), M["metal_black"])
    base.box((-W / 2 - 0.03, 0.5, -D / 2 - 0.03), (W / 2 + 0.03, 0.62, D / 2 + 0.03), M["metal_black"])   # seed skirt tray
    base.box((-W / 2 + 0.02, 0.62, -D / 2 + 0.02), (W / 2 - 0.02, 0.64, D / 2 - 0.02), M["metal_black"])
    base.done()
    lg = Builder("parrot_cage_legs")
    for sx in (-1, 1):
        for sz in (-1, 1):
            _rod(lg, (sx * W * 0.45, 0.06, sz * D * 0.45), (sx * W * 0.45, 0.52, sz * D * 0.45), 0.014, M["metal_black"], 10)
            lathe(lg, [(0.03, 0.0), (0.03, 0.05), (0.012, 0.065)], (sx * W * 0.45, 0.0, sz * D * 0.45), M["rubber_mat"], 14)
    lg.done()
    gb = Builder("parrot_cage_grit")
    gb.box((-W / 2 + 0.025, 0.64, -D / 2 + 0.025), (W / 2 - 0.025, 0.645, D / 2 - 0.025), M["bedding"])
    gb.done()
    wb = Builder("parrot_cage_wire")
    wire_box(wb, -W / 2 + 0.02, W / 2 - 0.02, 0.64, 1.5, -D / 2 + 0.02, D / 2 - 0.02, 0.022, 0.0026, M["metal_black"],
             rings=(0.95, 1.25), door=(-0.15, 0.15, 0.78, 1.2), seg=6)
    wire_roof(wb, -W / 2 + 0.02, W / 2 - 0.02, -D / 2 + 0.02, D / 2 - 0.02, 1.5, 0.22, 0.035, 0.0026, M["metal_black"], seg=6)
    wb.done()
    pe = Builder("parrot_cage_perches")
    _rod(pe, (-W / 2 + 0.03, 0.98, 0.05), (W / 2 - 0.03, 0.98, 0.05), 0.016, M["perch_wood"], 14)
    _rod(pe, (-W / 2 + 0.03, 1.28, -0.12), (0.12, 1.28, -0.12), 0.014, M["perch_wood"], 14)
    pe.done()
    bw = Builder("parrot_cage_bowls")
    for x, m, n in ((-0.2, M["seed_mix"], "food"), (0.2, M["water_still"], "water")):
        bowl(bw, (x, 0.82, D / 2 - 0.08), 0.06, 0.05, M["metal_brushed"])
        fill = Builder("parrot_cage_" + n)
        disc(fill, (x, 0.85, D / 2 - 0.08), 0.052, m, 24)
        fill.done()
        _rod(bw, (x - 0.07, 0.86, D / 2 - 0.02), (x + 0.07, 0.86, D / 2 - 0.02), 0.004, M["metal_black"], 8)
    bw.done()
    save("parrot_cage")


def small_cage():
    fresh()
    W, D = 1.0, 0.52
    tb = Builder("small_cage_table-col", bevel=0.006)
    tb.box((-W / 2 - 0.02, 0.66, -D / 2 - 0.02), (W / 2 + 0.02, 0.7, D / 2 + 0.02), M["wood_slat"])
    for sx in (-1, 1):
        for sz in (-1, 1):
            tb.box((sx * (W / 2 - 0.02) - 0.025, 0.0, sz * (D / 2 - 0.02) - 0.025),
                   (sx * (W / 2 - 0.02) + 0.025, 0.66, sz * (D / 2 - 0.02) + 0.025), M["wood_slat"])
    tb.box((-W / 2, 0.12, -D / 2), (W / 2, 0.14, D / 2), M["wood_slat"])                         # lower shelf
    tb.done()
    tub = Builder("small_cage_tub-col", bevel=0.012)
    # plastic tub: walls + floor (open top so the bedding shows)
    t = 0.006
    y0, y1 = 0.7, 0.88
    tub.box((-W / 2, y0, -D / 2), (W / 2, y0 + t, D / 2), M["plastic_grey"])
    tub.box((-W / 2, y0, D / 2 - t), (W / 2, y1, D / 2), M["plastic_grey"])
    tub.box((-W / 2, y0, -D / 2), (W / 2, y1, -D / 2 + t), M["plastic_grey"])
    tub.box((-W / 2, y0, -D / 2), (-W / 2 + t, y1, D / 2), M["plastic_grey"])
    tub.box((W / 2 - t, y0, -D / 2), (W / 2, y1, D / 2), M["plastic_grey"])
    r0, r1, k = y1 - 0.012, y1 + 0.006, 0.018                                                      # clip rim
    tub.box((-W / 2 - 0.006, r0, D / 2 - k), (W / 2 + 0.006, r1, D / 2 + 0.006), M["plastic_teal"])
    tub.box((-W / 2 - 0.006, r0, -D / 2 - 0.006), (W / 2 + 0.006, r1, -D / 2 + k), M["plastic_teal"])
    tub.box((-W / 2 - 0.006, r0, -D / 2 + k), (-W / 2 + k, r1, D / 2 - k), M["plastic_teal"])
    tub.box((W / 2 - k, r0, -D / 2 + k), (W / 2 + 0.006, r1, D / 2 - k), M["plastic_teal"])
    tub.done()
    be = Builder("small_cage_bedding")
    heightfield(be, -W / 2 + t, W / 2 - t, -D / 2 + t, D / 2 - t,
                lambda x, z: y0 + 0.045 + 0.012 * math.sin(x * 7 + 1) * math.cos(z * 9) + 0.01 * math.sin(x * 23) * math.sin(z * 17),
                M["bedding"], 36, 16)
    be.done()
    wb = Builder("small_cage_wire")
    wire_box(wb, -W / 2 + 0.01, W / 2 - 0.01, y1, 1.15, -D / 2 + 0.01, D / 2 - 0.01, 0.02, 0.0016, M["metal_white"],
             rings=(1.0,), door=(-0.12, 0.12, 0.93, 1.12), seg=5)
    # flat roof grid
    for i in range(1, int(W / 0.02)):
        x = -W / 2 + 0.01 + i * 0.02
        _rod(wb, (x, 1.15, -D / 2 + 0.01), (x, 1.15, D / 2 - 0.01), 0.0016, M["metal_white"], 5)
    wb.done()
    # wooden house, exercise wheel, ceramic bowl, bottle
    ho = Builder("small_cage_house", bevel=0.004)
    hx, hz = -0.33, -0.08
    ho.box((hx - 0.1, y0 + 0.04, hz - 0.08), (hx + 0.1, y0 + 0.16, hz - 0.068), M["wood_slat"])
    ho.box((hx - 0.1, y0 + 0.04, hz + 0.068), (hx - 0.03, y0 + 0.16, hz + 0.08), M["wood_slat"])
    ho.box((hx + 0.03, y0 + 0.04, hz + 0.068), (hx + 0.1, y0 + 0.16, hz + 0.08), M["wood_slat"])
    ho.box((hx - 0.03, y0 + 0.12, hz + 0.068), (hx + 0.03, y0 + 0.16, hz + 0.08), M["wood_slat"])
    ho.box((hx - 0.1, y0 + 0.04, hz - 0.08), (hx - 0.088, y0 + 0.16, hz + 0.08), M["wood_slat"])
    ho.box((hx + 0.088, y0 + 0.04, hz - 0.08), (hx + 0.1, y0 + 0.16, hz + 0.08), M["wood_slat"])
    ho.box((hx - 0.115, y0 + 0.16, hz - 0.095), (hx + 0.115, y0 + 0.175, hz + 0.095), M["wood_slat"])
    ho.done()
    wh = Builder("small_cage_wheel")
    wx, wy, wz, wr = 0.3, y0 + 0.17, -0.1, 0.12
    seg = 32
    for side in (-0.03, 0.03):
        for i in range(seg):
            a0, a1 = 2 * math.pi * i / seg, 2 * math.pi * (i + 1) / seg
            _rod(wh, (wx + math.cos(a0) * wr, wy + math.sin(a0) * wr, wz + side), (wx + math.cos(a1) * wr, wy + math.sin(a1) * wr, wz + side),
                 0.004, M["plastic_teal"], 6)
    for i in range(0, seg, 2):
        a = 2 * math.pi * i / seg
        _rod(wh, (wx + math.cos(a) * wr, wy + math.sin(a) * wr, wz - 0.03), (wx + math.cos(a) * wr, wy + math.sin(a) * wr, wz + 0.03),
             0.0025, M["plastic_teal"], 5)
    for i in range(4):
        a = math.pi / 4 + i * math.pi / 2
        _rod(wh, (wx, wy, wz - 0.03), (wx + math.cos(a) * wr, wy + math.sin(a) * wr, wz - 0.03), 0.003, M["plastic_teal"], 5)
    _rod(wh, (wx, wy, wz - 0.03), (wx, wy, -D / 2 + 0.01), 0.004, M["metal_chrome"], 6)
    _rod(wh, (wx, wy, -D / 2 + 0.01), (wx, y0 + 0.04, -D / 2 + 0.01), 0.005, M["plastic_teal"], 8)
    wh.done()
    bo = Builder("small_cage_bowl")
    bowl(bo, (0.0, y0 + 0.045, 0.12), 0.055, 0.035, M["ceramic_white"])
    fill = Builder("small_cage_food")
    disc(fill, (0.0, y0 + 0.068, 0.12), 0.046, M["seed_mix"], 24)
    fill.done()
    water_bottle(bo, (W / 2 + 0.025, 1.1, 0.12), 0.13, 0.028, (-0.06, 0.0))
    bo.done()
    save("small_cage")


def terrarium():
    fresh()
    W, D = 0.9, 0.46
    y0, y1 = 0.74, 1.2
    cb = Builder("terrarium_cabinet-col", bevel=0.004)
    cb.box((-W / 2, 0.0, -D / 2), (W / 2, 0.72, D / 2), M["plastic_black"])
    cb.box((-W / 2 + 0.03, 0.08, D / 2), (-0.008, 0.68, D / 2 + 0.006), M["wood_dark"])
    cb.box((0.008, 0.08, D / 2), (W / 2 - 0.03, 0.68, D / 2 + 0.006), M["wood_dark"])
    cb.done()
    fr = Builder("terrarium_frame", bevel=0.002)
    f = M["plastic_black"]
    e = 0.018
    for xa in (-W / 2, W / 2 - e):
        for za in (-D / 2, D / 2 - e):
            fr.box((xa, y0, za), (xa + e, y1, za + e), f)
    for y in (y0, y1 - e):
        fr.box((-W / 2, y, -D / 2), (W / 2, y + e, -D / 2 + e), f)
        fr.box((-W / 2, y, D / 2 - e), (W / 2, y + e, D / 2), f)
        fr.box((-W / 2, y, -D / 2), (-W / 2 + e, y + e, D / 2), f)
        fr.box((W / 2 - e, y, -D / 2), (W / 2, y + e, D / 2), f)
    fr.box((-W / 2, y0 + e, D / 2 - e), (W / 2, y0 + 0.1, D / 2 - 0.004), f)       # substrate front strip
    fr.box((-0.006, y0 + 0.1, D / 2 - e), (0.006, y1 - e, D / 2 - 0.002), f)       # door split
    fr.box((-W / 2, y0, -D / 2), (W / 2, y0 + 0.004, D / 2), f)
    fr.done()
    gl = Builder("terrarium_glass")
    gm = M["glass_tank"]
    gl.box((-W / 2 + e, y0 + 0.1, D / 2 - 0.012), (-0.006, y1 - e, D / 2 - 0.008), gm)
    gl.box((0.006, y0 + 0.1, D / 2 - 0.016), (W / 2 - e, y1 - e, D / 2 - 0.012), gm)
    gl.box((-W / 2 + e, y0 + e, -D / 2 + 0.004), (W / 2 - e, y1 - e, -D / 2 + 0.008), gm)
    gl.box((-W / 2 + 0.004, y0 + e, -D / 2 + e), (-W / 2 + 0.008, y1 - e, D / 2 - e), gm)
    gl.box((W / 2 - 0.008, y0 + e, -D / 2 + e), (W / 2 - 0.004, y1 - e, D / 2 - e), gm)
    gl.done()
    lid = Builder("terrarium_mesh")
    lid.box((-W / 2 + e, y1 - 0.006, -D / 2 + e), (W / 2 - e, y1 - 0.004, D / 2 - e), M["mesh_screen"])
    lid.done()
    # door hinges / lock knobs
    kn = Builder("terrarium_knobs")
    for x in (-0.03, 0.03):
        lathe(kn, [(0.008, 0.0), (0.008, 0.012), (0.004, 0.016)], (x, y0 + 0.24, D / 2 - 0.002), M["metal_chrome"], 12)
    kn.done()
    sa = Builder("terrarium_sand")
    heightfield(sa, -W / 2 + e, W / 2 - e, -D / 2 + e, D / 2 - e,
                lambda x, z: y0 + 0.05 + 0.03 * (0.5 - z / D) * 0.8 + 0.012 * math.sin(x * 5 + 0.5) * math.cos(z * 7), M["sand_terrarium"], 36, 16)
    sa.done()
    # heat lamp dome + UV tube on the mesh lid
    lp = Builder("terrarium_lamp")
    dome = [(0.072 * math.cos(t * math.pi / 2 * 0.92) + 0.004, 0.09 * math.sin(t * math.pi / 2 * 0.92)) for t in [i / 10 for i in range(11)]]
    lathe(lp, dome + [(0.012, 0.1), (0.012, 0.12)], (0.22, y1, -0.02), M["metal_brushed"], 32, cap_bottom=False, cap_top=True)
    lathe(lp, [(0.035, -0.002), (0.04, 0.01), (0.03, 0.04)], (0.22, y1 + 0.02, -0.02), M["light_heat"], 18)
    _rod(lp, (-0.38, y1 + 0.012, 0.08), (0.05, y1 + 0.012, 0.08), 0.009, M["plastic_white"], 12)
    _rod(lp, (-0.38, y1 + 0.012, 0.08), (-0.38, y1 + 0.03, 0.08), 0.006, M["plastic_black"], 8)
    lp.done()
    dish = Builder("terrarium_dish")
    bowl(dish, (-0.25, y0 + 0.06, 0.1), 0.06, 0.025, M["ceramic_white"])
    fill = Builder("terrarium_water")
    disc(fill, (-0.25, y0 + 0.077, 0.1), 0.05, M["water_still"], 24)
    fill.done()
    dish.done()
    save("terrarium")


def pet_pen():
    fresh()
    W, D = 1.4, 0.95
    h = 0.62
    pb = Builder("pet_pen_base-col", bevel=0.008)
    pb.box((-W / 2, 0.0, -D / 2), (W / 2, 0.08, D / 2), M["wood_dark"])
    pb.done()
    fl = Builder("pet_pen_fleece")
    heightfield(fl, -W / 2 + 0.03, W / 2 - 0.03, -D / 2 + 0.03, D / 2 - 0.03,
                lambda x, z: 0.087 + 0.004 * math.sin(x * 11) * math.sin(z * 8), M["fleece"], 30, 20)
    fl.done()
    po = Builder("pet_pen_posts", bevel=0.004)
    for x in (-W / 2, 0.0, W / 2):
        for z in (-D / 2, D / 2):
            po.box((x - 0.025, 0.08, z - 0.025), (x + 0.025, 0.08 + h, z + 0.025), M["wood_dark"])
    for z in (0.0,):
        for x in (-W / 2, W / 2):
            po.box((x - 0.025, 0.08, z - 0.025), (x + 0.025, 0.08 + h, z + 0.025), M["wood_dark"])
    # top rails
    po.box((-W / 2 - 0.025, 0.08 + h, -D / 2 - 0.025), (W / 2 + 0.025, 0.08 + h + 0.03, -D / 2 + 0.025), M["wood_dark"])
    po.box((-W / 2 - 0.025, 0.08 + h, D / 2 - 0.025), (W / 2 + 0.025, 0.08 + h + 0.03, D / 2 + 0.025), M["wood_dark"])
    po.box((-W / 2 - 0.025, 0.08 + h, -D / 2), (-W / 2 + 0.025, 0.08 + h + 0.03, D / 2), M["wood_dark"])
    po.box((W / 2 - 0.025, 0.08 + h, -D / 2), (W / 2 + 0.025, 0.08 + h + 0.03, D / 2), M["wood_dark"])
    po.done()
    gl = Builder("pet_pen_glass")
    gm = M["glass_tank"]
    for (x0, x1) in ((-W / 2 + 0.025, -0.025), (0.025, W / 2 - 0.025)):
        gl.box((x0, 0.08, -D / 2 - 0.004), (x1, 0.08 + h, -D / 2 + 0.004), gm)
        gl.box((x0, 0.08, D / 2 - 0.004), (x1, 0.08 + h, D / 2 + 0.004), gm)
    for (z0, z1) in ((-D / 2 + 0.025, -0.025), (0.025, D / 2 - 0.025)):
        gl.box((-W / 2 - 0.004, 0.08, z0), (-W / 2 + 0.004, 0.08 + h, z1), gm)
        gl.box((W / 2 - 0.004, 0.08, z0), (W / 2 + 0.004, 0.08 + h, z1), gm)
    gl.done()
    bw = Builder("pet_pen_bowls")
    for x, m, n in ((0.38, M["seed_mix"], "food"), (0.52, M["water_still"], "water")):
        bowl(bw, (x, 0.09, 0.28), 0.075, 0.05, M["metal_brushed"])
        fill = Builder("pet_pen_" + n)
        disc(fill, (x, 0.118, 0.28), 0.06, m, 24)
        fill.done()
    lathe(bw, [(0.08, 0.0), (0.08, 0.004)], (0.45, 0.087, 0.28), M["rubber_mat"], 24)
    bw.done()
    save("pet_pen")


def pet_carrier():
    """Plastic pet carrier: what a sold animal goes home in (scanned at the checkout).
    Saved with the product meshes (assets/models/products/pet_carrier.glb)."""
    fresh()
    W, H, L = 0.32, 0.3, 0.48
    sh = Builder("pet_carrier_shell", bevel=0.012)
    sh.box((-W / 2, 0.0, -L / 2), (W / 2, 0.15, L / 2), M["plastic_grey"])                 # base tub
    sh.box((-W / 2 + 0.004, 0.15, -L / 2 + 0.004), (W / 2 - 0.004, H - 0.01, L / 2 - 0.004), M["plastic_white"])
    sh.box((-W / 2 - 0.004, 0.142, -L / 2 - 0.004), (W / 2 + 0.004, 0.158, L / 2 + 0.004), M["plastic_grey"])  # rim
    sh.done()
    ve = Builder("pet_carrier_vents")
    for side in (-1, 1):                                                                      # side air slots
        x = side * (W / 2 - 0.002)
        for k in range(5):
            z = -0.15 + k * 0.06
            ve.box((x - 0.004, 0.19, z - 0.012), (x + 0.004, 0.25, z + 0.012), M["plastic_black"])
    ve.done()
    dr = Builder("pet_carrier_door")
    z = L / 2 + 0.004
    x0, x1, y0, y1 = -0.115, 0.115, 0.035, 0.255
    for a, c in (((x0, y0, z), (x1, y0, z)), ((x0, y1, z), (x1, y1, z)), ((x0, y0, z), (x0, y1, z)), ((x1, y0, z), (x1, y1, z))):
        _rod(dr, a, c, 0.005, M["metal_white"], 8)
    for i in range(1, 8):
        x = x0 + (x1 - x0) * i / 8
        _rod(dr, (x, y0, z), (x, y1, z), 0.0022, M["metal_white"], 6)
    for j in (1, 2):
        y = y0 + (y1 - y0) * j / 3
        _rod(dr, (x0, y, z), (x1, y, z), 0.0022, M["metal_white"], 6)
    dr.box((x1 - 0.01, 0.13, z), (x1 + 0.012, 0.16, z + 0.012), M["plastic_grey"])           # latch
    dr.done()
    ha = Builder("pet_carrier_handle")
    pts = [(0.0, H - 0.01 + 0.05 * math.sin(math.pi * i / 10), -0.09 + 0.18 * i / 10) for i in range(11)]
    for a, c in zip(pts, pts[1:]):
        _rod(ha, a, c, 0.011, M["plastic_grey"], 10)
    ha.done()
    # one mesh (Catalog.get_mesh takes the first MeshInstance of a product scene)
    lib.join([o for o in bpy.context.scene.objects if o.type == "MESH"], "pet_carrier")
    lib.export_glb(os.path.join(lib.ROOT, "assets", "models", "products", "pet_carrier.glb"))


BUILDERS = {"aquarium": aquarium, "bird_cage": bird_cage, "parrot_cage": parrot_cage, "small_cage": small_cage,
            "terrarium": terrarium, "pet_pen": pet_pen, "pet_carrier": pet_carrier}

if __name__ == "__main__":
    for n in sys.argv[1:] or list(BUILDERS):
        BUILDERS[n]()
