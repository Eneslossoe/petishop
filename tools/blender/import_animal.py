"""Normalise a downloaded animal model for the game.

    ANIMAL_SPEC='<species json>' python3 -I tools/blender/import_animal.py <source.glb|.gltf> <out.glb>

Called by tools/sketchfab_fetch.py. The model is turned to face -Y (it faces +Z in Godot),
scaled so its longest horizontal dimension is the species' real size, stood on the
ground, given at most 1024 px textures and a triangle budget, and its animation clips
are renamed to the game's names (idle, walk, run, eat, sleep, sit, play, fly, swim) by
keyword, every clip on its own NLA track. PREVIEW=<png> renders a QA shot.
"""
import json
import math
import os
import re
import sys

import bpy
from mathutils import Matrix, Vector

CANON = [
    ("idle", ["idle", "stand", "breath", "wait", "rest_pose", "look"]),
    ("walk", ["walk", "crawl", "slither", "move", "locomotion"]),
    ("run", ["run", "gallop", "trot", "sprint", "dash"]),
    ("eat", ["eat", "drink", "peck", "graze", "feed", "chew", "bite"]),
    ("sleep", ["sleep", "lie", "lay", "lying", "rest", "dead"]),
    ("sit", ["sit"]),
    ("play", ["play", "jump", "attack", "pounce", "hop", "bark", "meow", "roar", "hiss", "tongue"]),
    ("fly", ["fly", "flap", "flight", "glide", "hover"]),
    ("swim", ["swim"]),
]
TRI_BUDGET = int(os.environ.get("TRI_BUDGET", "40000"))
TEX_MAX = int(os.environ.get("TEX_MAX", "1024"))


def canonical(name):
    n = re.sub(r"[^a-z]", " ", name.lower())
    for canon, keys in CANON:
        if any(k in n for k in keys):
            return canon
    return None


def world_bbox(objs):
    dg = bpy.context.evaluated_depsgraph_get()
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        if o.type != "MESH":
            continue
        ev = o.evaluated_get(dg)
        me = ev.to_mesh()
        mw = ev.matrix_world
        for v in me.vertices:
            p = mw @ v.co
            lo = Vector(map(min, lo, p))
            hi = Vector(map(max, hi, p))
        ev.to_mesh_clear()
    return lo, hi


def find_head(arms):
    keys = ["head", "neck", "jaw", "skull", "eye", "beak", "mouth", "nose"]
    for k in keys:
        for a in arms:
            for b in a.data.bones:
                if k in b.name.lower() and "tail" not in b.name.lower():
                    return a.matrix_world @ b.head_local
    return None


