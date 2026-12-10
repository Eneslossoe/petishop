"""Skeletons, skinning and procedural clips for the animals (tools/blender/build_animals.py).

  Rig            an armature built from (name, head, tail, parent) bones
  skin()         weights every vertex range of a Mesh to its part's candidate bones by
                 distance to the bone segments (smooth blends at the joints, no bone heat)
  bake()         turns clip functions into keyed actions, one NLA track per clip

A clip is f(phase) -> {bone: Quaternion D, "@root": Vector}, phase 0..1 over the clip.
D is the bone's rotation about its head expressed in the armature's rest axes (X left,
Y back, Z up for an animal facing -Y) and composes down the chain: rotating "spine2"
carries the neck and head with it.
"""
import math

import bpy
from mathutils import Quaternion, Vector

ID = Quaternion()
FPS = 30


def rq(axis, deg):
    """Quaternion from an axis letter ('x', 'y', 'z') or vector and degrees."""
    ax = {"x": Vector((1, 0, 0)), "y": Vector((0, 1, 0)), "z": Vector((0, 0, 1))}.get(axis, axis)
    return Quaternion(ax, math.radians(deg))


def eul(x=0.0, y=0.0, z=0.0):
    """Pitch (x: a forward-pointing bone dips nose-down for +, a backward-pointing one
    rises), roll (y), yaw (z: toward the animal's right for +, it faces -Y) in degrees."""
    return rq("z", z) @ rq("x", x) @ rq("y", y)


def wave(phase, k=1.0, off=0.0):
    return math.sin(2 * math.pi * (phase * k + off))


def pulse(phase, centre, width):
    """Smooth bump 0..1..0 around centre (phase units), periodic."""
    d = (phase - centre + 0.5) % 1.0 - 0.5
    x = d / width
    return math.exp(-x * x * 4.0)


class Rig:
    def __init__(self, name):
        arm = bpy.data.armatures.new(name + "_rig")
        self.obj = bpy.data.objects.new(name + "_rig", arm)
        bpy.context.scene.collection.objects.link(self.obj)
        self.bones = []          # (name, head, tail, parent)
        self.rest = {}

    def bone(self, name, head, tail, parent=None):
        self.bones.append((name, Vector(head), Vector(tail), parent))
        return name

    def chain(self, prefix, pts, parent=None):
        """Bones along a polyline: prefix0 .. prefix{n-2}."""
        names = []
        for i in range(len(pts) - 1):
            names.append(self.bone(f"{prefix}{i}", pts[i], pts[i + 1], names[-1] if names else parent))
        return names

    def finish(self):
        bpy.context.view_layer.objects.active = self.obj
        self.obj.select_set(True)
        bpy.ops.object.mode_set(mode="EDIT")
        eb = self.obj.data.edit_bones
        for name, h, t, parent in self.bones:
            b = eb.new(name)
            b.head, b.tail = h, t
            # roll: keep bone Z near world up (or forward for vertical bones)
            d = (t - h).normalized()
            ref = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((0, -1, 0))
            b.align_roll(ref)
            if parent:
                b.parent = eb[parent]
                b.use_connect = False
        bpy.ops.object.mode_set(mode="OBJECT")
        for b in self.obj.data.bones:
            self.rest[b.name] = b.matrix_local.copy()
        for pb in self.obj.pose.bones:
            pb.rotation_mode = "QUATERNION"
        self.order = [b[0] for b in self.bones]
        self.parent = {b[0]: b[3] for b in self.bones}
        self.seg = {b[0]: (b[1], b[2]) for b in self.bones}
        return self


def _seg_dist(p, a, b):
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-12)))
    return (p - (a + ab * t)).length, t


