"""Normalise a downloaded animal model for the game.

    ANIMAL_SPEC='<species json>' python3 -I tools/blender/import_animal.py <source.glb|.gltf> <out.glb>

Called by tools/sketchfab_fetch.py. The model is turned to face -Y (it faces +Z in Godot),
scaled so its longest horizontal dimension is the species' real size, stood on the
ground, given at most 1024 px textures and a triangle budget, and its animation clips
are renamed to the game's names (idle, walk, run, eat, sleep, sit, play, fly, swim) by
keyword, every clip on its own NLA track. PREVIEW=<png> renders a QA shot.

Per-model fixes come from the pick (tools/animal_picks.json) merged into the spec:
  drop   regexes of mesh names to delete (a display stand, a branch the model sits on)
  yaw    extra turn in degrees when a static model does not face glTF +Z
  tris   triangle budget for this model;  thin {mesh regex: keep fraction} drops fur cards
A model without a skeleton gets a small automatic one (head / body / tail or a fish
spine, weighted by position along the body) and procedural idle / look / eat / swim clips.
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
    keys = ["head", "neck", "jaw", "skull", "face", "eye", "beak", "mouth", "nose"]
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
    for o in [o for o in objs if o.type == "MESH" and any(re.search(r, o.name, re.I) for r in spec.get("drop", []))]:
        objs.remove(o)
        bpy.data.objects.remove(o)
    meshes = [o for o in objs if o.type == "MESH"]
    arms = [o for o in objs if o.type == "ARMATURE"]
    for o in meshes:
        for r, keep in spec.get("thin", {}).items():
            if re.search(r, o.name, re.I):
                thin_cards(o, keep)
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
    if spec.get("face"):
        # explicit: the source's head points along this axis (Blender coords)
        rot = Matrix.Rotation(math.radians({"-y": 0, "+y": 180, "+x": -90, "-x": 90}[spec["face"]]), 4, "Z")
    if spec.get("yaw"):
        rot = Matrix.Rotation(math.radians(spec["yaw"]), 4, "Z") @ rot
    if spec.get("pitch"):
        rot = Matrix.Rotation(math.radians(spec["pitch"]), 4, "X") @ rot
    ext_r = rot.to_3x3() @ ext
    horiz = max(abs(ext_r.x), abs(ext_r.y)) if not spec.get("fit_height") else abs(ext_r.z)
    s = spec["size"] / max(horiz, 1e-6)
    M = rot @ Matrix.Scale(s, 4) @ Matrix.Translation(-Vector((centre.x, centre.y, lo.z)))
    for r in roots:
        r.matrix_world = M @ r.matrix_world
    bpy.context.view_layer.update()
    lo2, hi2 = world_bbox(meshes)
    print(f"oriented: forward was {tuple(round(v, 2) for v in fwd)}, scale {s:.4f}, size {tuple(round(v, 3) for v in (hi2 - lo2))}")

    # ---------------------------------------------------------------- static models: automatic rig
    if arms and not used:
        # a skeleton without a single clip is no use: drop it (rest pose) and rig like a static model
        for o in meshes:
            mw = o.matrix_world.copy()
            o.parent = None
            o.matrix_world = mw
            for m in [m for m in o.modifiers if m.type == "ARMATURE"]:
                o.modifiers.remove(m)
            o.vertex_groups.clear()
        for a in arms:
            objs.remove(a)
            bpy.data.objects.remove(a)
        arms = []
        print("skeleton had no clips: replaced by an automatic rig")
    if not arms:
        rig = autorig(spec, meshes)
        if rig is not None:
            objs.append(rig.obj)
            used = set(rig.clips)

    # ---------------------------------------------------------------- budget
    budget = int(spec.get("tris", TRI_BUDGET))
    tris = 0
    for o in meshes:
        o.data.calc_loop_triangles()
        tris += len(o.data.loop_triangles)
    if tris > budget:
        ratio = budget / tris
        for o in meshes:
            if o.data.shape_keys:
                continue
            m = o.modifiers.new("decimate", "DECIMATE")
            m.ratio = ratio
            # keep it before the armature so the skin still deforms the result
            while o.modifiers.find("decimate") > 0:
                bpy.context.view_layer.objects.active = o
                bpy.ops.object.modifier_move_up(modifier="decimate")
        print(f"decimating {tris} -> ~{budget} triangles")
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


def thin_cards(o, keep):
    """Fur / feather cards: keep a random fraction of the loose parts (decimating cards ruins them)."""
    import bmesh
    import random
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.verts.ensure_lookup_table()
    seen, parts = set(), []
    for v in bm.verts:
        if v.index in seen:
            continue
        stack, part = [v], []
        seen.add(v.index)
        while stack:
            x = stack.pop()
            part.append(x)
            for e in x.link_edges:
                y = e.other_vert(x)
                if y.index not in seen:
                    seen.add(y.index)
                    stack.append(y)
        parts.append(part)
    rnd = random.Random(7)
    dead = [v for part in parts if rnd.random() > keep for v in part]
    bmesh.ops.delete(bm, geom=dead, context="VERTS")
    bm.to_mesh(o.data)
    bm.free()
    print(f"thinned {o.name}: kept ~{keep:.0%} of {len(parts)} cards")


def _smooth(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


def autorig(spec, meshes):
    """Skeleton for a static model (it faces -Y, stands on z=0) + procedural clips."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import animal_rig as R
    lo, hi = world_bbox(meshes)
    L, H = hi.y - lo.y, hi.z - lo.z
    cx = (lo.x + hi.x) * 0.5
    kind = spec.get("rig") or {"swim": "fish", "perch": "bird"}.get(spec.get("behaviour", ""), "quad")
    pts = [(o, i, o.matrix_world @ v.co) for o in meshes for i, v in enumerate(o.data.vertices)]

    def slab_z(f, w=0.06):
        """Mean height of the vertices in a slab across the body at fraction f from the front."""
        ys = lo.y + f * L
        zs = [p.z for _, _, p in pts if abs(p.y - ys) < w * L]
        return sum(zs) / len(zs) if zs else lo.z + H * 0.5

    def slab_y(h, w=0.06):
        zs = lo.z + h * H
        ys = [p.y for _, _, p in pts if abs(p.z - zs) < w * H]
        return sum(ys) / len(ys) if ys else (lo.y + hi.y) * 0.5

    rig = R.Rig(spec["id"])
    up = Vector((0, 0, max(L, H) * 0.12))
    weights = {}                          # bone -> fn(p) -> weight before normalising
    if kind == "fish":
        piv = [0.0, 0.34, 0.56, 0.76, 1.0]
        P = [Vector((cx, lo.y + f * L, slab_z(min(f, 0.97)))) for f in piv]
        rig.bone("body", P[0], P[1])
        rig.bone("tail1", P[1], P[2], "body")
        rig.bone("tail2", P[2], P[3], "tail1")
        rig.bone("tail3", P[3], P[4], "tail2")
        bl = 0.09
        c = [lambda f, k=k: _smooth((f - piv[k]) / bl + 0.5) for k in (1, 2, 3)]
        weights = {
            "body": lambda f: 1 - c[0](f), "tail1": lambda f: c[0](f) - c[1](f),
            "tail2": lambda f: c[1](f) - c[2](f), "tail3": lambda f: c[2](f)}
        frac = lambda p: (p.y - lo.y) / L
    elif kind == "bird":
        neck = spec.get("neck", 0.66)
        yn = slab_y(neck)
        rig.bone("body", Vector((cx, yn, lo.z)), Vector((cx, yn, lo.z + neck * H)))
        rig.bone("head", Vector((cx, yn, lo.z + neck * H)), Vector((cx, yn, hi.z)), "body")
        bl = 0.1
        weights = {"head": lambda f: _smooth((f - neck) / bl + 0.5), "body": lambda f: 1 - _smooth((f - neck) / bl + 0.5)}
        frac = lambda p: (p.z - lo.z) / H
    else:
        neck = spec.get("neck", 0.3)
        zn = slab_z(neck)
        rig.bone("body", Vector((cx, lo.y + neck * L, zn)), Vector((cx, lo.y + 0.75 * L, zn)))
        rig.bone("head", Vector((cx, lo.y + neck * L, zn)), Vector((cx, lo.y, zn)), "body")
        bl = 0.12
        weights = {"head": lambda f: 1 - _smooth((f - neck) / bl + 0.5), "body": lambda f: _smooth((f - neck) / bl + 0.5)}
        frac = lambda p: (p.y - lo.y) / L
    rig.finish()
    for o in meshes:
        groups = {b: o.vertex_groups.new(name=b) for b in weights}
        for oo, i, p in pts:
            if oo is not o:
                continue
            f = frac(p)
            ws = {b: max(0.0, fn(f)) for b, fn in weights.items()}
            s = sum(ws.values()) or 1.0
            for b, w in ws.items():
                if w / s > 0.003:
                    groups[b].add([i], w / s, "REPLACE")
        mw = o.matrix_world.copy()
        o.parent = rig.obj
        o.matrix_world = mw
        mod = o.modifiers.new("Armature", "ARMATURE")
        mod.object = rig.obj
    E = R.eul
    if kind == "fish":
        def swim(ph, amp=1.0):
            return {"body": E(z=2.5 * amp * R.wave(ph, 1, 0.25)), "tail1": E(z=7 * amp * R.wave(ph, 1, 0.08)),
                    "tail2": E(z=11 * amp * R.wave(ph, 1, -0.07)), "tail3": E(z=16 * amp * R.wave(ph, 1, -0.2))}
        clips = {"swim": (lambda ph: swim(ph), 0.9, True), "idle": (lambda ph: swim(ph, 0.45), 1.8, True)}
    else:
        def breathe(ph):
            return 0.6 * R.wave(ph, 2)

        def look(ph):
            yaw = 32 * (R.pulse(ph, 0.25, 0.22) - R.pulse(ph, 0.68, 0.2))
            tilt = 9 * R.pulse(ph, 0.45, 0.12) if kind == "bird" else 0.0
            return {"body": E(x=breathe(ph)), "head": E(z=yaw, y=tilt)}

        def idle(ph):
            return {"body": E(x=breathe(ph)), "head": E(z=6 * R.wave(ph), x=2 * R.wave(ph, 2, 0.3))}

        def eat(ph):
            dip = 30 * (R.pulse(ph, 0.3, 0.18) + R.pulse(ph, 0.72, 0.18))
            if kind != "bird":
                dip *= 0.6
            return {"body": E(x=breathe(ph)), "head": E(x=dip if kind == "bird" else dip)}
        clips = {"idle": (idle, 4.0, True), "look": (look, 5.0, True), "eat": (eat, 2.5, True)}
    R.bake(rig, clips)
    rig.clips = list(clips)
    print(f"auto-rigged as {kind}: bones {list(weights)}, clips {rig.clips}")
    return rig


def preview(meshes, png):
    lo, hi = world_bbox(meshes)
    c = (lo + hi) * 0.5
    size = max(hi - lo)
    sc = bpy.context.scene
    cam = bpy.data.objects.new("qa_cam", bpy.data.cameras.new("qa_cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    # 3/4 view from the animal's left: a correctly turned model faces screen-left
    cam.location = c + Vector((size * 1.7, -size * 0.6, size * 0.65))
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