def main():
    src, dst = sys.argv[1], sys.argv[2]
    spec = json.loads(os.environ["ANIMAL_SPEC"])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    before = set(bpy.data.objects)
    if src.endswith(".gltf") or src.endswith(".glb"):
        bpy.ops.import_scene.gltf(filepath=src)
    # the importer also makes an unlinked "Icosphere" used as the bones' display shape
    shapes = {pb.custom_shape for o in bpy.data.objects if o.type == "ARMATURE" for pb in o.pose.bones if pb.custom_shape}
    objs = [o for o in bpy.data.objects if o not in before and o not in shapes and o.users_collection]
    for o in list(bpy.data.objects):
        if o not in objs:
            bpy.data.objects.remove(o)
    for o in [o for o in objs if o.type in ("CAMERA", "LIGHT")]:
        objs.remove(o)
        bpy.data.objects.remove(o)
    meshes = [o for o in objs if o.type == "MESH"]
    arms = [o for o in objs if o.type == "ARMATURE"]
    if not meshes:
        raise SystemExit("no mesh in the model")
    roots = [o for o in objs if o.parent is None]

    # ---------------------------------------------------------------- clips
    renamed = {}
    used = set()
    for o in objs:
        ad = o.animation_data
        if not ad:
            continue
        tracks = [(t.name, [s.action for s in t.strips if s.action]) for t in ad.nla_tracks]
        if ad.action and not any(ad.action in acts for _, acts in tracks):
            tracks.append((ad.action.name, [ad.action]))
        ad.action = None
        for t in list(ad.nla_tracks):
            ad.nla_tracks.remove(t)
        for name, acts in tracks:
            if not acts:
                continue
            act = acts[0]
            if act.name not in renamed:
                c = canonical(name) or canonical(act.name) or re.sub(r"[^a-z0-9_]", "_", name.lower())[:24]
                base, i = c, 2
                while c in used:
                    c = f"{base}_{i}"
                    i += 1
                used.add(c)
                renamed[act.name] = c
            new = renamed[act.name]
            tr = ad.nla_tracks.new()
            tr.name = new
            st = tr.strips.new(new, int(act.frame_range[0]), act)
            st.name = new
            tr.mute = True
    for a in bpy.data.actions:
        if a.name in renamed:
            a.name = renamed[a.name]
    if "idle" not in used and used:
        # the first looping-looking clip doubles as idle
        first = sorted(used)[0]
        for o in objs:
            ad = o.animation_data
            if ad:
                for t in ad.nla_tracks:
                    if t.name == first:
                        t.name = "idle"
                        for s in t.strips:
                            s.name = "idle"
                            s.action.name = "idle"
        used.discard(first)
        used.add("idle")

    # ---------------------------------------------------------------- orient + scale
    bpy.context.view_layer.update()
    lo, hi = world_bbox(meshes)
    centre = (lo + hi) * 0.5
    ext = hi - lo
    head = find_head(arms)
    if head is not None:
        d = head - centre
        fwd = Vector((d.x, 0, 0)) if abs(d.x) * (ext.y / max(ext.x, 1e-6)) > abs(d.y) and ext.x > ext.y else Vector((0, d.y, 0))
        fwd = fwd.normalized() if fwd.length > 1e-9 else Vector((0, -1, 0))
    else:
        fwd = Vector((0, -1, 0))          # glTF +Z forward
    if abs(fwd.x) > 0.5:
        rot = Matrix.Rotation(math.copysign(math.pi / 2, -fwd.x), 4, "Z")
    elif fwd.y > 0:
        rot = Matrix.Rotation(math.pi, 4, "Z")
    else:
        rot = Matrix()
    horiz = max(ext.x, ext.y)
    s = spec["size"] / max(horiz, 1e-6)
    M = rot @ Matrix.Scale(s, 4) @ Matrix.Translation(-Vector((centre.x, centre.y, lo.z)))
    for r in roots:
        r.matrix_world = M @ r.matrix_world
    bpy.context.view_layer.update()
    lo2, hi2 = world_bbox(meshes)
    print(f"oriented: forward was {tuple(round(v, 2) for v in fwd)}, scale {s:.4f}, size {tuple(round(v, 3) for v in (hi2 - lo2))}")

    # ---------------------------------------------------------------- budget
    tris = 0
    for o in meshes:
        o.data.calc_loop_triangles()
        tris += len(o.data.loop_triangles)
    if tris > TRI_BUDGET:
        ratio = TRI_BUDGET / tris
        for o in meshes:
            if o.data.shape_keys:
                continue
            m = o.modifiers.new("decimate", "DECIMATE")
            m.ratio = ratio
            # keep it before the armature so the skin still deforms the result
            while o.modifiers.find("decimate") > 0:
                bpy.context.view_layer.objects.active = o
                bpy.ops.object.modifier_move_up(modifier="decimate")
        print(f"decimating {tris} -> ~{TRI_BUDGET} triangles")
    for img in bpy.data.images:
        if img.size[0] > TEX_MAX or img.size[1] > TEX_MAX:
            w, h = img.size
            k = TEX_MAX / max(w, h)
            img.scale(max(1, int(w * k)), max(1, int(h * k)))
            img.pack()

    # ---------------------------------------------------------------- export
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=dst, export_format="GLB", use_selection=True,
        export_image_format="WEBP", export_image_quality=85,
        export_animations=True, export_animation_mode="NLA_TRACKS",
        export_force_sampling=True, export_optimize_animation_size=True,
        export_skins=True, export_morph=True, export_yup=True, export_apply=True)
    print(f"wrote {dst} ({os.path.getsize(dst) / 1e6:.1f} MB), clips: {sorted(used)}")
    png = os.environ.get("PREVIEW")
    if png:
        preview(meshes, png)


def preview(meshes, png):
    lo, hi = world_bbox(meshes)
    c = (lo + hi) * 0.5
    size = max(hi - lo)
    sc = bpy.context.scene
    cam = bpy.data.objects.new("qa_cam", bpy.data.cameras.new("qa_cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.location = c + Vector((size * 1.3, -size * 1.5, size * 0.7))
    cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam.data.clip_start = size * 0.01
    sun = bpy.data.objects.new("qa_sun", bpy.data.lights.new("qa_sun", "SUN"))
    sc.collection.objects.link(sun)
    sun.rotation_euler = (0.9, 0.2, 0.6)
    sun.data.energy = 3.5
    w = bpy.data.worlds.new("qa_w")
    sc.world = w
    w.color = (0.25, 0.27, 0.3)
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 24
    sc.render.resolution_x, sc.render.resolution_y = 640, 480
    sc.render.filepath = png
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()
