"""Shared helpers for Petishop's procedural Blender builders (Blender 5.x / bpy).

Conventions
-----------
* All builder code is written in **Godot coordinates** (metres, +Y up, -Z = street).
  ``g(x, y, z)`` converts to Blender (Z-up): Bx = x, By = -z, Bz = y. The glTF
  exporter converts back, so positions match 1:1 in Godot.
* Materials are slots named ``M_<library_name>``; the Godot import plugin swaps
  them for ``res://assets/materials/<library_name>.tres``.
* UVs are generated in world metres (box projection) so tiling PBR textures
  keep a constant texel density; the Godot material sets ``uv1_scale``.
* Hard-surface parts get small bevels + weighted normals so edges catch light
  instead of looking like CG primitives.
"""
import math
import os

import bpy  # must be imported before bmesh (bpy module build)
import bmesh
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


# --------------------------------------------------------------------------- scene
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def g(x, y, z):
    return Vector((x, -z, y))


def collection(name):
    c = bpy.data.collections.get(name)
    if c is None:
        c = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(c)
    return c


# --------------------------------------------------------------------------- materials
_DEBUG_COLORS = {}


def mat(name, color=(0.6, 0.6, 0.6, 1.0)):
    full = f"M_{name}"
    m = bpy.data.materials.get(full)
    if m is None:
        m = bpy.data.materials.new(full)
        m.diffuse_color = color
        _DEBUG_COLORS[name] = color
    return m


def _slot(obj, material):
    for i, s in enumerate(obj.data.materials):
        if s == material:
            return i
    obj.data.materials.append(material)
    return len(obj.data.materials) - 1


# --------------------------------------------------------------------------- geometry
def new_obj(name, bm, coll=None):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    (coll or bpy.context.scene.collection).objects.link(ob)
    return ob


def bm_box(bm, gmin, gmax, mat_index=0):
    """Axis-aligned box in Godot coords. Returns the new faces."""
    x0, y0, z0 = gmin
    x1, y1, z1 = gmax
    corners = [g(x, y, z) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)]
    v = [bm.verts.new(c) for c in corners]
    # index = xi*4 + yi*2 + zi
    quads = [
        (0, 1, 3, 2), (4, 6, 7, 5),  # -x, +x
        (0, 4, 5, 1), (2, 3, 7, 6),  # -y, +y
        (0, 2, 6, 4), (1, 5, 7, 3),  # -z, +z
    ]
    faces = []
    for q in quads:
        f = bm.faces.new([v[i] for i in q])
        f.material_index = mat_index
        faces.append(f)
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    return faces


def bm_cylinder(bm, center, radius, height, axis="y", segments=16, mat_index=0, cap=True):
    """Cylinder in Godot coords along an axis, ``center`` = centre of the base."""
    c = Vector(center)
    ring0, ring1 = [], []
    for i in range(segments):
        a = 2 * math.pi * i / segments
        ca, sa = math.cos(a) * radius, math.sin(a) * radius
        if axis == "y":
            p0, p1 = (c.x + ca, c.y, c.z + sa), (c.x + ca, c.y + height, c.z + sa)
        elif axis == "x":
            p0, p1 = (c.x, c.y + ca, c.z + sa), (c.x + height, c.y + ca, c.z + sa)
        else:
            p0, p1 = (c.x + ca, c.y + sa, c.z), (c.x + ca, c.y + sa, c.z + height)
        ring0.append(bm.verts.new(g(*p0)))
        ring1.append(bm.verts.new(g(*p1)))
    faces = []
    for i in range(segments):
        j = (i + 1) % segments
        f = bm.faces.new((ring0[i], ring0[j], ring1[j], ring1[i]))
        f.material_index = mat_index
        f.smooth = True
        faces.append(f)
    if cap:
        for ring in (ring0, ring1):
            f = bm.faces.new(ring)
            f.material_index = mat_index
            faces.append(f)
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    return faces


def box_obj(name, gmin, gmax, material, coll=None, bevel=0.0, uv_scale=1.0):
    bm = bmesh.new()
    bm_box(bm, gmin, gmax)
    ob = new_obj(name, bm, coll)
    ob.data.materials.append(material)
    if bevel > 0:
        bevel_obj(ob, bevel)
    world_uv(ob, uv_scale)
    return ob


def bevel_obj(ob, width, segments=2, angle_deg=40):
    """Bevel sharp edges (real geometry, exported) + weighted normals look."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    edges = [e for e in bm.edges if e.is_manifold and e.calc_face_angle(0) > math.radians(angle_deg)]
    if edges:
        bmesh.ops.bevel(bm, geom=edges, offset=width, segments=segments, profile=0.5,
                        affect="EDGES", clamp_overlap=True)
    bm.to_mesh(ob.data)
    bm.free()
    shade_auto(ob)


def shade_auto(ob, angle_deg=35):
    for p in ob.data.polygons:
        p.use_smooth = True
    # Split normals on hard edges (Blender 4.1+ uses sharp edges instead of autosmooth)
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    for e in bm.edges:
        if e.is_manifold and e.calc_face_angle(0) > math.radians(angle_deg):
            e.smooth = False
        elif not e.is_manifold:
            e.smooth = False
    bm.to_mesh(me)
    bm.free()


def world_uv(ob, scale=1.0, layer="UVMap"):
    """Box-project UVs in world metres (after object transform)."""
    me = ob.data
    if not me.uv_layers:
        me.uv_layers.new(name=layer)
    uv = me.uv_layers.active.data
    mw = ob.matrix_world
    nm = mw.to_3x3().inverted().transposed()
    for poly in me.polygons:
        n = (nm @ poly.normal).normalized()
        ax = max(range(3), key=lambda i: abs(n[i]))
        for li in poly.loop_indices:
            co = mw @ me.vertices[me.loops[li].vertex_index].co
            # Godot-space axes for intuitive orientation (u along x / z, v up)
            gx, gy, gz = co.x, co.z, -co.y
            if ax == 2:      # Blender Z = Godot Y (floor/ceiling)
                u, v = gx, gz
            elif ax == 0:    # Blender X = Godot X (walls facing x)
                u, v = gz * (1 if n[0] < 0 else -1), gy
            else:            # Blender Y = Godot -Z (walls facing z)
                u, v = gx * (1 if n[1] < 0 else -1), gy
            uv[li].uv = (u * scale, v * scale)


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    return ob


def set_origin(ob, gpoint):
    """Move object origin to a Godot-space point without moving geometry."""
    p = g(*gpoint)
    ob.data.transform(Matrix.Translation(-(p - ob.location)))
    ob.location = p


# --------------------------------------------------------------------------- export
def triangulate_ngons(ob):
    """N-gons (from bevels/booleans) -> tris so MikkTSpace tangents are exact."""
    if ob.type != "MESH":
        return
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons, quad_method="BEAUTY", ngon_method="BEAUTY")
        bm.to_mesh(ob.data)
    bm.free()


def export_glb(path, objs=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs or bpy.context.scene.objects:
        triangulate_ngons(o)
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_tangents=True,
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
    )
    print("exported", os.path.relpath(path, ROOT))
