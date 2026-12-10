#!/usr/bin/env python3
"""Writes data/showcase_layout.json: a fully fitted-out store (the main-menu backdrop and
the reference layout for screenshots/tests). Entries use furniture ids from
data/furniture.json; uids match the unit keys of data/planogram.json."""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
items = []


def add(fid, uid, x, z, rot=0):
    items.append({"id": fid, "uid": uid, "pos": [round(x, 3), round(z, 3)], "rot": rot})


for name, (gx, z0, n) in {"GondolaA": (5.1, 4.4, 4), "GondolaB": (8.7, 4.4, 4), "GondolaC": (12.1, 6.6, 3)}.items():
    for i in range(n):
        add("gondola_module", f"{name}_m{i}", gx, z0 + 0.625 + i * 1.25, 90)
    add("gondola_endcap", f"{name}_ef", gx, z0, 180)
    add("gondola_endcap", f"{name}_eb", gx, z0 + n * 1.25, 0)
for i in range(5):
    add("wall_shelf", f"wallR{i}", 15.746, 6.4 + i * 1.12, -90)
    add("wall_shelf", f"wallB{i}", 3.3 + i * 1.12, 11.746, 180)
add("cube_shelf", "cube", 12.4, 11.806, 180)
add("pallet", "pallet", 4.6, 2.6, 90)
add("pegboard_wall", "peg_back", 9.95, 12.0, 180)
add("checkout_counter", "checkout", 11.75, 3.2, 0)
add("display_plinths", "window", 2.6, 1.0, 0)
add("cat_tree", "cat_tree", 1.0, 11.2, 0)
add("plant_tall", "plant1", 10.7, 0.7, 0)
add("plant_low", "plant2", 6.0, 0.8, 0)
add("plant_low", "plant3", 15.4, 5.75, 0)

with open(os.path.join(ROOT, "data", "showcase_layout.json"), "w") as f:
    json.dump({"furniture": items}, f, indent=1)
print(len(items), "pieces")
