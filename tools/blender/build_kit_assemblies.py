"""Assemble Poly Haven modular kits into placed set pieces (absolute store coords).

    python3 tools/blender/build_kit_assemblies.py

* ceiling_ducts.glb   - two round duct runs + hangers under the roof trusses
* street_facade.glb   - 4-storey apartment frontage across the street (faces +z)
Linked duplicates share mesh data, so the glTF stores every kit piece once.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

import lib  # noqa: E402

CACHE = os.path.join(lib.ROOT, "tools", "_cache", "polyhaven", "models")
OUT = os.path.join(lib.ROOT, "assets", "models", "store")


def import_kit(name):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(CACHE, name, f"{name}.gltf"))
    objs = [o for o in bpy.data.objects if o not in before]
    for o in objs:
        o.hide_render = True
    return {o.name: o for o in objs if o.type == "MESH"}


def bounds(o):
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


def place(src, loc, rot_z=0.0, coll=None, anchor=None):
    """Linked duplicate of src so that src's `anchor` (world point) lands on loc."""
    d = src.copy()          # shares mesh data
    (coll or bpy.context.scene.collection).objects.link(d)
    d.hide_render = False
    a = anchor if anchor is not None else bounds(src)[0]
    off = src.matrix_world.translation - a
    d.rotation_euler = (src.rotation_euler.x, src.rotation_euler.y, src.rotation_euler.z + rot_z)
    rot = d.rotation_euler.to_matrix() @ src.rotation_euler.to_matrix().inverted()
    d.location = loc + rot @ off
    return d


# ----------------------------------------------------------------------------- ducts
def build_ducts():
    lib.reset()
    kit = import_kit("modular_airduct_circular_01")
    out = bpy.data.collections.new("ducts")
    bpy.context.scene.collection.children.link(out)
    tri = kit["modular_airduct_circular_triple"]
    brace = kit["modular_airduct_circular_brace"]
    bend = kit["modular_airduct_circular_bend_quater"]
    fan = kit["modular_airduct_circular_fan"]
    tlo, thi = bounds(tri)
    seg = thi.y - tlo.y
    blo, bhi = bounds(brace)
    placed = []
    for gx in (3.0, 13.0):
        duct_bottom = 3.56
        gz = 0.6
        while gz + seg < 11.4:
            # Godot (x, y, z) -> Blender (x, -z, y); runs along -Y in Blender
            loc = Vector((gx - (thi.x - tlo.x) / 2, -(gz + seg), duct_bottom))
            placed.append(place(tri, loc, coll=out))
            # hanger strap at each joint
            bl = Vector((gx - (bhi.x - blo.x) / 2, -gz - (bhi.y - blo.y) / 2, duct_bottom - 0.02))
            placed.append(place(brace, bl, coll=out))
            gz += seg
        # ceiling fan diffuser at the end of each run (faces down via rotation)
        f = place(fan, Vector((gx - 0.27, -(gz + 0.15), duct_bottom - 0.08)), coll=out)
        placed.append(f)
    # remove kit sources, export placed copies only
    for o in kit.values():
        bpy.data.objects.remove(o)
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o)
    lib.export_glb(os.path.join(OUT, "ceiling_ducts.glb"), placed)


# ----------------------------------------------------------------------------- facade
def kit_groups(kit, prefix):
    """wall module -> inserts (windows/doors) that sit inside it in the showcase."""
    groups = {}
    walls = {n: o for n, o in kit.items() if n.startswith(prefix)}
    inserts = [o for n, o in kit.items() if n.startswith(("window_", "door_"))]
    for n, w in walls.items():
        lo, hi = bounds(w)
        inner = []
        for o in inserts:
            olo, ohi = bounds(o)
            c = (olo + ohi) / 2
            if lo.x - 0.01 <= c.x <= hi.x + 0.01 and lo.z - 0.01 <= c.z <= hi.z + 0.01 and abs(c.y - lo.y) < 1.0:
                inner.append(o)
        groups[n] = (w, inner)
    return groups


def build_facade():
    lib.reset()
    random.seed(4)
    kit = import_kit("modular_urban_apartments_facade")
    groups = kit_groups(kit, "wall_")
    flat = [n for n in groups if "standard" in n or "centered" in n or "offset" in n or "window" in n]
    door_walls = [n for n in groups if n.startswith("wall_door") and "angled" not in n and groups[n][1]]
    win_walls = [n for n in groups if n.startswith("wall_window") and "angled" not in n and groups[n][1]]
    plain = [n for n in groups if n.startswith("wall_standard_standard")]
    print("door walls", door_walls)
    print("window walls", win_walls)
    out = bpy.data.collections.new("facade")
    bpy.context.scene.collection.children.link(out)
    placed = []
    # Facade line (Godot): z = -19.2, faces +z => Blender y = +19.2, front faces -Y (as source)
    fy = 19.2
    x0, modules = -14.0, 15
    storeys = 4
    # choose one window style per building section for coherence
    sections = [(0, 5), (5, 10), (10, 15)]
    for (a, b) in sections:
        style = random.choice(win_walls)
        ground = random.choice(door_walls)
        for m in range(a, b):
            for s in range(storeys):
                name = (ground if (m - a) % 2 == 0 else random.choice(win_walls)) if s == 0 else style
                w, inner = groups[name]
                lo, hi = bounds(w)
                anchor = Vector((lo.x, lo.y, lo.z))
                target = Vector((x0 + m * 3.0, fy, s * 3.0))
                placed.append(place(w, target, coll=out, anchor=anchor))
                for o in inner:
                    placed.append(place(o, target, coll=out, anchor=anchor))
    # trims: cornice between storeys + crown on top, base at the bottom
    def trim(prefix, z):
        cands = [n for n in kit if n.startswith(prefix) and "standard_standard" in n]
        if not cands:
            return
        t = kit[cands[0]]
        lo, hi = bounds(t)
        for m in range(modules):
            placed.append(place(t, Vector((x0 + m * 3.0, fy - (hi.y - lo.y) + 0.0, z)), coll=out,
                                anchor=Vector((lo.x, hi.y, lo.z))))
    trim("cornice_", 3.0 - 0.1)
    trim("crown_", storeys * 3.0)
    trim("base_", -0.05)
    # back fill: solid wall behind the facade so windows never show sky
    bf = lib.box_obj("facade_backfill", (x0, -2.0, -19.6), (x0 + modules * 3.0, storeys * 3.0 + 0.6, -19.5),
                     lib.mat("ceiling_dark"), coll=out)
    placed.append(bf)
    for o in kit.values():
        bpy.data.objects.remove(o)
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o)
    lib.export_glb(os.path.join(OUT, "street_facade.glb"), placed)


if __name__ == "__main__":
    build_ducts()
    build_facade()
