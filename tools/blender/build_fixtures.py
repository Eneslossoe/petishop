"""Store fixtures -> assets/models/fixtures/*.glb (+ shelf metadata JSON)

    python3 tools/blender/build_fixtures.py [name ...]

Every fixture is modelled around its own origin (Godot coords, floor = y 0) unless
noted. Shelf surfaces that hold merchandise are written to <name>.shelves.json:
    {"shelves": [{"id", "pos": [x, y, z] top-centre, "size": [w, d], "clear": h,
                  "facing": [fx, 0, fz]}]}
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402,F401  (before bmesh)
import bmesh  # noqa: E402

import lib  # noqa: E402
from build_store_shell import Builder, _rod  # noqa: E402

OUT = os.path.join(lib.ROOT, "assets", "models", "fixtures")
M = {}


def mats():
    for n, c in {
        "metal_black": (0.03, 0.03, 0.03, 1), "metal_frame": (0.03, 0.03, 0.03, 1),
        "metal_brushed": (0.7, 0.7, 0.7, 1), "metal_chrome": (0.9, 0.9, 0.9, 1),
        "metal_white": (0.85, 0.85, 0.85, 1), "wood_slat": (0.7, 0.55, 0.4, 1),
        "wood_shelf": (0.7, 0.55, 0.4, 1), "wood_dark": (0.3, 0.2, 0.12, 1),
        "counter_top": (0.6, 0.6, 0.6, 1), "concrete_plinth": (0.5, 0.5, 0.5, 1),
        "pegboard": (0.05, 0.05, 0.05, 1), "price_rail": (0.9, 0.9, 0.9, 1),
        "price_rail_clear": (0.9, 0.9, 0.9, 0.3), "plastic_black": (0.03, 0.03, 0.03, 1),
        "plastic_grey": (0.3, 0.3, 0.3, 1), "plastic_white": (0.8, 0.8, 0.8, 1),
        "screen_off": (0.01, 0.01, 0.01, 1), "light_panel": (1, 1, 1, 1), "light_led_cool": (1, 1, 1, 1),
        "glass_clear": (0.8, 0.9, 0.9, 0.2), "sisal": (0.7, 0.6, 0.4, 1), "carpet_cat": (0.6, 0.55, 0.5, 1),
        "rubber_mat": (0.03, 0.03, 0.03, 1), "sign_face": (0.02, 0.02, 0.02, 1),
        "wood_pallet": (0.75, 0.62, 0.45, 1),
        "plastic_bin_blue": (0.07, 0.25, 0.55, 1), "plastic_bin_lid": (0.08, 0.09, 0.1, 1),
        "rubber_tyre": (0.02, 0.02, 0.02, 1),
    }.items():
        M[n] = lib.mat(n, c)


def fresh():
    lib.reset()
    mats()


def save(name, shelves=None):
    lib.export_glb(os.path.join(OUT, f"{name}.glb"))
    if shelves is not None:
        with open(os.path.join(OUT, f"{name}.shelves.json"), "w") as f:
            json.dump({"shelves": shelves}, f, indent=1)


# ----------------------------------------------------------------------------- lighting
def track_rail(length=10.0):
    """Black 3-circuit track, 36 x 36 mm, along +z from 0..length; drop rods up to +0.62."""
    fresh()
    b = Builder("track_rail", bevel=0.002)
    m = M["metal_black"]
    b.box((-0.018, -0.036, 0), (0.018, 0, length), m)
    b.box((-0.012, -0.04, 0.0), (0.012, -0.036, length), M["plastic_grey"])  # contact slot
    b.box((-0.02, -0.038, -0.02), (0.02, 0.002, 0.0), m)                      # end caps
    b.box((-0.02, -0.038, length), (0.02, 0.002, length + 0.02), m)
    z = 0.3
    while z < length:
        b.cyl((0, 0.0, z), 0.004, 0.62, M["metal_brushed"], seg=8)           # suspension rod
        b.box((-0.022, 0.0, z - 0.03), (0.022, 0.012, z + 0.03), m)           # clamp
        b.cyl((0, 0.6, z), 0.012, 0.02, m, seg=12)                             # ceiling clamp
        z += 2.45
    b.done()
    save("track_rail")


def track_spot():
    """Two parts: base (adapter + yoke; origin = rail contact) and head (origin = tilt
    pivot, aims -Y). Godot pans the base around Y and tilts the head around X."""
    fresh()
    b = Builder("track_spot_base", bevel=0.002)
    m = M["metal_black"]
    b.box((-0.022, -0.06, -0.045), (0.022, 0.0, 0.045), m)        # adapter body
    b.cyl((0, -0.075, 0), 0.006, 0.02, m, seg=10)                  # stem
    b.box((-0.05, -0.085, -0.008), (0.05, -0.075, 0.008), m)       # yoke cross
    b.box((-0.05, -0.155, -0.008), (-0.042, -0.075, 0.008), m)     # yoke arms
    b.box((0.042, -0.155, -0.008), (0.05, -0.075, 0.008), m)
    b.done()

    h = Builder("track_spot_head", bevel=0.0)
    # head pivot at yoke ends (y = -0.145 in base space); can extends along -Y
    h.cyl((0, 0.03, 0), 0.038, -0.14, m, seg=24)                    # body
    for i in range(7):                                             # heat-sink rings
        h.cyl((0, 0.025 - i * 0.012, 0), 0.041, -0.004, m, seg=24)
    h.cyl((0, -0.112, 0), 0.034, -0.002, M["light_panel"], seg=24)  # emissive lens
    h.cyl((-0.043, 0, 0), 0.008, 0.086, m, axis="x", seg=10)       # trunnion
    ob = h.done()
    lib.shade_auto(ob, 50)
    save("track_spot")


# ----------------------------------------------------------------------------- shelving
GONDOLA_LEVELS = [0.12, 0.62, 1.02, 1.42]
GONDOLA_DEPTH = 0.44     # per side, from centre line
GONDOLA_H = 1.62


def _shelf_board(b, x0, x1, y, z_back, z_front, sign):
    """Wood board with black steel tray edge + clip-on price rail. sign=+1 faces +z."""
    za, zb = sorted((z_back, z_front))
    b.box((x0, y - 0.022, za), (x1, y, zb), M["wood_shelf"])
    zf = z_front
    # steel front lip and price data strip (39 mm)
    b.box((x0, y - 0.05, min(zf, zf + 0.012 * sign)), (x1, y + 0.012, max(zf, zf + 0.012 * sign)),
          M["metal_black"])
    rz0, rz1 = sorted((zf + 0.012 * sign, zf + 0.018 * sign))
    b.box((x0 + 0.002, y - 0.044, rz0), (x1 - 0.002, y - 0.006, rz1), M["price_rail"])
    # brackets under the board at both ends
    for xb in (x0 + 0.02, x1 - 0.03):
        b.box((xb, y - 0.11, za + 0.01), (xb + 0.01, y - 0.022, zb - 0.02), M["metal_black"])


def gondola_module(length=1.25):
    fresh()
    b = Builder("gondola_module", bevel=0.0015)
    k = M["metal_black"]
    hl = length / 2
    d = GONDOLA_DEPTH
    # base plinth + kick plates
    b.box((-hl, 0, -d + 0.02), (hl, 0.1, d - 0.02), k)
    # uprights (slotted, 50x30) at both ends
    for x in (-hl, hl - 0.05):
        b.box((x, 0, -0.025), (x + 0.05, GONDOLA_H, 0.025), k)
        for y in [0.2 + i * 0.05 for i in range(28)]:     # slot dashes (subtle relief)
            for zz in (-0.026, 0.024):
                b.box((x + 0.02, y, zz), (x + 0.03, y + 0.025, zz + 0.002), M["plastic_black"])
    # pegboard back panels (double, 20 mm apart) + top cap
    for zz in (-0.012, 0.01):
        b.box((-hl + 0.05, 0.1, zz), (hl - 0.05, GONDOLA_H - 0.01, zz + 0.002), M["pegboard"])
    b.box((-hl, GONDOLA_H - 0.02, -0.03), (hl, GONDOLA_H, 0.03), k)
    shelves = []
    for side, sign in (("a", 1), ("b", -1)):
        for i, y in enumerate(GONDOLA_LEVELS):
            if i == 0:
                # base deck sits on plinth
                zb, zf = sign * 0.025, sign * (d - 0.02)
                za, zz = sorted((zb, zf))
                b.box((-hl + 0.05, y - 0.02, za), (hl - 0.05, y, zz), M["wood_shelf"])
                rz0, rz1 = sorted((zf, zf + 0.006 * sign))
                b.box((-hl + 0.05, y - 0.06, rz0), (hl - 0.05, y - 0.02, rz1), M["price_rail"])
            else:
                _shelf_board(b, -hl + 0.05, hl - 0.05, y, sign * 0.03, sign * (d - 0.01), sign)
            top = GONDOLA_LEVELS[i + 1] - 0.05 if i + 1 < len(GONDOLA_LEVELS) else GONDOLA_H + 0.25
            shelves.append({
                "id": f"{side}{i}", "pos": [0.0, y, round(sign * (d / 2 + 0.01), 3)],
                "size": [round(length - 0.12, 3), round(d - 0.06, 3)],
                "clear": round(top - y, 3), "facing": [0, 0, sign],
            })
    b.done()
    save("gondola_module", shelves)


def gondola_endcap(width=1.0):
    """Single-sided end unit; back panel at z=0, shelves toward +z (0.4 deep)."""
    fresh()
    b = Builder("gondola_endcap", bevel=0.0015)
    k = M["metal_black"]
    hw = width / 2
    dd = 0.42
    b.box((-hw, 0, 0.0), (hw, 0.1, dd - 0.02), k)
    for x in (-hw, hw - 0.05):
        b.box((x, 0, 0), (x + 0.05, GONDOLA_H, 0.05), k)
    b.box((-hw + 0.05, 0.1, 0.0), (hw - 0.05, GONDOLA_H - 0.01, 0.02), M["pegboard"])
    b.box((-hw, GONDOLA_H - 0.02, 0), (hw, GONDOLA_H, 0.05), k)
    # header sign frame on top (Label3D goes on it in Godot)
    b.box((-hw, GONDOLA_H, 0.0), (hw, GONDOLA_H + 0.26, 0.03), M["sign_face"])
    b.box((-hw, GONDOLA_H + 0.26, -0.005), (hw, GONDOLA_H + 0.28, 0.035), k)
    shelves = []
    for i, y in enumerate(GONDOLA_LEVELS):
        if i == 0:
            b.box((-hw + 0.05, y - 0.02, 0.03), (hw - 0.05, y, dd - 0.02), M["wood_shelf"])
            b.box((-hw + 0.05, y - 0.06, dd - 0.02), (hw - 0.05, y - 0.02, dd - 0.014), M["price_rail"])
        else:
            _shelf_board(b, -hw + 0.05, hw - 0.05, y, 0.03, dd - 0.01, 1)
        top = GONDOLA_LEVELS[i + 1] - 0.05 if i + 1 < len(GONDOLA_LEVELS) else GONDOLA_H
        shelves.append({"id": f"e{i}", "pos": [0.0, y, round(dd / 2 + 0.01, 3)],
                        "size": [round(width - 0.12, 3), round(dd - 0.06, 3)],
                        "clear": round(top - y, 3), "facing": [0, 0, 1]})
    b.done()
    save("gondola_endcap", shelves)


def pegboard_wall(width=2.4, height=1.8):
    """Wall-mounted pegboard (back at z=0, face toward +z), bottom at y=0.75."""
    fresh()
    b = Builder("pegboard_wall", bevel=0.002)
    y0 = 0.75
    hw = width / 2
    b.box((-hw, y0, 0.03), (hw, y0 + height, 0.034), M["pegboard"])
    f = M["metal_black"]
    b.box((-hw - 0.03, y0 - 0.03, 0.0), (hw + 0.03, y0, 0.05), f)
    b.box((-hw - 0.03, y0 + height, 0.0), (hw + 0.03, y0 + height + 0.03, 0.05), f)
    b.box((-hw - 0.03, y0, 0.0), (-hw, y0 + height, 0.05), f)
    b.box((hw, y0, 0.0), (hw + 0.03, y0 + height, 0.05), f)
    # header sign strip
    b.box((-hw - 0.03, y0 + height + 0.03, 0.0), (hw + 0.03, y0 + height + 0.3, 0.04), M["sign_face"])
    b.done()
    hooks = []
    cols, rows = 7, 4
    for r in range(rows):
        for c in range(cols):
            hooks.append({"id": f"h{r}{c}", "pos": [round(-hw + 0.2 + c * (width - 0.4) / (cols - 1), 3),
                                                    round(y0 + height - 0.18 - r * 0.42, 3), 0.034],
                          "facing": [0, 0, 1]})
    with open(os.path.join(OUT, "pegboard_wall.hooks.json"), "w") as fh:
        json.dump({"hooks": hooks}, fh, indent=1)
    save("pegboard_wall")


def peg_hook():
    """Chrome double-prong peg hook with label holder; origin at board face, extends +z."""
    fresh()
    b = Builder("peg_hook")
    c = M["metal_chrome"]
    _rod(b, (0, 0, 0), (0, 0, 0.2), 0.0025, c)
    _rod(b, (0, 0.0, 0.2), (0, 0.02, 0.215), 0.0025, c)
    _rod(b, (0, 0.03, 0.0), (0, 0.03, 0.22), 0.002, c)          # label arm
    b.box((-0.025, 0.02, 0.22), (0.025, 0.05, 0.224), M["price_rail"])
    b.box((-0.012, -0.01, 0.0), (0.012, 0.05, 0.004), c)       # back plate
    b.done()
    save("peg_hook")


# ----------------------------------------------------------------------------- checkout
COUNTER_MAIN = ((11.4, 1.8), (12.1, 4.6))      # x0,z0 / x1,z1  (store coords of the original layout)
COUNTER_PIVOT = (11.75, 3.2)                   # furniture origin (centre of the run, on the floor)
COUNTER_H = 1.0


def checkout_counter():
    """Free-standing checkout counter. Modelled around COUNTER_MAIN, exported relative to
    COUNTER_PIVOT so the furniture system can place and rotate it; register.gd keeps its
    original coordinates via a Content node offset by the pivot."""
    fresh()
    px, pz = COUNTER_PIVOT
    (x0, z0), (x1, z1) = COUNTER_MAIN
    x0, x1, z0, z1 = x0 - px, x1 - px, z0 - pz, z1 - pz
    b = Builder("checkout_counter", bevel=0.003)
    top_t = 0.045
    b.box((x0 + 0.04, 0, z0 + 0.04), (x1 - 0.04, 0.1, z1 - 0.04), M["concrete_plinth"])
    b.box((x0 + 0.02, 0.1, z0 + 0.02), (x1 - 0.02, COUNTER_H - top_t, z1 - 0.02), M["metal_black"])
    # top with 40 mm overhang on the customer side and both ends
    b.box((x0 - 0.04, COUNTER_H - top_t, z0 - 0.03), (x1, COUNTER_H, z1 + 0.03), M["counter_top"])
    b.done()
    # vertical wood slats on the customer face and both end panels (70 mm slat / 12 mm gap)
    s = Builder("counter_slats", bevel=0.002)
    z = z0 + 0.03
    while z + 0.07 < z1 - 0.02:
        s.box((x0 - 0.012, 0.1, z), (x0 + 0.02, COUNTER_H - 0.045, z + 0.07), M["wood_slat"])
        z += 0.082
    for zf, sgn in ((z0, -1), (z1, 1)):
        x = x0 + 0.03
        while x + 0.07 < x1 - 0.02:
            za, zb = (zf - 0.012, zf + 0.02) if sgn < 0 else (zf - 0.02, zf + 0.012)
            s.box((x, 0.1, za), (x + 0.07, COUNTER_H - 0.045, zb), M["wood_slat"])
            x += 0.082
    s.done()
    # cashier side: open shelves under the run
    c = Builder("counter_shelves", bevel=0.002)
    for y in (0.35, 0.65):
        c.box((x0 + 0.05, y, z0 + 0.05), (x1 + 0.005, y + 0.025, z1 - 0.05), M["wood_shelf"])
    c.done()
    save("checkout_counter")


def pos_set():
    """POS: monitor, card terminal, scanner, receipt printer, cash drawer (separate nodes).
    Local coords; the screen faces -z (toward the cashier), Godot places the set."""
    fresh()
    k = M["plastic_black"]
    # 21.5" monitor on stand. Screen surface is its own node so Godot can put a UI on it.
    mon = Builder("pos_monitor", bevel=0.003)
    mon.box((-0.1, 0.0, -0.09), (0.1, 0.012, 0.09), k)                 # foot
    mon.box((-0.025, 0.012, 0.02), (0.025, 0.28, 0.045), k)            # neck
    mon.box((-0.255, 0.16, -0.008), (0.255, 0.475, 0.022), k)          # housing
    mon.done()
    sc = Builder("pos_screen")
    sc.quad([(0.24, 0.175, -0.009), (-0.24, 0.175, -0.009), (-0.24, 0.46, -0.009), (0.24, 0.46, -0.009)],
            M["screen_off"])
    ob = sc.done()
    # screen UVs: full 0..1 quad (overwrite world UVs)
    uv = ob.data.uv_layers.active.data
    for poly in ob.data.polygons:
        for li in poly.loop_indices:
            v = ob.data.vertices[ob.data.loops[li].vertex_index].co
            uv[li].uv = ((0.24 - v.x) / 0.48, (v.z - 0.175) / 0.285)
    # card terminal (on swivel)
    ct = Builder("pos_card_terminal", bevel=0.004)
    ct.box((-0.04, 0.0, -0.05), (0.04, 0.012, 0.05), k)
    ct.box((-0.038, 0.012, -0.085), (0.038, 0.04, 0.075), M["plastic_grey"])
    ct.box((-0.03, 0.04, -0.07), (0.03, 0.041, -0.02), M["screen_off"])
    for i in range(4):
        for j in range(3):
            ct.box((-0.025 + j * 0.018, 0.04, -0.005 + i * 0.017), (-0.012 + j * 0.018, 0.043, 0.007 + i * 0.017),
                   k)
    ct.done()
    # handheld barcode scanner in its stand
    bs = Builder("pos_scanner", bevel=0.003)
    bs.box((-0.045, 0.0, -0.045), (0.045, 0.02, 0.045), k)
    bs.box((-0.03, 0.02, -0.03), (0.03, 0.07, 0.02), k)
    bs.box((-0.022, 0.05, -0.05), (0.022, 0.16, -0.0), M["plastic_grey"])
    bs.box((-0.03, 0.15, -0.09), (0.03, 0.2, 0.0), M["plastic_grey"])
    bs.box((-0.022, 0.158, -0.092), (0.022, 0.192, -0.09), M["light_led_cool"])
    bs.done()
    # receipt printer
    rp = Builder("pos_printer", bevel=0.006)
    rp.box((-0.075, 0.0, -0.1), (0.075, 0.13, 0.1), M["plastic_black"])
    rp.box((-0.04, 0.13, -0.1), (0.04, 0.131, -0.09), M["plastic_white"])
    rp.done()
    # cash drawer (sits under the counter top, front face toward -z)
    cd = Builder("pos_cash_drawer", bevel=0.004)
    cd.box((-0.205, 0.0, -0.21), (0.205, 0.11, 0.21), M["plastic_black"])
    cd.box((-0.19, 0.02, -0.212), (0.19, 0.09, -0.21), M["metal_brushed"])
    cd.done()
    save("pos_set")


# ----------------------------------------------------------------------------- displays
def display_plinths():
    """Nested window-display plinths (wood + black base)."""
    fresh()
    b = Builder("display_plinths-col", bevel=0.004)
    for (x, z, w, d, h) in ((0.0, 0.0, 0.8, 0.6, 0.6), (0.75, 0.1, 0.6, 0.5, 0.4), (-0.6, 0.15, 0.5, 0.45, 0.25)):
        b.box((x - w / 2, 0.02, z - d / 2), (x + w / 2, h, z + d / 2), M["wood_slat"])
        b.box((x - w / 2 + 0.02, 0.0, z - d / 2 + 0.02), (x + w / 2 - 0.02, 0.02, z + d / 2 - 0.02),
              M["metal_black"])
    b.done()
    save("display_plinths", [
        {"id": "p0", "pos": [0.0, 0.6, 0.0], "size": [0.76, 0.56], "clear": 0.6, "facing": [0, 0, -1]},
        {"id": "p1", "pos": [0.75, 0.4, 0.1], "size": [0.56, 0.46], "clear": 0.6, "facing": [0, 0, -1]},
        {"id": "p2", "pos": [-0.6, 0.25, 0.15], "size": [0.46, 0.41], "clear": 0.6, "facing": [0, 0, -1]},
    ])


def aisle_sign():
    """Hanging aisle sign 1.4 x 0.32 m; origin at the board's top centre; cables up 0.9 m."""
    fresh()
    b = Builder("aisle_sign", bevel=0.003)
    b.box((-0.7, -0.32, -0.015), (0.7, 0.0, 0.015), M["sign_face"])
    b.box((-0.71, -0.33, -0.018), (0.71, -0.31, 0.018), M["wood_slat"])
    for x in (-0.6, 0.6):
        b.cyl((x, 0.0, 0), 0.0015, 0.9, M["metal_brushed"], seg=6)
        b.cyl((x, 0.0, 0), 0.006, 0.02, M["metal_black"], seg=10)
    b.done()
    save("aisle_sign")


