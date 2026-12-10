"""Detect merchandisable shelf surfaces on third-party shelving models.

    python3 tools/blender/analyze_shelves.py <model.glb> [...]

Finds up-facing faces, clusters them by height, keeps clusters whose footprint is
large enough to hold products and writes <model>.shelves.json next to the .glb
(same format as tools/blender/build_fixtures.py). Shelves face +z (Godot).
"""
import json
import os
import sys

import bpy
from mathutils import Vector


def analyze(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    faces = []
    for ob in bpy.context.scene.objects:
        if ob.type != "MESH":
            continue
        mw = ob.matrix_world
        for p in ob.data.polygons:
            n = (mw.to_3x3() @ p.normal).normalized()
            if n.z > 0.95 and p.area > 1e-4:
                verts = [mw @ ob.data.vertices[i].co for i in p.vertices]
                faces.append((round((mw @ p.center).z, 2), p.area, verts))
    levels = {}
    for z, a, verts in faces:
        levels.setdefault(z, []).append((a, verts))
    all_v = [v for _, _, vs in faces for v in vs]
    top = max(v.z for v in all_v)
    shelves = []
    for z in sorted(levels):
        area = sum(a for a, _ in levels[z])
        vs = [v for _, verts in levels[z] for v in verts]
        lo = Vector((min(v.x for v in vs), min(v.y for v in vs)))
        hi = Vector((max(v.x for v in vs), max(v.y for v in vs)))
        w, d = hi.x - lo.x, hi.y - lo.y
        if area < 0.12 or w < 0.3 or d < 0.2:
            continue
        shelves.append({"z": z, "w": w, "d": d, "cx": (lo.x + hi.x) / 2, "cy": (lo.y + hi.y) / 2})
    out = []
    for i, s in enumerate(shelves):
        nxt = shelves[i + 1]["z"] if i + 1 < len(shelves) else top + 0.3
        out.append({
            "id": f"s{i}",
            # Blender (x, y, z) -> Godot (x, z, -y)
            "pos": [round(s["cx"], 3), round(s["z"], 3), round(-s["cy"], 3)],
            "size": [round(s["w"] - 0.04, 3), round(s["d"] - 0.04, 3)],
            "clear": round(nxt - s["z"] - 0.03, 3),
            "facing": [0, 0, 1],
        })
    dst = os.path.splitext(path)[0] + ".shelves.json"
    json.dump({"shelves": out}, open(dst, "w"), indent=1)
    print(os.path.basename(dst), json.dumps(out))


if __name__ == "__main__":
    for p in sys.argv[1:]:
        analyze(p)
