"""Render quick Cycles previews of glTF models (asset evaluation / QA).

Usage: python3 tools/blender/preview_models.py <out_dir> <model.gltf|glb> [...]
Writes <out_dir>/<stem>.png (256 px) per model.
"""
import math
import os
import sys

import bpy
from mathutils import Vector


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 24
    sc.cycles.use_denoising = True
    sc.render.resolution_x = sc.render.resolution_y = 320
    sc.render.film_transparent = False
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.57, 0.6, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.8
    sc.world = world
    sc.view_settings.view_transform = "AgX"


def bounds(objs):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        if o.type != "MESH":
            continue
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    return lo, hi


def render(path, out):
    reset()
    if path.endswith((".gltf", ".glb")):
        bpy.ops.import_scene.gltf(filepath=path)
    else:
        bpy.ops.wm.append  # noqa
    objs = list(bpy.context.scene.objects)
    lo, hi = bounds(objs)
    size = hi - lo
    center = (lo + hi) / 2
    radius = max(size.length / 2, 0.05)
    sc = bpy.context.scene
    cam_data = bpy.data.cameras.new("cam")
    cam_data.lens = 50
    cam = bpy.data.objects.new("cam", cam_data)
    sc.collection.objects.link(cam)
    d = radius / math.tan(math.radians(18)) * 1.05
    direction = Vector((1.0, -1.25, 0.75)).normalized()
    cam.location = center + direction * d
    cam.rotation_euler = (center - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.camera = cam
    sun = bpy.data.lights.new("sun", "SUN")
    sun.energy = 3.0
    so = bpy.data.objects.new("sun", sun)
    so.rotation_euler = (math.radians(50), 0, math.radians(30))
    sc.collection.objects.link(so)
    sc.render.filepath = out
    bpy.ops.render.render(write_still=True)
    return size


if __name__ == "__main__":
    args = sys.argv[1:]
    out_dir = args[0]
    os.makedirs(out_dir, exist_ok=True)
    for p in args[1:]:
        stem = os.path.splitext(os.path.basename(p))[0]
        try:
            s = render(p, os.path.join(out_dir, stem + ".png"))
            print(f"SIZE {stem} {s.x:.3f} {s.y:.3f} {s.z:.3f}")
        except Exception as e:  # noqa: BLE001
            print(f"FAIL {stem}: {e}")