def cat_tree():
    """Cat tree: carpeted base, sisal posts, condo, two platforms, top lounger (1.55 m)."""
    fresh()
    b = Builder("cat_tree-col", bevel=0.01)
    cp = M["carpet_cat"]
    b.box((-0.32, 0.0, -0.3), (0.32, 0.06, 0.3), cp)                   # base
    b.box((-0.3, 0.06, -0.28), (0.05, 0.4, 0.07), cp)                   # condo box
    b.box((-0.3, 0.4, -0.28), (0.05, 0.43, 0.07), cp)
    ob_b = b.done()
    p = Builder("cat_tree_posts")
    for (x, z, y0, y1) in ((0.2, 0.18, 0.06, 0.82), (-0.2, 0.18, 0.43, 1.18), (0.18, -0.15, 0.06, 1.45)):
        p.cyl((x, y0, z), 0.055, y1 - y0, M["sisal"], seg=20, cap=False)
    ob_p = p.done()
    # sisal UVs: wrap around (u = angle) and v = height so rope turns are horizontal
    me = ob_p.data
    uv = me.uv_layers.active.data
    for poly in me.polygons:
        for li in poly.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            # local centre unknown per post -> use atan2 around the nearest post centre
            centres = [(0.2, -0.18), (-0.2, -0.18), (0.18, 0.15)]   # Blender (x, y) of posts
            cx, cy = min(centres, key=lambda c: (co.x - c[0]) ** 2 + (co.y - c[1]) ** 2)
            ang = math.atan2(co.y - cy, co.x - cx)
            uv[li].uv = ((ang / (2 * math.pi) + 0.5) * 0.35 / 0.12, co.z / 0.12)
    pl = Builder("cat_tree_platforms", bevel=0.012)
    pl.box((0.0, 0.82, -0.05), (0.38, 0.86, 0.36), cp)
    pl.box((-0.4, 1.18, 0.0), (0.0, 1.22, 0.38), cp)
    pl.box((-0.05, 1.45, -0.35), (0.38, 1.49, 0.05), cp)
    pl.box((-0.05, 1.49, -0.35), (0.38, 1.56, -0.3), cp)                # lounger rim
    pl.box((-0.05, 1.49, 0.0), (0.38, 1.56, 0.05), cp)
    pl.box((-0.05, 1.49, -0.35), (0.0, 1.56, 0.05), cp)
    pl.box((0.33, 1.49, -0.35), (0.38, 1.56, 0.05), cp)
    pl.done()
    # condo entrance (dark inset)
    h = Builder("cat_tree_hole")
    h.box((-0.22, 0.12, 0.071), (-0.04, 0.32, 0.075), M["plastic_black"])
    h.done()
    save("cat_tree", [
        {"id": "t0", "pos": [0.19, 0.86, 0.15], "size": [0.3, 0.3], "clear": 0.3, "facing": [0, 0, 1]},
    ])


