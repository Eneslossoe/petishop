"""Build the customer characters -> assets/characters/humans/<name>.glb

    python3 tools/blender/build_humans.py <mpfb2_src_dir> [system_assets.zip] [name ...]

Uses MPFB2 (MakeHuman for Blender, code GPL, *assets CC0*) as a library:
  * <mpfb2_src_dir>: the "src" folder of a checkout of github.com/makehumancommunity/mpfb2
  * system_assets.zip: the CC0 "makehuman_system_assets" pack
    (files.makehumancommunity.org/asset_packs/makehuman_system_assets/), unpacked into
    MPFB's user data folder on the first run.
Only the generated meshes / textures (CC0 MakeHuman assets) end up in the game.

Each character gets the "game_engine" rig, MakeHuman skin / eyes / brows / lashes /
hair / clothes / shoes, the body hidden under clothing removed, textures reduced to
1K WebP, and the procedural animation set from human_anim.py.
"""
import importlib
import math
import os
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bpy  # noqa: E402

import human_anim  # noqa: E402
import lib  # noqa: E402

OUT = os.path.join(lib.ROOT, "assets", "characters", "humans")

# gender 0 = female, 1 = male; age 0.5 = 25 y, 0.62 ~ 40 y, 0.7 ~ 51 y, 0.88 ~ 74 y
CHARACTERS = {
    "m_young_light": dict(
        macro=dict(gender=1.0, age=0.5, muscle=0.55, weight=0.5, height=0.62, proportions=0.6, race="caucasian"),
        skin="young_caucasian_male", hair="short02", brows="eyebrow001", lashes="eyelashes01",
        clothes=["male_casualsuit03", "shoes02"]),
    "f_young_light": dict(
        macro=dict(gender=0.0, age=0.46, muscle=0.5, weight=0.45, height=0.55, proportions=0.65, race="caucasian"),
        skin="young_caucasian_female", hair="ponytail01", brows="eyebrow009", lashes="eyelashes02",
        clothes=["female_casualsuit01", "shoes02"], style=dict(hip_sway=0.028, step_width=0.07, arm_swing=11)),
    "m_middle_dark": dict(
        macro=dict(gender=1.0, age=0.64, muscle=0.55, weight=0.66, height=0.58, proportions=0.55, race="african"),
        skin="middleage_african_male", hair="short04", brows="eyebrow003", lashes="eyelashes01",
        clothes=["male_casualsuit05", "shoes03"], style=dict(arm_out=3.0)),
    "f_middle_asian": dict(
        macro=dict(gender=0.0, age=0.66, muscle=0.45, weight=0.55, height=0.42, proportions=0.6, race="asian"),
        skin="middleage_asian_female", hair="bob02", brows="eyebrow010", lashes="eyelashes03",
        clothes=["female_casualsuit02", "shoes04"], style=dict(hip_sway=0.025, step_width=0.075, speed=0.96)),
    "m_old_light": dict(
        macro=dict(gender=1.0, age=0.88, muscle=0.4, weight=0.6, height=0.5, proportions=0.5, race="caucasian"),
        skin="old_caucasian_male", hair="short01", hair_grey=0.85, brows="eyebrow004", lashes="eyelashes01",
        clothes=["male_casualsuit01", "shoes05"],
        style=dict(speed=0.86, arm_swing=8.0, lean=5.5, bounce=0.7, stand_width=0.13)),
    "f_young_dark": dict(
        macro=dict(gender=0.0, age=0.5, muscle=0.55, weight=0.48, height=0.6, proportions=0.7, race="african"),
        skin="young_african_female", hair="afro01", brows="eyebrow011", lashes="eyelashes04",
        clothes=["female_sportsuit01", "shoes05"], style=dict(hip_sway=0.027, step_width=0.072, arm_swing=12)),
    "m_young_asian": dict(
        macro=dict(gender=1.0, age=0.47, muscle=0.5, weight=0.45, height=0.5, proportions=0.55, race="asian"),
        skin="young_asian_male", hair="short03", brows="eyebrow002", lashes="eyelashes01",
        clothes=["male_casualsuit02", "shoes02"], style=dict(arm_swing=14)),
    "f_old_light": dict(
        macro=dict(gender=0.0, age=0.86, muscle=0.4, weight=0.62, height=0.4, proportions=0.5, race="caucasian"),
        skin="old_caucasian_female", hair="bob01", hair_grey=0.9, brows="eyebrow012", lashes="eyelashes02",
        clothes=["female_elegantsuit01", "shoes01"],
        style=dict(speed=0.84, arm_swing=7.0, lean=5.0, bounce=0.7, step_width=0.08, arm_out=2.0)),
    "m_middle_light": dict(
        macro=dict(gender=1.0, age=0.7, muscle=0.6, weight=0.72, height=0.66, proportions=0.5, race="caucasian"),
        skin="middleage_caucasian_male", hair="short02", brows="eyebrow005", lashes="eyelashes01",
        clothes=["male_worksuit01", "shoes03"], style=dict(arm_out=4.0, step_width=0.095)),
    "f_middle_dark": dict(
        macro=dict(gender=0.0, age=0.62, muscle=0.5, weight=0.58, height=0.52, proportions=0.6, race="african"),
        skin="middleage_african_female", hair="braid01", brows="eyebrow008", lashes="eyelashes03",
        clothes=["female_casualsuit01", "shoes03"], style=dict(hip_sway=0.026, step_width=0.075)),
}

