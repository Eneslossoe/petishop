#!/usr/bin/env python3
"""Generate the Godot PBR material library: assets/materials/<name>.tres

    python3 tools/gen_materials.py

Blender builders tag surfaces with material slots "M_<name>"; the import plugin
(addons/petishop_pipeline) swaps them for these resources. Textured materials use
Poly Haven sets (diff / nor_gl / arm = AO-Roughness-Metal => ORMMaterial3D).
uv_m = real-world size of the texture in metres (UVs are authored in metres).
"""
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "materials")

TEX = "res://assets/textures/{n}/{n}_{k}_{r}.jpg"
GEN = "res://assets/textures/generated/{n}/{n}_{k}.png"   # tools/textures/gen_procedural.py
# Poly Haven facade kit textures (extracted next to the kit .glb by the importer)
KIT = "res://assets/models/polyhaven/modular_urban_apartments_facade_modular_urban_apartments_facade_{p}_{k}_1k.{e}"
KIT_EXT = {("plaster", "arm"): "png", ("trim_01", "arm"): "png", ("trim_02", "arm"): "png"}

# name: dict(tex=(polyhaven_name, res), uv_m=metres, + BaseMaterial3D properties)
# (shader materials kept by hand, not generated: window_interior, window_shop, skyline,
#  shop_sign, lamp_glow -> shaders/*.gdshader)
MATERIALS = {
    # ---------------------------------------------------------------- architecture
    "floor_concrete": dict(tex=("plastered_wall_04", "2k"), uv_m=3.2, albedo=(0.86, 0.86, 0.85),
                           roughness=0.62, clearcoat=0.35, clearcoat_roughness=0.32, aniso=True),
    "floor_wood": dict(tex=("oak_wood_planks", "2k"), uv_m=1.2, albedo=(0.92, 0.86, 0.8), roughness=0.85,
                       clearcoat=0.25, clearcoat_roughness=0.35, aniso=True),
    "floor_storeroom": dict(tex=("concrete_floor_02", "1k"), uv_m=2.0, albedo=(0.85, 0.85, 0.85), aniso=True),
    "wall_plaster": dict(tex=("painted_plaster_wall", "2k"), uv_m=2.0, albedo=(1.12, 1.08, 1.03), roughness=1.0),
    "wall_storeroom": dict(tex=("painted_plaster_wall", "2k"), uv_m=2.0, albedo=(0.9, 0.93, 0.95)),
    "plaster_ceiling": dict(tex=("painted_plaster_wall", "2k"), uv_m=2.0, albedo=(1.15, 1.15, 1.15)),
    "wall_wood": dict(tex=("wood_floor", "2k"), uv_m=1.7, albedo=(0.95, 0.9, 0.85), roughness=0.9),
    "ceiling_dark": dict(tex=("hangar_concrete_floor", "1k"), uv_m=2.0, albedo=(0.95, 0.95, 0.98), roughness=1.0),
    "brick": dict(tex=("brick_wall_02", "2k"), uv_m=2.0, aniso=True),
    "sidewalk": dict(tex=("concrete_pavement", "1k"), uv_m=1.8, aniso=True),
    "asphalt": dict(tex=("asphalt_02", "1k"), uv_m=3.0, albedo=(0.8, 0.8, 0.8), aniso=True),
    "curb": dict(tex=("concrete_floor_02", "1k"), uv_m=2.0, albedo=(1.05, 1.05, 1.05)),
    "gravel": dict(tex=("floor_pebbles_01", "1k"), uv_m=1.2, aniso=True),
    # ---------------------------------------------------------------- fixtures
    "wood_pallet": dict(tex=("fine_grained_wood", "2k"), uv_m=0.9, albedo=(1.0, 0.86, 0.66), roughness=0.85),
    "wood_slat": dict(tex=("plywood", "1k"), uv_m=1.0, albedo=(1.0, 0.9, 0.78), roughness=0.75),
    "wood_shelf": dict(tex=("plywood", "1k"), uv_m=1.0, albedo=(0.95, 0.82, 0.66), roughness=0.7),
    "wood_dark": dict(tex=("fine_grained_wood", "2k"), uv_m=1.0, roughness=0.6, clearcoat=0.2,
                      clearcoat_roughness=0.3),
    "counter_top": dict(tex=("plastered_wall_04", "2k"), uv_m=2.0, albedo=(1.05, 1.04, 1.02), roughness=0.55,
                        clearcoat=0.25, clearcoat_roughness=0.25),
    "concrete_plinth": dict(tex=("plastered_wall_04", "2k"), uv_m=2.0, albedo=(0.6, 0.6, 0.6), roughness=0.9),
    "pegboard": dict(gen="pegboard", uv_m=0.5, alpha_scissor=0.5, cull="disabled"),
    "cardboard": dict(gen="cardboard", uv_m=0.6),
    "sisal": dict(gen="sisal", uv_m=0.12),
    "carpet_cat": dict(tex=("dirty_carpet", "1k"), uv_m=0.8, albedo=(1.9, 1.75, 1.55), roughness=1.0),
    "fabric_terry": dict(tex=("terry_cloth", "1k"), uv_m=0.4, albedo=(0.75, 0.72, 0.7), roughness=1.0),
    "fabric_denim": dict(tex=("denim_fabric", "1k"), uv_m=0.6, roughness=1.0),
    "price_rail": dict(albedo=(0.92, 0.92, 0.9), roughness=0.3),
    "price_rail_clear": dict(albedo=(0.95, 0.97, 0.97), alpha=0.35, roughness=0.05, transparent=True),
    # ---------------------------------------------------------------- metals & paints
    "metal_black": dict(albedo=(0.035, 0.036, 0.04), roughness=0.4, metallic=0.0, specular=0.5),
    "metal_frame": dict(albedo=(0.03, 0.03, 0.032), roughness=0.36, metallic=0.8),
    "metal_brushed": dict(albedo=(0.8, 0.8, 0.82), roughness=0.26, metallic=1.0, anisotropy=0.55),
    "metal_chrome": dict(albedo=(0.9, 0.9, 0.92), roughness=0.08, metallic=1.0),
    "metal_galvanized": dict(albedo=(0.62, 0.63, 0.65), roughness=0.48, metallic=1.0),
    "metal_white": dict(albedo=(0.86, 0.86, 0.85), roughness=0.38, metallic=0.0),
    "shutter": dict(albedo=(0.55, 0.57, 0.6), roughness=0.5, metallic=0.65),
    "skirting": dict(albedo=(0.05, 0.05, 0.055), roughness=0.5),
    "door_paint": dict(albedo=(0.13, 0.14, 0.15), roughness=0.45),
    "sign_face": dict(albedo=(0.02, 0.02, 0.022), roughness=0.3),
    "sign_letters": dict(albedo=(1, 1, 1), emission=(1.0, 0.92, 0.78), emission_energy=5.0),
    "rubber_mat": dict(albedo=(0.035, 0.035, 0.04), roughness=0.96),
    "plastic_black": dict(albedo=(0.03, 0.03, 0.032), roughness=0.45),
    "plastic_white": dict(albedo=(0.82, 0.82, 0.8), roughness=0.35),
    "plastic_grey": dict(albedo=(0.3, 0.31, 0.32), roughness=0.5),
    "plastic_bin_blue": dict(albedo=(0.05, 0.2, 0.46), roughness=0.62, specular=0.4),
    "plastic_bin_lid": dict(albedo=(0.06, 0.065, 0.07), roughness=0.55),
    "rubber_tyre": dict(albedo=(0.025, 0.025, 0.025), roughness=0.9),
    # ---------------------------------------------------------------- animal habitats
    "gravel_fine": dict(tex=("floor_pebbles_01", "1k"), uv_m=0.25, albedo=(0.62, 0.58, 0.54), aniso=True),
    "sand_terrarium": dict(tex=("coast_sand_01", "1k"), uv_m=0.32, albedo=(1.12, 1.0, 0.84), roughness=1.0),
    "bedding": dict(tex=("aerial_wood_snips", "1k"), uv_m=0.45, albedo=(1.35, 1.22, 1.0), roughness=1.0),
    "fleece": dict(tex=("curly_teddy_natural", "1k"), uv_m=0.4, albedo=(0.8, 0.7, 0.6), roughness=1.0),
    "perch_wood": dict(tex=("bark_brown_01", "1k"), uv_m=0.12, albedo=(1.1, 1.0, 0.9)),
    "seed_mix": dict(tex=("aerial_wood_snips", "1k"), uv_m=0.09, albedo=(1.5, 1.3, 0.75), roughness=0.8),
    "plant_aquatic": dict(albedo=(0.14, 0.36, 0.1), roughness=0.5, specular=0.4, cull="disabled", backlight=(0.2, 0.45, 0.1)),
    "plant_aquatic_red": dict(albedo=(0.42, 0.14, 0.08), roughness=0.5, specular=0.4, cull="disabled",
                              backlight=(0.45, 0.15, 0.05)),
    "backdrop_aqua": dict(albedo=(0.015, 0.04, 0.06), roughness=0.6),
    "ceramic_white": dict(albedo=(0.92, 0.91, 0.88), roughness=0.12, specular=0.6, clearcoat=0.5,
                          clearcoat_roughness=0.1),
    "plastic_teal": dict(albedo=(0.05, 0.33, 0.36), roughness=0.32),
    "plastic_clear": dict(albedo=(0.9, 0.95, 0.97), alpha=0.28, roughness=0.05, specular=0.6, cull="disabled",
                          transparent=True),
    "mesh_screen": dict(albedo=(0.04, 0.04, 0.045), alpha=0.6, roughness=0.7, transparent=True),
    "water_tank": dict(albedo=(0.55, 0.78, 0.74), alpha=0.1, roughness=0.02, specular=0.7, transparent=True),
    "water_still": dict(albedo=(0.45, 0.58, 0.62), alpha=0.55, roughness=0.02, specular=0.7, transparent=True),
    "light_heat": dict(albedo=(1, 0.8, 0.6), emission=(1.0, 0.5, 0.2), emission_energy=6.0, roughness=0.3),
    # ---------------------------------------------------------------- glass / light
    "glass_clear": dict(albedo=(0.85, 0.92, 0.92), alpha=0.1, roughness=0.02, specular=0.6, cull="disabled",
                        transparent=True),
    "glass_tank": dict(albedo=(0.82, 0.95, 0.93), alpha=0.07, roughness=0.01, specular=0.6, cull="disabled",
                       transparent=True),
    "light_panel": dict(albedo=(1, 1, 1), emission=(1.0, 0.95, 0.88), emission_energy=8.0, roughness=0.3),
    "light_led_cool": dict(albedo=(1, 1, 1), emission=(0.9, 0.97, 1.0), emission_energy=10.0, roughness=0.3),
    "tape": dict(albedo=(0.62, 0.47, 0.28), roughness=0.22, specular=0.6, clearcoat=0.6, clearcoat_roughness=0.1),
    "product": dict(albedo=(0.8, 0.8, 0.8), roughness=0.5),
    "screen_off": dict(albedo=(0.01, 0.01, 0.012), roughness=0.08, specular=0.6),
    # ---------------------------------------------------------------- city (tools/blender/build_city.py)
    # kit UVs: one UV unit = one 3 m module -> tiling textures use uv_m = 2/3 (2 m texture)
    "kit_plaster": dict(kit="plaster"),
    "kit_plaster_ochre": dict(kit="plaster", albedo=(1.2, 1.3, 1.08)),
    "kit_plaster_rose": dict(kit="plaster", albedo=(0.92, 0.82, 0.86)),
    "kit_objects": dict(kit="objects"),
    "kit_trim1": dict(kit="trim_01"),
    "kit_trim2": dict(kit="trim_02"),
    "city_plaster_white": dict(tex=("painted_plaster_wall", "2k"), uv_m=0.6667, albedo=(1.18, 1.16, 1.1),
                               roughness=1.0),
    "city_plaster_grey": dict(tex=("painted_plaster_wall", "2k"), uv_m=0.6667, albedo=(0.82, 0.84, 0.86),
                              roughness=1.0),
    "city_plaster_cream": dict(tex=("painted_plaster_wall", "2k"), uv_m=0.6667, albedo=(1.16, 1.06, 0.86),
                               roughness=1.0),
    "city_brick": dict(tex=("brick_wall_02", "2k"), uv_m=0.6667, aniso=True),
    "city_brick_dark": dict(tex=("brick_wall_02", "2k"), uv_m=0.6667, albedo=(0.72, 0.62, 0.58), aniso=True),
    # world-metre UVs (box projected by the builder)
    "wall_side_plaster": dict(tex=("painted_plaster_wall", "2k"), uv_m=2.0, albedo=(0.95, 0.93, 0.9)),
    "wall_side_brick": dict(tex=("brick_wall_02", "2k"), uv_m=2.0, albedo=(0.9, 0.84, 0.8)),
    "roof_gravel": dict(tex=("floor_pebbles_01", "1k"), uv_m=1.6, albedo=(0.62, 0.62, 0.62)),
    "roof_membrane": dict(tex=("concrete_floor_02", "1k"), uv_m=3.0, albedo=(0.42, 0.42, 0.44), roughness=0.85),
    "lawn": dict(tex=("leafy_grass", "1k"), uv_m=2.2, aniso=True),
    "paving_park": dict(tex=("patterned_paving", "1k"), uv_m=2.0, aniso=True),
    "granite_curb": dict(tex=("granite_tile", "1k"), uv_m=1.5, albedo=(0.9, 0.9, 0.9), aniso=True),
    "mulch": dict(tex=("aerial_wood_snips", "1k"), uv_m=0.8, albedo=(0.55, 0.45, 0.38)),
    "road_paint": dict(albedo=(0.86, 0.86, 0.82), roughness=0.72),
    "road_paint_yellow": dict(albedo=(0.85, 0.66, 0.16), roughness=0.72),
    "building_core": dict(albedo=(0.05, 0.05, 0.05), roughness=1.0),
    "awning_green": dict(albedo=(0.09, 0.26, 0.17), roughness=0.95),
    "awning_red": dict(albedo=(0.42, 0.07, 0.06), roughness=0.95),
    "awning_stripe": dict(albedo=(0.82, 0.8, 0.74), roughness=0.95),
    "stone_basin": dict(tex=("granite_tile", "1k"), uv_m=1.2, albedo=(0.85, 0.84, 0.8)),
}


