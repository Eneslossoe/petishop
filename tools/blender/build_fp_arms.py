"""First-person arms (the player's own forearms and hands, seen while carrying a box)
-> assets/characters/fp_arms.glb

    python3 -I tools/blender/build_fp_arms.py <mpfb2_src_dir>

Builds a MakeHuman character with the same pipeline as the customers (build_humans.py),
poses the arms in a two-handed side grip, bakes the pose into the mesh and keeps only the
forearms, hands and the shirt cuffs. Two static meshes are exported:

  ArmL / ArmR   origin = palm contact point, palm facing the box (towards the centre,
                -X for the left hand, +X for the right), fingers pointing forward
                (Blender -Y, Godot +Z) and a little down. The game places each origin on
                a side face of the held box (scripts/player/fp_arms.gd).
"""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Quaternion, Vector  # noqa: E402

import build_humans  # noqa: E402
import human_anim  # noqa: E402
import lib  # noqa: E402

OUT = os.path.join(lib.ROOT, "assets", "characters", "fp_arms.glb")

SPEC = dict(
    macro=dict(gender=1.0, age=0.5, muscle=0.6, weight=0.5, height=0.6, proportions=0.6, race="caucasian"),
    skin="young_caucasian_male", hair="short02", brows="eyebrow001", lashes="eyelashes01",
    clothes=["male_casualsuit01", "shoes02"])

FINGER_DIR = Vector((0.0, -1.0, -0.30)).normalized()   # forward and a little down
FOREARM_BACK = Vector((0.32, 0.80, -0.50))             # wrist -> elbow (x: outward)
UPPER_DOWN = Vector((0.20, 0.10, -1.0))                # shoulder -> elbow
KEEP_BONES = ("lowerarm", "hand", "thumb", "index", "middle", "ring", "pinky")


def frame(a, b):
    """Rotation matrix whose columns are a, b' (b orthogonalised to a), a x b'."""
    a = a.normalized()
    b = (b - a * b.dot(a)).normalized()
    return Matrix((a, b, a.cross(b))).transposed()


def swing_twist(q, axis):
    """Twist angle of q about axis (radians)."""
    v = Vector((q.x, q.y, q.z))
    p = axis * v.dot(axis)
    t = Quaternion((q.w, p.x, p.y, p.z))
    if t.magnitude < 1e-8:
        return 0.0
    t.normalize()
    ang = 2.0 * math.atan2(Vector((t.x, t.y, t.z)).dot(axis), t.w)
    return (ang + math.pi) % (2 * math.pi) - math.pi


def grip_pose(k):
    """Both arms forward, palms facing each other, fingers slightly curled."""
    r = k.rest
    pose = {"q": {}, "t": Vector((0, 0, 0))}
    for s in "lr":
        sign = 1 if s == "l" else -1
        W, _ = k.fk(pose)
        up_rest = (r[f"lowerarm_{s}"]["head"] - r[f"upperarm_{s}"]["head"]).normalized()
        d_up = Vector((UPPER_DOWN.x * sign, UPPER_DOWN.y, UPPER_DOWN.z)).normalized()
        k.set_world(pose, W, f"upperarm_{s}", up_rest.rotation_difference(d_up))
        W, _ = k.fk(pose)
        lo_rest = (r[f"hand_{s}"]["head"] - r[f"lowerarm_{s}"]["head"]).normalized()
        d_lo = -Vector((FOREARM_BACK.x * sign, FOREARM_BACK.y, FOREARM_BACK.z)).normalized()
        # hand: fingers forward, palm towards the centre
        h_rest = (r[f"middle_01_{s}"]["head"] - r[f"hand_{s}"]["head"]).normalized()
        palm_rest = k.palm_side[s]
        palm = Vector((-sign, 0.0, 0.0))
        R_hand = (frame(FINGER_DIR, palm) @ frame(h_rest, palm_rest).transposed()).to_quaternion()
        # forearm: swing to its direction, then take most of the hand's twist (no candy wrap)
        R_lo0 = lo_rest.rotation_difference(d_lo)
        tw = swing_twist(R_lo0.inverted() @ R_hand, lo_rest)
        R_lo = R_lo0 @ Quaternion(lo_rest, 0.7 * tw)
        k.set_world(pose, W, f"lowerarm_{s}", R_lo)
        W, _ = k.fk(pose)
        k.set_world(pose, W, f"hand_{s}", R_hand)
        k.curl(pose, s, 0.32, thumb=0.35)
    return pose


def apply_pose(k, pose):
    obj = k.obj
    for b in k.order:
        pb = obj.pose.bones[b]
        pb.rotation_mode = "QUATERNION"
        rqb = k.rest[b]["q"]
        pb.rotation_quaternion = rqb.inverted() @ pose["q"].get(b, Quaternion()) @ rqb
    bpy.context.view_layer.update()