TEX_MAX = 1024
EYE_TEX = 256


# ----------------------------------------------------------------------- MPFB setup
def _mod(suffix, key):
    for m in list(sys.modules):
        if m.endswith(suffix):
            return getattr(importlib.import_module(m), key)
    raise ImportError(suffix)


def setup_mpfb(src, assets_zip=None):
    ext = bpy.utils.user_resource("EXTENSIONS", path="user_default", create=True)
    link = os.path.join(ext, "mpfb")
    if not os.path.exists(link):
        os.symlink(os.path.join(src, "mpfb"), link)
    bpy.ops.preferences.addon_enable(module="bl_ext.user_default.mpfb")
    data = os.path.join(os.path.dirname(ext), ".user", "user_default", "mpfb", "data")
    if assets_zip and not os.path.isdir(os.path.join(data, "skins")):
        os.makedirs(data, exist_ok=True)
        with zipfile.ZipFile(assets_zip) as z:
            z.extractall(data)
    g = globals()
    g["HumanService"] = _mod("mpfb.services.humanservice", "HumanService")
    g["AssetService"] = _mod("mpfb.services.assetservice", "AssetService")
    g["ExportService"] = _mod("mpfb.services.exportservice", "ExportService")
    g["ObjectService"] = _mod("mpfb.services.objectservice", "ObjectService")


def asset(sub, name):
    p = AssetService.find_asset_absolute_path(name, asset_subdir=sub)  # noqa: F821
    if p is None:
        raise FileNotFoundError(f"{sub}/{name}")
    return p


