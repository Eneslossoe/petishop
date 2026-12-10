"""Process downloaded Poly Haven glTF models into game-ready .glb files.

    python3 tools/blender/process_polyhaven.py [name ...]

For every model in tools/polyhaven_manifest.json (or the names given):
  * import the cached glTF (tools/_cache/polyhaven/models/<name>/)
  * apply transforms, fix unit scale where the source is not in metres
  * move the pivot to the bottom-centre of the bounding box (easy placement)
  * modular kits (ducts, facades): every piece gets its own pivot and is kept
    as a named node inside one .glb (shared textures stored once)
  * export assets/models/polyhaven/<name>.glb (JPEG textures kept, tangents on)
Poly Haven assets are CC0.
"""
import json
import os
import sys

import bpy
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CACHE = os.path.join(ROOT, "tools", "_cache", "polyhaven", "models")
OUT = os.path.join(ROOT, "assets", "models", "polyhaven")

# Expected real-world height (m) for sources authored at a different unit scale.
HEIGHT_FIX = {"steel_frame_shelves_01": 2.14}
# Kits whose pieces are exported individually (name -> keep-filter or None for all).
KITS = {
    "modular_airduct_circular_01": None,
    "modular_urban_apartments_facade": None,
    "modular_street_seating": None,
    "modular_fire_escape": None,
    "modular_metal_gutter": None,
}
# Triangle budgets for dense scans used outdoors (mobile): collapse-decimated on import.
DECIMATE = {"shrub_04": 9000, "shrub_03": 8000, "concrete_road_barrier_02": 6000,
            "outdoor_table_chair_set_01": 6000, "street_lamp_02": 8000, "metal_trash_can": 5000,
            "exterior_aircon_unit": 6000, "modular_street_seating": 8000, "covered_car": 9000}


def decimate(objs, target):
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs)
    if tris <= target:
        return
    ratio = max(0.02, target / tris)
    for o in objs:
        mod = o.modifiers.new("dec", "DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier=mod.name)
    print("decimated", tris, "->", sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs))


def clean():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def mesh_objects():
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def world_bounds(objs):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    return lo, hi


def apply_all():
    bpy.ops.object.select_all(action="DESELECT")
    for o in bpy.context.scene.objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = mesh_objects()[0]
    # Parent-free: clear parents keeping transforms, then apply.
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o)


def scale_all(f):
    for o in mesh_objects():
        o.data.transform(__import__("mathutils").Matrix.Scale(f, 4))
        o.data.update()


def recentre(objs, origin):
    for o in objs:
        o.data.transform(__import__("mathutils").Matrix.Translation(-origin))
        o.location = (0, 0, 0)


def export(path, objs):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_tangents=True,
        export_image_format="AUTO",
        export_yup=True,
        export_apply=True,
    )


def process(name):
    clean()
    src = os.path.join(CACHE, name, f"{name}.gltf")
    bpy.ops.import_scene.gltf(filepath=src)
    apply_all()
    objs = mesh_objects()
    if name in DECIMATE:
        decimate(objs, DECIMATE[name])
    lo, hi = world_bounds(objs)
    if name in HEIGHT_FIX:
        f = HEIGHT_FIX[name] / (hi.z - lo.z)
        scale_all(f)
        bpy.context.view_layer.update()
        lo, hi = world_bounds(objs)
    report = {}
    if name in KITS:
        for o in objs:
            olo, ohi = world_bounds([o])
            origin = Vector(((olo.x + ohi.x) / 2, (olo.y + ohi.y) / 2, olo.z))
            recentre([o], origin)
            o.name = o.name.replace(".", "_")
            report[f"{name}/{o.name}"] = [round(v, 3) for v in (ohi - olo)]
        # One file per kit (pieces are named child nodes, each with its own
        # bottom-centre pivot) so the shared textures are stored only once.
        export(os.path.join(OUT, f"{name}.glb"), objs)
    else:
        origin = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
        recentre(objs, origin)
        export(os.path.join(OUT, f"{name}.glb"), objs)
        report[name] = [round(v, 3) for v in (hi - lo)]
    return report


def main():
    names = sys.argv[1:]
    if not names:
        names = list(json.load(open(os.path.join(ROOT, "tools", "polyhaven_manifest.json")))["models"].keys())
    sizes = {}
    for n in names:
        try:
            sizes.update(process(n))
            print("OK", n)
        except Exception as e:  # noqa: BLE001
            print("FAIL", n, e)
    # Dimensions (Blender X, Y, Z = Godot X, -Z, Y) for placement code.
    path = os.path.join(OUT, "sizes.json")
    old = json.load(open(path)) if os.path.exists(path) else {}
    old.update(sizes)
    json.dump(old, open(path, "w"), indent=1, sort_keys=True)


if __name__ == "__main__":
    main()