def skin(ob, rig, parts, falloff=2.0):
    """parts: [(first_vertex, last_vertex_exclusive, [bones] or {bone: 1.0})] in Mesh order.
    A list blends the two nearest bones of the list by distance to their segments."""
    me = ob.data
    groups = {b: ob.vertex_groups.new(name=b) for b in rig.order}
    co = [v.co.copy() for v in me.vertices]
    for first, last, bones in parts:
        if isinstance(bones, dict):
            for i in range(first, last):
                for b, w in bones.items():
                    groups[b].add([i], w, "REPLACE")
            continue
        segs = [(b, rig.seg[b]) for b in bones]
        for i in range(first, last):
            p = co[i]
            ds = []
            for b, (h, t) in segs:
                d, _ = _seg_dist(p, h, t)
                ds.append((d, b))
            ds.sort()
            best = ds[:2]
            if len(best) == 1:
                groups[best[0][1]].add([i], 1.0, "REPLACE")
                continue
            d0, d1 = best[0][0], best[1][0]
            w0 = 1.0 / (d0 + 1e-5) ** falloff
            w1 = 1.0 / (d1 + 1e-5) ** falloff
            s = w0 + w1
            groups[best[0][1]].add([i], w0 / s, "REPLACE")
            if w1 / s > 0.02:
                groups[best[1][1]].add([i], w1 / s, "REPLACE")
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = rig.obj
    ob.parent = rig.obj


# ----------------------------------------------------------------------------- posing
class Pose:
    """One frame being authored: D per bone (see the module doc) plus a root offset.
    Forward kinematics on demand so IK can read the current joint positions."""

    def __init__(self, rig):
        self.rig = rig
        self.D = {}
        self.root = Vector()

    def rot(self, b, q):
        """Add a rotation (armature axes) on top of what the bone already has."""
        self.D[b] = q @ self.D.get(b, ID)
        return self

    def acc(self, b):
        p = self.rig.parent[b]
        q = self.D.get(b, ID)
        return self.acc(p) @ q if p else q

    def head(self, b):
        p = self.rig.parent[b]
        h = self.rig.seg[b][0]
        if not p:
            return h + self.root
        hp = self.rig.seg[p][0]
        return self.acc(p) @ (h - hp) + self.head(p)

    def tail(self, b):
        h, t = self.rig.seg[b]
        return self.acc(b) @ (t - h) + self.head(b)

    def point(self, b, rest_point):
        """Where a rest-pose point rigidly attached to bone b is now."""
        return self.acc(b) @ (Vector(rest_point) - self.rig.seg[b][0]) + self.head(b)

    def aim(self, b, d):
        p = self.rig.parent[b]
        ap = self.acc(p) if p else ID
        h, t = self.rig.seg[b]
        cur = ap @ (t - h).normalized()
        R = cur.rotation_difference(Vector(d).normalized())
        self.D[b] = ap.inverted() @ R @ ap
        return self

    def world(self, b, q=ID):
        """Give bone b this absolute rotation (relative to its rest), whatever its parents do."""
        p = self.rig.parent[b]
        ap = self.acc(p) if p else ID
        self.D[b] = ap.inverted() @ q
        return self

    def two_bone(self, upper, lower, target, pole):
        H = self.head(upper)
        l1 = (self.rig.seg[upper][1] - self.rig.seg[upper][0]).length
        l2 = (self.rig.seg[lower][1] - self.rig.seg[lower][0]).length
        v = Vector(target) - H
        d = min(max(v.length, abs(l1 - l2) + 1e-5), l1 + l2 - 1e-5)
        n = v.normalized()
        pv = Vector(pole) - n * Vector(pole).dot(n)
        pv = pv.normalized() if pv.length > 1e-6 else Vector((0, -1, 0))
        a = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
        h = math.sqrt(max(l1 * l1 - a * a, 0.0))
        knee = H + n * a + pv * h
        self.aim(upper, knee - H)
        self.aim(lower, H + n * d - self.head(lower))
        return self

    def out(self):
        o = dict(self.D)
        o["@root"] = self.root.copy()
        return o


