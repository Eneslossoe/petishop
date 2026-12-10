"""Facade kit helpers for the city builder (tools/blender/build_city.py).

Loads Poly Haven's CC0 "modular_urban_apartments_facade" kit (cached glTF) and
assembles buildings by copying its pieces into one mesh per building.

Kit conventions (Blender space, as authored):
  * a wall module is 3 m wide x 3 m tall; its origin is the bottom-RIGHT corner
    seen from outside; the piece spans local x in [-3, 0], z in [0, 3]
  * the outside of the facade faces local -Y
  * windows / doors share the origin of the wall piece they belong to
Pieces are decimated once on load (the plaster walls carry micro-displacement
that the normal map already shows) so whole streets stay mobile-friendly.
"""
import math
import os

import bpy  # noqa: F401  (before bmesh)
import bmesh
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
KIT_GLTF = os.path.join(ROOT, "tools", "_cache", "polyhaven", "models",
                        "modular_urban_apartments_facade", "modular_urban_apartments_facade.gltf")

# glass gets the interior-mapping window shader in Godot (assets/materials/window_interior.tres)
GLASS = "modular_urban_apartments_facade_glass"
_P = "modular_urban_apartments_facade_"
RENAME = {GLASS: "M_window_interior", _P + "plaster": "M_kit_plaster", _P + "objects": "M_kit_objects",
          _P + "trim_01": "M_kit_trim1", _P + "trim_02": "M_kit_trim2"}

# decimation target (triangles) per piece family
TRI_TARGET = {"wall_": 170, "door_": 360, "window_": 240, "crown_": 140, "base_": 40,
              "dado_": 40, "cornice_": 40}

PARTS = {}      # name -> bpy.types.Mesh (decimated, origin-relative)


def _decimate(ob, target):
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    if tris <= target:
        return
    mod = ob.modifiers.new("dec", "DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = max(0.02, target / tris)
    mod.use_collapse_triangulate = True
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.ops.object.modifier_apply(modifier=mod.name)


def load(decimate=True):
    """Import the kit into a hidden collection and fill PARTS."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=KIT_GLTF)
    new = [o for o in bpy.data.objects if o not in before]
    for o in new:
        if o.type != "MESH":
            continue
        # bake the object's rotation/scale (not location) into the mesh
        m = o.matrix_world.copy()
        rs = m.to_3x3().to_4x4()
        o.data.transform(rs)
        o.matrix_world = Matrix.Translation(m.to_translation())
        if decimate:
            for pre, t in TRI_TARGET.items():
                if o.name.startswith(pre):
                    _decimate(o, t)
                    break
        # swap kit materials for library slots (M_<name> -> res://assets/materials/<name>.tres)
        for i, m in enumerate(o.data.materials):
            if m and m.name in RENAME:
                tgt = bpy.data.materials.get(RENAME[m.name])
                if tgt is None:
                    tgt = bpy.data.materials.new(RENAME[m.name])
                o.data.materials[i] = tgt
        name = o.name.split(".")[0]
        PARTS[name] = o.data
    for o in new:
        bpy.data.objects.remove(o)
    return PARTS


class Building:
    """Collects kit pieces (and extra bmesh geometry) into one mesh object."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []          # bpy materials, slot order

    def _slot(self, mat):
        if mat not in self.mats:
            self.mats.append(mat)
        return self.mats.index(mat)

    def add(self, part, matrix, wall_mat=None):
        """wall_mat: library slot name (e.g. "M_city_brick") replacing the kit plaster."""
        me = PARTS[part]
        tmp = me.copy()
        tmp.transform(matrix)
        swap = bpy.data.materials.get(wall_mat) if wall_mat else None
        remap = [self._slot(swap if (swap and m and m.name == "M_kit_plaster") else m) for m in me.materials]
        idx = [0] * len(tmp.polygons)
        tmp.polygons.foreach_get("material_index", idx)
        tmp.polygons.foreach_set("material_index", [remap[i] if i < len(remap) else 0 for i in idx])
        self.bm.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)

    def add_mesh(self, me, matrix=Matrix()):
        """Append a whole mesh (own materials) at a transform."""
        tmp = me.copy()
        tmp.transform(matrix)
        remap = [self._slot(m) for m in me.materials] or [0]
        idx = [0] * len(tmp.polygons)
        tmp.polygons.foreach_get("material_index", idx)
        tmp.polygons.foreach_set("material_index", [remap[min(i, len(remap) - 1)] for i in idx])
        self.bm.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)

    def done(self, coll=None):
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(m)
        ob = bpy.data.objects.new(self.name, me)
        (coll or bpy.context.scene.collection).objects.link(ob)
        return ob


def frame(origin_g, facing):
    """Matrix placing a kit piece: origin in Godot coords (x, y, z), facing one of
    '-z' (toward the main street from the store side... i.e. outward -Z),
    '+z', '-x', '+x' (the direction the facade's outside looks, Godot space).
    The returned matrix maps kit-local Blender coords to Blender world."""
    # kit outward = Blender -Y = Godot +Z. Rotation about Blender Z.
    ang = {"+z": 0.0, "-z": math.pi, "+x": math.pi / 2, "-x": -math.pi / 2}[facing]
    x, y, z = origin_g
    return Matrix.Translation(Vector((x, -z, y))) @ Matrix.Rotation(ang, 4, "Z")


def right_of(facing):
    """Godot-space unit vector pointing to the facade's right, seen from outside."""
    return {"+z": (1, 0, 0), "-z": (-1, 0, 0), "+x": (0, 0, -1), "-x": (0, 0, 1)}[facing]


class Instances:
    """Records kit pieces instead of baking them: Godot draws each piece type with a
    MultiMesh (geometry stored once, ~100 draw calls for the whole district)."""

    def __init__(self):
        self.items = []         # (part, wall_material_or_None, blender_matrix)

    def add(self, part, matrix, wall_mat=None):
        me = PARTS[part]
        has_plaster = any(m and m.name == "M_kit_plaster" for m in me.materials)
        self.items.append((part, wall_mat if (wall_mat and has_plaster) else None, matrix.copy()))


# Blender (Z up) -> Godot (Y up): (x, y, z) -> (x, z, -y)
_C = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))


def to_godot(mb):
    """Godot Transform3D (basis columns x, y, z then origin) for a Blender matrix."""
    t = _C @ mb @ _C.inverted()
    cols = []
    for c in range(3):
        cols += [round(t[0][c], 5), round(t[1][c], 5), round(t[2][c], 5)]
    cols += [round(t[0][3], 4), round(t[1][3], 4), round(t[2][3], 4)]
    return cols


def export_parts(path, names):
    """One object per used piece at the origin (kit-local geometry)."""
    objs = []
    for n in sorted(names):
        ob = bpy.data.objects.new(n, PARTS[n])
        bpy.context.scene.collection.objects.link(ob)
        objs.append(ob)
    return objs
