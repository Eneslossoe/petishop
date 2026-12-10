"""Free third-party city models (Objaverse mirror of Sketchfab, CC-BY) -> game-ready .glb

    python3 tools/blender/process_city_models.py [name ...]

For every entry in CITY_MODELS: import the cached download
(tools/_cache/objaverse_city/<uid>/model.glb), drop unwanted parts (ground
patches etc.), merge per material, scale to a real-world size, put the pivot at
the bottom centre, decimate to a mobile budget and export
assets/models/city/props/<name>.glb. Credits: assets/models/city/SOURCES.md.
"""
import os
import re
import sys

import bpy
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CACHE = os.path.join(ROOT, "tools", "_cache", "objaverse_city")
OUT = os.path.join(ROOT, "assets", "models", "city", "props")

CITY_MODELS = {
    "park_tree": dict(
        uid="f91d3c3c527d47fdb217c291e4c7df4b", title="Tree For Games", author="dangry",
        author_url="https://sketchfab.com/dangry", licence="CC-BY-4.0",
        height=9.0, tris=16000, keep_full=r"twig", foliage=r"twig"),
    "suv_parked": dict(
        uid="e2a25f0ddf884e1e933d09eeaa16c8f9", title="Car", author="BryanSanchinolo",
        author_url="https://sketchfab.com/BryanSanchinolo",
        licence="CC-BY-4.0", length=4.8, tris=16000, forward="-y"),
}


def clean():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def meshes():
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def bounds(objs):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    return lo, hi


def flatten():
    """Apply every transform into mesh data, drop parents/empties."""
    bpy.context.view_layer.update()
    world = {o.name: o.matrix_world.copy() for o in meshes()}
    for o in meshes():
        o.parent = None
    for o in meshes():
        o.data = o.data.copy()
        o.data.transform(world[o.name])
        o.matrix_world = Matrix()
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o)
    bpy.context.view_layer.update()


def merge_by_material():
    """Hundreds of leaf cards -> one object per material (few draw calls)."""
    groups = {}
    for o in meshes():
        key = o.data.materials[0].name if o.data.materials and o.data.materials[0] else "none"
        groups.setdefault(key, []).append(o)
    out = []
    for key, objs in groups.items():
        if len(objs) > 1:
            bpy.ops.object.select_all(action="DESELECT")
            for o in objs:
                o.select_set(True)
            bpy.context.view_layer.objects.active = objs[0]
            bpy.ops.object.join()
        ob = bpy.context.view_layer.objects.active if len(objs) > 1 else objs[0]
        ob.name = re.sub(r"[^A-Za-z0-9_]", "_", key)
        out.append(ob)
    return out


def decimate(objs, target, keep_full=None):
    work = [o for o in objs if not (keep_full and any(re.search(keep_full, m.name) for m in o.data.materials if m))]
    fixed = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs if o not in work)
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in work)
    budget = max(target - fixed, target * 0.3)
    if tris <= budget:
        return
    for o in work:
        mod = o.modifiers.new("dec", "DECIMATE")
        mod.ratio = max(0.03, budget / tris)
        mod.use_collapse_triangulate = True
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier=mod.name)


def alpha_clip(m):
    """Leaf cards: route the texture alpha through a 0.5 threshold so the glTF
    exporter writes alphaMode MASK (Godot: alpha scissor), double-sided."""
    m.use_backface_culling = False
    nt = m.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    tex = next((n for n in nt.nodes if n.type == "TEX_IMAGE"), None)
    if bsdf is None or tex is None:
        return
    for l in list(bsdf.inputs["Alpha"].links):
        nt.links.remove(l)
    gt = nt.nodes.new("ShaderNodeMath")
    gt.operation = "GREATER_THAN"
    gt.inputs[1].default_value = 0.5
    nt.links.new(tex.outputs["Alpha"], gt.inputs[0])
    nt.links.new(gt.outputs[0], bsdf.inputs["Alpha"])


def process(name, spec):
    clean()
    src = os.path.join(CACHE, spec["uid"], "model.glb")
    bpy.ops.import_scene.gltf(filepath=src)
    flatten()
    if spec.get("drop_mats"):
        for o in list(meshes()):
            if any(m and re.search(spec["drop_mats"], m.name) for m in o.data.materials):
                bpy.data.objects.remove(o)
    objs = merge_by_material()
    lo, hi = bounds(objs)
    size = hi - lo
    if "height" in spec:
        f = spec["height"] / size.z
    else:
        f = spec["length"] / max(size.x, size.y)
    centre = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
    rot = Matrix()
    if spec.get("forward") == "-y":
        rot = Matrix.Rotation(0.0, 4, "Z")
    for o in objs:
        o.data.transform(rot @ Matrix.Scale(f, 4) @ Matrix.Translation(-centre))
        o.data.update()
    decimate(objs, spec["tris"], spec.get("keep_full"))
    for o in objs:
        for m in o.data.materials:
            if m and spec.get("foliage") and re.search(spec["foliage"], m.name):
                alpha_clip(m)
    os.makedirs(OUT, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, f"{name}.glb"), export_format="GLB",
                              use_selection=True, export_tangents=True, export_yup=True,
                              export_apply=True, export_image_format="AUTO")
    lo, hi = bounds(objs)
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs)
    print(f"OK {name}: size {tuple(round(v, 2) for v in hi - lo)} tris {tris}")


def write_sources():
    lines = ["# City models: sources and licences", "",
             "Free models from the Objaverse dataset (a mirror of Sketchfab's",
             "Creative-Commons models), used under their licences. Changes: merged per",
             "material, rescaled to real-world size, ground patches removed, decimated",
             "for mobile. Everything else in the city is CC0 (Poly Haven) or built for",
             "this project.", ""]
    for name, s in CITY_MODELS.items():
        lines.append(f"- **{name}.glb**: \"{s['title']}\" by [{s['author']}]({s['author_url']}), "
                     f"{s['licence']}, https://sketchfab.com/3d-models/{s['uid']}")
    open(os.path.join(os.path.dirname(OUT), "SOURCES.md"), "w").write("\n".join(lines) + "\n")


def main():
    names = sys.argv[1:] or list(CITY_MODELS)
    for n in names:
        process(n, CITY_MODELS[n])
    write_sources()


if __name__ == "__main__":
    main()