def pallet():
    """EUR pallet 1200 x 800 x 144 mm used as a bulk floor display (front = +z)."""
    import random
    random.seed(11)
    fresh()
    b = Builder("pallet-col", bevel=0.002)
    w = M["wood_pallet"]
    L, D, H = 1.2, 0.8, 0.144
    # bottom boards (along x)
    for z in (-D / 2, -0.05, D / 2 - 0.1):
        b.box((-L / 2, 0, z), (L / 2, 0.022, z + 0.1 if z != -0.05 else z + 0.145), w)
    # blocks
    for x in (-L / 2, -0.0725, L / 2 - 0.145):
        for z in (-D / 2, -0.05, D / 2 - 0.1):
            b.box((x, 0.022, z), (x + 0.145, 0.1, z + (0.145 if z == -0.05 else 0.1)), w)
    # stringer boards (along z)
    for x in (-L / 2, -0.0725, L / 2 - 0.145):
        b.box((x, 0.1, -D / 2), (x + 0.145, 0.122, D / 2), w)
    # top deck: 5 boards with small irregular gaps
    xs = [(-L / 2, -L / 2 + 0.145), (-0.36, -0.26), (-0.0725, 0.0725), (0.26, 0.36), (L / 2 - 0.145, L / 2)]
    for x0, x1 in xs:
        dz = random.uniform(-0.002, 0.002)
        b.box((x0, 0.122, -D / 2 + dz), (x1, H, D / 2 + dz), w)
    b.done(uv_scale=1.0)
    save("pallet", [{"id": "deck", "pos": [0.0, H, 0.0], "size": [L, D], "clear": 1.0, "facing": [0, 0, 1]}])