def main(src):
    build_humans.setup_mpfb(src)
    root = build_humans.create(SPEC)
    k = human_anim.Skeleton(root)
    apply_pose(k, grip_pose(k))
    bones = [b.name for b in root.data.bones]
    parts = {"l": [], "r": []}
    for o in list(root.children):
        if o.type != "MESH":
            continue
        lname = o.name.lower()
        if not (o.name == "Human" or "casualsuit" in lname):
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        # bake the posed skin into the mesh
        bpy.context.view_layer.objects.active = o
        for x in bpy.context.view_layer.objects:
            x.select_set(x == o)
        for m in list(o.modifiers):
            if m.type == "ARMATURE":
                bpy.ops.object.modifier_apply(modifier=m.name)
        mw = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = mw
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        # keep forearm / hand vertices (dominant bone), per side
        for s in "lr":
            c = o.copy()
            c.data = o.data.copy()
            bpy.context.scene.collection.objects.link(c)
            gi = {g.index: g.name for g in c.vertex_groups}
            bm = bmesh.new()
            bm.from_mesh(c.data)
            dl = bm.verts.layers.deform.verify()
            dead = []
            for v in bm.verts:
                w = v[dl]
                if not w:
                    dead.append(v)
                    continue
                gname = gi.get(max(w.items(), key=lambda kv: kv[1])[0], "")
                if not (gname.endswith(f"_{s}") and gname.startswith(KEEP_BONES)):
                    dead.append(v)
            bmesh.ops.delete(bm, geom=dead, context="VERTS")
            bm.to_mesh(c.data)
            bm.free()
            c.vertex_groups.clear()
            if len(c.data.vertices):
                parts[s].append(c)
            else:
                bpy.data.objects.remove(c, do_unlink=True)
        bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.objects.remove(root, do_unlink=True)
    out = []
    for s in "lr":
        sign = 1 if s == "l" else -1
        objs = parts[s]
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        if len(objs) > 1:
            bpy.ops.object.join()
        arm = bpy.context.view_layer.objects.active
        arm.name = "ArmL" if s == "l" else "ArmR"
        arm.data.name = arm.name
        # palm contact: hand-bone skin, innermost along the palm normal
        hand = k.rest[f"hand_{s}"]
        W, P = k.fk(grip_pose(k))
        wrist = P[f"hand_{s}"]
        knuck = P[f"middle_01_{s}"]
        centre = wrist.lerp(knuck, 0.55)
        inner = min((v.co.x * sign for v in arm.data.vertices
                     if (v.co - centre).length < 0.07), default=centre.x * sign)
        contact = Vector((inner * sign, centre.y, centre.z))
        arm.data.transform(Matrix.Translation(-contact))
        arm.location = (0, 0, 0)
        for p in arm.data.polygons:
            p.use_smooth = True
        out.append(arm)
        dims = arm.dimensions
        print(f"{arm.name}: {len(arm.data.vertices)} verts, size {dims.x:.2f} x {dims.y:.2f} x {dims.z:.2f}",
              flush=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in out:
        o.select_set(True)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=OUT, export_format="GLB", use_selection=True,
        export_image_format="WEBP", export_image_quality=85,
        export_animations=False, export_skins=False, export_morph=False, export_yup=True)
    print(f"wrote {OUT} ({os.path.getsize(OUT) / 1e6:.1f} MB)", flush=True)
    if os.environ.get("PREVIEW"):
        preview(out, os.environ["PREVIEW"])


def preview(arms, png):
    """Cycles view from the eye: the arms holding a 0.40 x 0.30 x 0.30 box."""
    sc = bpy.context.scene
    w, h, d = 0.40, 0.30, 0.30
    bpy.ops.mesh.primitive_cube_add(size=1)
    box = bpy.context.active_object
    box.scale = (w, d, h)
    box.location = (0, -0.75, -0.45)
    mat = bpy.data.materials.new("card")
    mat.diffuse_color = (0.55, 0.4, 0.25, 1)
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.55, 0.4, 0.25, 1)
    box.data.materials.append(mat)
    for a in arms:
        sign = 1 if a.name == "ArmL" else -1
        a.location = (sign * w / 2, -0.75 + d / 2 - 0.09, -0.45 - h / 2 + 0.08)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.location = (0, 0, 0)
    cam.rotation_euler = (math.radians(70), 0, math.pi)
    cam.data.sensor_fit = "VERTICAL"
    cam.data.angle = math.radians(70)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sc.collection.objects.link(sun)
    sun.rotation_euler = (0.7, 0.2, 0.4)
    sun.data.energy = 3.0
    wd = bpy.data.worlds.new("w")
    sc.world = wd
    wd.color = (0.35, 0.35, 0.37)
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 24
    sc.render.resolution_x, sc.render.resolution_y = 1100, 500
    sc.render.filepath = png
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(sys.argv[1])