# ----------------------------------------------------------------------------- baking
def _local(rig, bone, D):
    r = rig.rest[bone].to_quaternion()
    L = r.inverted() @ D @ r
    L.normalize()
    return L


def write_clip(rig, name, fn, seconds, loop=True):
    obj = rig.obj
    n = max(2, int(round(seconds * FPS)))
    total = n + 1 if loop else n
    samples = [fn(i / n if loop else i / (n - 1)) for i in range(total)]
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    if obj.animation_data is None:
        obj.animation_data_create()
    obj.animation_data.action = act
    for b in rig.order:
        vals = []
        prev = None
        for smp in samples:
            q = _local(rig, b, smp.get(b, ID))
            if prev is not None and prev.dot(q) < 0:
                q.negate()
            vals.append(q)
            prev = q
        const = all(abs(v.dot(vals[0])) > 0.9999995 for v in vals)
        if const and abs(abs(vals[0].w) - 1.0) < 1e-6:
            continue
        idx = [0, total - 1] if const else list(range(total))
        for c in range(4):
            fc = act.fcurve_ensure_for_datablock(obj, f'pose.bones["{b}"].rotation_quaternion', index=c, group_name=b)
            fc.keyframe_points.add(len(idx))
            cos = []
            for i in idx:
                cos += [float(i), vals[i][c]]
            fc.keyframe_points.foreach_set("co", cos)
            for kp in fc.keyframe_points:
                kp.interpolation = "LINEAR"
            fc.update()
    root = rig.order[0]
    rinv = rig.rest[root].to_quaternion().inverted()
    locs = [rinv @ smp.get("@root", Vector()) for smp in samples]
    if any(v.length > 1e-7 for v in locs):
        for c in range(3):
            fc = act.fcurve_ensure_for_datablock(obj, f'pose.bones["{root}"].location', index=c, group_name=root)
            fc.keyframe_points.add(total)
            cos = []
            for i in range(total):
                cos += [float(i), locs[i][c]]
            fc.keyframe_points.foreach_set("co", cos)
            for kp in fc.keyframe_points:
                kp.interpolation = "LINEAR"
            fc.update()
    act.use_frame_range = True
    act.frame_start = 0
    act.frame_end = total - 1
    return act


def bake(rig, clips):
    """clips: {name: (fn, seconds, loop)} -> one muted NLA track per clip."""
    acts = {n: write_clip(rig, n, *c) for n, c in clips.items()}
    ad = rig.obj.animation_data
    ad.action = None
    for name, act in acts.items():
        tr = ad.nla_tracks.new()
        tr.name = name
        st = tr.strips.new(name, 0, act)
        st.name = name
        tr.mute = True
    for pb in rig.obj.pose.bones:
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.location = (0, 0, 0)
    return acts


def pose_preview(rig, fn, phase):
    """Apply one sample of a clip to the pose (for QA renders)."""
    smp = fn(phase)
    for b in rig.order:
        rig.obj.pose.bones[b].rotation_quaternion = _local(rig, b, smp.get(b, ID))
    root = rig.order[0]
    rinv = rig.rest[root].to_quaternion().inverted()
    rig.obj.pose.bones[root].location = rinv @ smp.get("@root", Vector())
    bpy.context.view_layer.update()


def export_rigged(path, rig, meshes):
    import os
    from animal_kit import ROOT
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    rig.obj.select_set(True)
    for m in meshes:
        m.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True,
        export_image_format="WEBP", export_image_quality=88, export_tangents=True,
        export_animations=True, export_animation_mode="NLA_TRACKS",
        export_force_sampling=False, export_optimize_animation_size=True,
        export_def_bones=False, export_rest_position_armature=True,
        export_skins=True, export_morph=False, export_yup=True, export_apply=False)
    print(f"wrote {os.path.relpath(path, ROOT)} ({os.path.getsize(path) / 1e3:.0f} kB)", flush=True)