def _frustum(b, y0, y1, w0, d0, w1, d1, m, zc=0.0, bottom=True, top=True):
    """Tapered box (bottom w0 x d0 at y0, top w1 x d1 at y1), centred on x=0, z=zc."""
    lo = [(-w0 / 2, y0, zc - d0 / 2), (w0 / 2, y0, zc - d0 / 2), (w0 / 2, y0, zc + d0 / 2), (-w0 / 2, y0, zc + d0 / 2)]
    hi = [(-w1 / 2, y1, zc - d1 / 2), (w1 / 2, y1, zc - d1 / 2), (w1 / 2, y1, zc + d1 / 2), (-w1 / 2, y1, zc + d1 / 2)]
    for i in range(4):
        j = (i + 1) % 4
        b.quad([lo[i], hi[i], hi[j], lo[j]], m)
    if bottom:
        b.quad(lo, m)
    if top:
        b.quad(list(reversed(hi)), m)


def recycling_bin():
    """240 l wheelie bin for flattened cartons (front = +z, wheels and handle at the back)."""
    fresh()
    body = Builder("recycling_bin-col", bevel=0.006)
    m, lid, tyre = M["plastic_bin_blue"], M["plastic_bin_lid"], M["rubber_tyre"]
    H = 1.0
    # tapered body with a moulded rim band and vertical ribs
    _frustum(body, 0.05, H - 0.06, 0.50, 0.58, 0.58, 0.70, m, zc=0.0)
    _frustum(body, H - 0.06, H, 0.60, 0.72, 0.60, 0.72, m, zc=0.0, bottom=False)
    for x in (-0.18, 0.18):
        body.box((x - 0.012, 0.12, 0.29), (x + 0.012, H - 0.12, 0.33), m)
    # feet at the front, axle housing at the back
    body.box((-0.24, 0.0, 0.18), (0.24, 0.06, 0.26), m)
    body.box((-0.27, 0.04, -0.33), (0.27, 0.16, -0.25), m)
    # handle bar along the back top
    body.box((-0.25, H - 0.13, -0.39), (0.25, H - 0.09, -0.36), lid)
    for x in (-0.25, 0.22):
        body.box((x, H - 0.13, -0.37), (x + 0.03, H - 0.06, -0.33), lid)
    body.done(uv_scale=1.0)
    # lid (slightly domed via two steps, overhangs the rim)
    lb = Builder("recycling_bin_lid", bevel=0.008)
    lb.box((-0.31, H, -0.37), (0.31, H + 0.035, 0.38), lid)
    lb.box((-0.28, H + 0.035, -0.34), (0.28, H + 0.05, 0.35), lid)
    lb.box((-0.12, H - 0.04, 0.37), (0.12, H + 0.02, 0.4), lid)      # grip lip
    lb.done(uv_scale=1.0)
    wh = Builder("recycling_bin_wheels", bevel=0.0)
    for x in (-0.3, 0.3):
        wh.cyl((x if x > 0 else x - 0.06, 0.1, -0.29), 0.1, 0.06, tyre, axis="x", seg=20)
    wh.box((-0.3, 0.09, -0.3), (0.3, 0.11, -0.28), M["metal_brushed"])
    wh.done()
    save("recycling_bin")


BUILDERS = {
    "pallet": pallet, "recycling_bin": recycling_bin,
    "track_rail": track_rail, "track_spot": track_spot, "gondola_module": gondola_module,
    "gondola_endcap": gondola_endcap, "pegboard_wall": pegboard_wall, "peg_hook": peg_hook,
    "checkout_counter": checkout_counter, "pos_set": pos_set, "display_plinths": display_plinths,
    "aisle_sign": aisle_sign, "cat_tree": cat_tree,
}

if __name__ == "__main__":
    names = sys.argv[1:] or list(BUILDERS)
    for n in names:
        BUILDERS[n]()