def color(c, a=1.0):
    return f"Color({c[0]}, {c[1]}, {c[2]}, {a})"


def write(name, d):
    ext, lines = [], []
    if "gen" in d:
        for key, kind in (("albedo_texture", "diff"), ("normal_texture", "nor_gl"), ("orm_texture", "arm")):
            ext.append((key, GEN.format(n=d["gen"], k=kind)))
    if "kit" in d:
        for key, kind in (("albedo_texture", "diff"), ("normal_texture", "nor_gl"), ("orm_texture", "arm")):
            ext.append((key, KIT.format(p=d["kit"], k=kind, e=KIT_EXT.get((d["kit"], kind), "jpg"))))
    if d.get("sign"):
        ext.append(("albedo_texture", "res://assets/textures/generated/city/shop_signs.png"))
    if "tex" in d:
        tn, res = d["tex"]
        for key, kind in (("albedo_texture", "diff"), ("normal_texture", "nor_gl"), ("orm_texture", "arm")):
            path = TEX.format(n=tn, k=kind, r=res)
            if os.path.exists(os.path.join(ROOT, path[6:])):
                ext.append((key, path))
    rtype = "ORMMaterial3D" if any(k == "orm_texture" for k, _ in ext) else "StandardMaterial3D"
    lines.append(f'resource_name = "{name}"')
    if d.get("transparent"):
        lines.append("transparency = 1")
        lines.append("depth_draw_mode = 0")
    if "alpha_scissor" in d:
        lines.append("transparency = 2")
        lines.append(f"alpha_scissor_threshold = {d['alpha_scissor']}")
    if d.get("cull") == "disabled":
        lines.append("cull_mode = 2")
    lines.append(f"albedo_color = {color(d.get('albedo', (1, 1, 1)), d.get('alpha', 1.0))}")
    for i, (key, _) in enumerate(ext):
        lines.append(f'{key} = ExtResource("{i + 1}")')
        if key == "normal_texture":
            lines.insert(len(lines) - 1, "normal_enabled = true")
    if "metallic" in d:
        lines.append(f"metallic = {d['metallic']}")
    if "specular" in d:
        lines.append(f"metallic_specular = {d['specular']}")
    if "roughness" in d:
        lines.append(f"roughness = {d['roughness']}")
    if "clearcoat" in d:
        lines += ["clearcoat_enabled = true", f"clearcoat = {d['clearcoat']}",
                  f"clearcoat_roughness = {d['clearcoat_roughness']}"]
    if "anisotropy" in d:
        lines += ["anisotropy_enabled = true", f"anisotropy = {d['anisotropy']}"]
    if "backlight" in d:
        lines += ["backlight_enabled = true", f"backlight = {color(d['backlight'])}"]
    if "emission" in d:
        lines += ["emission_enabled = true", f"emission = {color(d['emission'])}",
                  f"emission_energy_multiplier = {d.get('emission_energy', 1.0)}"]
    if "uv_m" in d:
        s = round(1.0 / d["uv_m"], 5)
        lines.append(f"uv1_scale = Vector3({s}, {s}, {s})")
    if d.get("aniso") or "tex" in d or "gen" in d or "kit" in d:
        lines.append("texture_filter = 5")
    head = f'[gd_resource type="{rtype}" format=3]\n\n'
    for i, (_, path) in enumerate(ext):
        head += f'[ext_resource type="Texture2D" path="{path}" id="{i + 1}"]\n'
    out = head + ("\n" if ext else "") + "[resource]\n" + "\n".join(lines) + "\n"
    with open(os.path.join(OUT, f"{name}.tres"), "w") as f:
        f.write(out)


def main():
    os.makedirs(OUT, exist_ok=True)
    for n, d in MATERIALS.items():
        write(n, d)
    print(f"{len(MATERIALS)} materials written to {os.path.relpath(OUT, ROOT)}")


if __name__ == "__main__":
    main()
