"""Shipping cartons (regular slotted container) -> assets/models/props/carton_<size>.glb

    python3 tools/blender/build_box.py

Nodes per carton (Godot space, origin = bottom centre, front = +z):
  carton_body      walls + bottom, open top
  flap_front/back  major flaps, origin on the hinge, modelled standing up (rot 0)
  flap_left/right  minor flaps, origin on the hinge
  tape             packing tape over the closed top (hidden once opened)
Godot rotates the flaps: closed = folded flat (±90°), open = folded outwards (±115°).
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402,F401

import lib  # noqa: E402
from build_store_shell import Builder  # noqa: E402

OUT = os.path.join(lib.ROOT, "assets", "models", "props")
T = 0.004   # board thickness

SIZES = {
    "s": (0.32, 0.22, 0.26),
    "m": (0.42, 0.28, 0.32),
    "l": (0.56, 0.34, 0.42),
    "xl": (0.64, 0.42, 0.44),
    "flat": (0.40, 0.14, 0.32),
    "cage": (0.60, 0.40, 0.60),
}


def carton(key, w, h, d):
    lib.reset()
    card = lib.mat("cardboard")
    tape = lib.mat("tape")
    hw, hd = w / 2, d / 2
    b = Builder("carton_body", bevel=0.0012)
    b.box((-hw, 0, -hd), (hw, T, hd), card)                      # bottom
    b.box((-hw, 0, hd - T), (hw, h, hd), card)                   # front
    b.box((-hw, 0, -hd), (hw, h, -hd + T), card)                 # back
    b.box((-hw, 0, -hd + T), (-hw + T, h, hd - T), card)         # left
    b.box((hw - T, 0, -hd + T), (hw, h, hd - T), card)           # right
    # bottom tape seam (cartons are taped underneath too)
    b.box((-0.024, -0.0006, -hd - 0.0006), (0.024, 0.0002, hd + 0.0006), tape)
    body = b.done()
    objs = [body]
    fl = hd - 0.004   # flap length (meets in the middle)
    # major flaps: hinge along x at the front / back top edge, standing up
    f = Builder("flap_front", bevel=0.001)
    f.box((-hw, h, hd - T), (hw - 0.002, h + fl, hd), card)
    ob = f.done()
    lib.set_origin(ob, (0, h, hd))
    objs.append(ob)
    f = Builder("flap_back", bevel=0.001)
    f.box((-hw + 0.002, h, -hd), (hw, h + fl, -hd + T), card)
    ob = f.done()
    lib.set_origin(ob, (0, h, -hd))
    objs.append(ob)
    # minor flaps: hinge along z at the left / right top edge
    f = Builder("flap_left", bevel=0.001)
    f.box((-hw, h, -hd + T + 0.002), (-hw + T, h + min(fl, hw - 0.004), hd - T - 0.002), card)
    ob = f.done()
    lib.set_origin(ob, (-hw, h, 0))
    objs.append(ob)
    f = Builder("flap_right", bevel=0.001)
    f.box((hw - T, h, -hd + T + 0.002), (hw, h + min(fl, hw - 0.004), hd - T - 0.002), card)
    ob = f.done()
    lib.set_origin(ob, (hw, h, 0))
    objs.append(ob)
    # tape over the closed seam, down the front and back
    t = Builder("tape")
    tw = 0.024
    t.box((-tw, h + 2 * T, -hd - 0.0008), (tw, h + 2 * T + 0.0006, hd + 0.0008), tape)
    t.box((-tw, h - 0.07, hd), (tw, h + 2 * T + 0.0006, hd + 0.0008), tape)
    t.box((-tw, h - 0.07, -hd - 0.0008), (tw, h + 2 * T + 0.0006, -hd), tape)
    objs.append(t.done())
    lib.export_glb(os.path.join(OUT, f"carton_{key}.glb"), objs)
    return {"size": [w, h, d], "flap": fl, "minor_flap": min(fl, hw - 0.004), "wall": T}


def main():
    meta = {k: carton(k, *s) for k, s in SIZES.items()}
    json.dump(meta, open(os.path.join(OUT, "cartons.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
