#!/usr/bin/env python3
"""Starter planogram (which SKU goes on which display level for a new game)
-> data/planogram.json. Level order follows shelf_unit.gd (shelves.json order,
levels with < 0.12 m clearance skipped)."""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

A = {  # Gondola A: side a (dog aisle), side b (aquatics / birds, facing the aquarium wall)
    0: ["nv_adult_12kg", "nv_puppy_3kg", "eo_beef_can", "eo_dental_box", "aq_gravel", "aq_conditioner", "aq_flakes", "aq_flakes"],
    1: ["nv_grainfree_12kg", "nv_puppy_3kg", "eo_chicken_can", "eo_dental_box", "aq_gravel", "aq_conditioner", "aq_flakes", "mf_parakeet"],
    2: ["nv_adult_12kg", "nv_puppy_3kg", "eo_beef_can", "tf_ball", "mf_hay", "mf_parakeet", "mf_parakeet", "gw_shampoo"],
    3: ["nv_grainfree_12kg", "eo_dental_box", "eo_chicken_can", "tf_rope", "mf_hay", "mf_parakeet", "gw_shampoo", "gw_shampoo"],
}
B = {  # Gondola B: side a (cat, checkout aisle), side b (dog wet food / treats / toys)
    0: ["sw_indoor_2kg", "sw_indoor_2kg", "sw_tuna_can", "sw_treats", "eo_beef_can", "eo_chicken_can", "tf_ball", "tf_rope"],
    1: ["sw_kitten_2kg", "sw_kitten_2kg", "sw_tuna_can", "sw_pouch_box", "eo_dental_box", "eo_beef_can", "tf_ball", "sw_treats"],
    2: ["sw_indoor_2kg", "sw_pouch_box", "sw_tuna_can", "sw_treats", "eo_chicken_can", "eo_dental_box", "tf_rope", "tf_ball"],
    3: ["sw_kitten_2kg", "sw_pouch_box", "sw_tuna_can", "sw_treats", "eo_beef_can", "eo_chicken_can", "tf_ball", "eo_dental_box"],
}
C = {i: ["gs_litter_10l", "gs_litter_10l", "gw_shampoo", "kf_bowl", "sw_pouch_box", "sw_treats", "tf_ball", "kf_bowl"] for i in range(3)}

units = {}
for name, table in (("GondolaA", A), ("GondolaB", B), ("GondolaC", C)):
    for m, levels in table.items():
        units[f"{name}_m{m}"] = levels
units["GondolaA_ef"] = ["nv_puppy_3kg", "eo_dental_box", "eo_beef_can", "tf_ball"]
units["GondolaA_eb"] = ["aq_gravel", "aq_conditioner", "aq_flakes", "mf_parakeet"]
units["GondolaB_ef"] = ["sw_kitten_2kg", "sw_pouch_box", "sw_treats", "tf_ball"]
units["GondolaB_eb"] = ["sw_indoor_2kg", "sw_tuna_can", "tf_rope", "sw_treats"]
units["GondolaC_ef"] = ["mf_hay", "gw_shampoo", "kf_bowl", "tf_rope"]
units["GondolaC_eb"] = ["gs_litter_10l", "kf_bowl", "gw_shampoo", "sw_treats"]
for i in range(5):
    units[f"wallR{i}"] = ["nv_adult_12kg", "nv_grainfree_12kg", "gs_litter_10l", "mf_hay"] if i % 2 == 0 else \
        ["nv_grainfree_12kg", "nv_adult_12kg", "gs_litter_10l", "aq_gravel"]
    units[f"wallB{i}"] = ["gs_litter_10l", "mf_hay", "aq_gravel", "sw_indoor_2kg"] if i % 2 == 0 else \
        ["gs_litter_10l", "aq_gravel", "mf_hay", "sw_kitten_2kg"]
units["window"] = ["nv_grainfree_12kg", "sw_kitten_2kg", "tf_ball"]
units["cube"] = ["kf_bowl", "gw_shampoo", "tf_rope", "sw_treats", "aq_conditioner"]
units["pallet"] = ["nv_adult_12kg"]
# 4 rows x 7 hooks: leashes on the outer columns, collars inside
units["peg_back"] = [("tm_leash" if c in (0, 1, 5, 6) else "tm_collar") if r < 3 else "" for r in range(4) for c in range(7)]

data = {
    "units": units,
    "starter_boxes": [["nv_adult_12kg", 4], ["sw_tuna_can", 48], ["eo_beef_can", 24], ["gs_litter_10l", 4],
                      ["tm_collar", 10], ["sw_treats", 16]],
}
json.dump(data, open(os.path.join(ROOT, "data", "planogram.json"), "w"), indent=1)
print(len(units), "units")