# ----------------------------------------------------------------------- build
def create(spec):
    """Make the MakeHuman character described by spec, baked for export: returns the
    armature ("Rig") with the meshes parented to it."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m = dict(spec["macro"])
    race = m.pop("race")
    m.update(cupsize=0.5, firmness=0.5)
    m["race"] = {r: (1.0 if r == race else 0.0) for r in ("african", "asian", "caucasian")}
    bm = HumanService.create_human(macro_detail_dict=m)  # noqa: F821
    HumanService.set_character_skin(asset("skins", spec["skin"] + ".mhmat"), bm, skin_type="GAMEENGINE")  # noqa: F821
    HumanService.add_builtin_rig(bm, "game_engine")  # noqa: F821
    parts = [("eyes", "low-poly.mhclo", "Eyes"),
             ("eyebrows", spec["brows"] + ".mhclo", "Eyebrows"),
             ("eyelashes", spec["lashes"] + ".mhclo", "Eyelashes"),
             ("hair", spec["hair"] + ".mhclo", "Hair")]
    parts += [("clothes", c + ".mhclo", "Clothes") for c in spec["clothes"]]
    hair_obj = None
    for sub, f, kind in parts:
        o = HumanService.add_mhclo_asset(asset(sub, f), bm, asset_type=kind,  # noqa: F821
                                         material_type="GAMEENGINE", subdiv_levels=0)
        if kind == "Hair":
            hair_obj = o
    hair_name = hair_obj.name if hair_obj else None
    root = ExportService.create_character_copy(bm, name_suffix="_x")  # noqa: F821
    xb = ObjectService.find_object_of_type_amongst_nearest_relatives(root, "Basemesh")  # noqa: F821
    ExportService.bake_modifiers_remove_helpers(xb, bake_masks=True, bake_subdiv=True,  # noqa: F821
                                                remove_helpers=True, also_proxy=True)
    # keep only the export copy
    keep = {root} | set(root.children_recursive)
    for o in list(bpy.data.objects):
        if o not in keep:
            bpy.data.objects.remove(o, do_unlink=True)
    for o in keep:
        if o.name.endswith("_x"):
            o.name = o.name[:-2]
    root.name = "Rig"
    root.data.name = "Rig"
    for o in root.children:
        if o.type == "MESH":
            # vertex groups other than bones only bloat the file
            bones = {b.name for b in root.data.bones}
            for vg in list(o.vertex_groups):
                if vg.name not in bones:
                    o.vertex_groups.remove(vg)
            if o.data.shape_keys:
                # bake the body morphs (MakeHuman macro targets) into the mesh
                bpy.context.view_layer.objects.active = o
                for x in bpy.context.view_layer.objects:
                    x.select_set(x == o)
                bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
    if spec.get("hair_grey") and hair_name:
        h = bpy.data.objects.get(hair_name)
        if h:
            _grey_hair(h, spec["hair_grey"])
    _trim_shoes(root)
    _fix_materials(root)
    _remove_logos()
    _shrink_textures()
    return root


def build(name, spec):
    root = create(spec)
    keep = {root} | set(root.children_recursive)
    acts, skel = human_anim.animate(root, spec.get("style"))
    # feet on the floor: shoe soles at y = 0 in Godot
    root.location.z = -skel.sole
    path = os.path.join(OUT, f"{name}.glb")
    bpy.ops.object.select_all(action="DESELECT")
    for o in keep:
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True,
        export_image_format="WEBP", export_image_quality=82,
        export_animations=True, export_animation_mode="NLA_TRACKS",
        export_force_sampling=False, export_optimize_animation_size=True,
        export_def_bones=False, export_rest_position_armature=True,
        export_skins=True, export_morph=False, export_yup=True, export_apply=False)
    tris = 0
    for o in keep:
        if o.type == "MESH":
            o.data.calc_loop_triangles()
            tris += len(o.data.loop_triangles)
    print(f"{name}: {os.path.getsize(path) / 1e6:.1f} MB, {len(acts)} clips, tris={tris}", flush=True)
    return path


def _grey_hair(obj, amount):
    """Desaturate + lighten the hair texture (older characters)."""
    import numpy as np
    for slot in obj.material_slots:
        mat = slot.material
        if not mat or not mat.node_tree:
            continue
        for n in mat.node_tree.nodes:
            if n.type == "TEX_IMAGE" and n.image and n.image.channels >= 3 and "normal" not in n.image.name.lower():
                img = n.image.copy()
                img.name = n.image.name + "_grey"
                px = np.array(img.pixels[:], dtype=np.float32).reshape(-1, img.channels)
                lum = px[:, 0] * 0.3 + px[:, 1] * 0.59 + px[:, 2] * 0.11
                grey = np.clip(0.42 + lum * 1.35, 0, 1)
                for c in range(3):
                    px[:, c] = px[:, c] * (1 - amount) + grey * amount * (0.97 + 0.03 * c)
                img.pixels[:] = px.ravel()
                img.pack()
                n.image = img


# Some stock MakeHuman t-shirts carry the MakeHuman logo on the chest. The game uses no real
# brands, so the logo is painted out with fabric copied from the logo-free back panel.
# (centre u, centre v from the top, radius, source shift in u), all normalised.
LOGO_PATCHES = {
    "female_casualsuit01_diffuse": (0.791, 0.215, 0.12, -0.49),
    "female_casualsuit02_diffuse": (0.791, 0.219, 0.12, -0.49),
    "male_casualsuit02_diffuse": (0.5625, 0.152, 0.10, -0.43),
}


def _trim_shoes(root):
    """Shoe collars (and the socks some shoes carry) poke through tight trouser hems.
    The part of a shoe that sits inside long trousers is never seen: delete it."""
    import bmesh
    meshes = [o for o in root.children if o.type == "MESH"]
    shoes = [o for o in meshes if "shoe" in o.name.lower()]
    skip = ("shoe", "eye", "brow", "lash", "hair", "low-poly", "ponytail", "bob0", "braid", "short0", "afro")
    clothes = [o for o in meshes if o.name != "Human" and not any(k in o.name.lower() for k in skip)]
    hem = None
    for o in clothes:
        zs = [(o.matrix_world @ v.co).z for v in o.data.vertices]
        if zs and min(zs) < 0.2:   # reaches the ankle: long trousers / leggings
            hem = min(zs) if hem is None else min(hem, min(zs))
    if hem is None:
        return
    cut = hem + 0.02
    for o in shoes:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        mw = o.matrix_world
        dead = [v for v in bm.verts if (mw @ v.co).z > cut]
        bmesh.ops.delete(bm, geom=dead, context="VERTS")
        bm.to_mesh(o.data)
        bm.free()
        print(f"  {o.name}: trimmed {len(dead)} verts above {cut:.3f}", flush=True)


def _box_blur(a, r):
    import numpy as np
    for ax in (0, 1):
        pad = [(r + 1, r) if i == ax else (0, 0) for i in range(2)]
        c = np.cumsum(np.pad(a, pad, mode="edge"), axis=ax)
        a = (c[2 * r + 1:] - c[:-2 * r - 1]) if ax == 0 else (c[:, 2 * r + 1:] - c[:, :-2 * r - 1])
        a = a / (2 * r + 1)
    return a


def _remove_logos():
    import numpy as np
    for img in list(bpy.data.images):
        key = os.path.splitext(os.path.basename(img.filepath or img.name))[0]
        spec = LOGO_PATCHES.get(key)
        if spec is None or img.size[0] == 0:
            continue
        cu, cv, rad, dx = spec
        w, h = img.size
        ch = img.channels
        px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, ch)[::-1]  # top row first
        yy, xx = np.mgrid[0:h, 0:w]
        circ = ((xx - cu * w) ** 2 + (yy - cv * h) ** 2) < (rad * w) ** 2
        # the shirt is blue; the logo is orange and light grey (red >= blue)
        logo = circ & (px[..., 0] > px[..., 2] * 0.8)
        m = _box_blur(logo.astype(np.float32), max(1, int(0.006 * w))) > 0.01
        m = np.clip(_box_blur(m.astype(np.float32), max(1, int(0.004 * w))) * 1.5, 0, 1)[..., None]
        src = np.roll(px, int(round(-dx * w)), axis=1)
        out = px * (1 - m) + src * m
        if ch == 4:
            out[..., 3] = px[..., 3]
        img.pixels[:] = out[::-1].ravel()
        img.pack()
        print(f"  logo removed from {key}", flush=True)


def _fix_materials(root):
    """glTF-friendly materials: hair / brows / lashes alpha-blended, skin a touch glossier."""
    for o in root.children:
        if o.type != "MESH":
            continue
        for slot in o.material_slots:
            mat = slot.material
            if not mat or not mat.node_tree:
                continue
            bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
            if bsdf is None:
                continue
            lname = (o.name + mat.name).lower()
            transparent = any(k in lname for k in ("hair", "brow", "lash", "afro", "bob", "braid",
                                                   "ponytail", "short0", "long0"))
            if transparent:
                if hasattr(mat, "surface_render_method"):
                    mat.surface_render_method = "BLENDED"
            else:
                # opaque surfaces: drop texture alpha so glTF exports alphaMode OPAQUE
                a = bsdf.inputs["Alpha"]
                for link in list(a.links):
                    mat.node_tree.links.remove(link)
                a.default_value = 1.0
                if hasattr(mat, "surface_render_method"):
                    mat.surface_render_method = "DITHERED"
            if o.name in ("Human", "Human_x") or "body" in mat.name.lower():
                bsdf.inputs["Roughness"].default_value = 0.52


def _shrink_textures():
    for img in bpy.data.images:
        if img.size[0] == 0:
            continue
        cap = EYE_TEX if "eye" in img.name.lower() and "brow" not in img.name.lower() and "lash" not in img.name.lower() else TEX_MAX
        if max(img.size) > cap:
            img.scale(cap, cap)
            img.pack()


def lineup(paths, out_png):
    """Cycles lineup of the exported characters (QA)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    for i, p in enumerate(paths):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=p)
        for o in set(bpy.data.objects) - before:
            if o.parent is None:
                o.location.x += (i - (len(paths) - 1) / 2) * 0.75
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 24
    sc.cycles.use_denoising = True
    sc.render.resolution_x, sc.render.resolution_y = 260 * len(paths), 620
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.6, 0.62, 0.66, 1)
    sc.world = w
    sc.view_settings.view_transform = "AgX"
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(50), 0, math.radians(25))
    sc.collection.objects.link(sun)
    cd = bpy.data.cameras.new("c")
    cd.type = "ORTHO"
    cd.ortho_scale = 0.75 * len(paths) + 0.2
    cam = bpy.data.objects.new("c", cd)
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.location = (0, -8, 0.9)
    cam.rotation_euler = (math.radians(90), 0, 0)
    sc.render.filepath = out_png
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    args = sys.argv[1:]
    if not args:
        sys.exit(__doc__)
    src = args.pop(0)
    zip_path = args.pop(0) if args and args[0].endswith(".zip") else None
    names = args or list(CHARACTERS)
    setup_mpfb(src, zip_path)
    os.makedirs(OUT, exist_ok=True)
    done = [build(n, CHARACTERS[n]) for n in names]
    if os.environ.get("LINEUP"):
        lineup(done, os.environ["LINEUP"])
