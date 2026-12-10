"""Shared building blocks for the procedural animals (tools/blender/build_animals.py).

Geometry is authored in Blender space with the animal facing -Y (it faces +Z in Godot,
like the customers), +Z up, left = +X. Sizes are real-world metres.

  loft()        a closed tube through cross-sections along a spine (bodies, heads,
                limbs, tails), UV-mapped for side-on painting: u along the length, v
                around the section from the top (0) to the bottom (1), both flanks
                sharing the same texels
  plate()       a thin double-sided membrane from a 2D outline (fins, ears, wings)
  Atlas         numpy texture painter: every part owns a rectangle of the atlas and
                paints it with a function of its own (t, s) coordinates
"""
import math
import os

import bpy
import bmesh
import numpy as np
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


# ----------------------------------------------------------------------------- math
def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def noise2(u, v, scale, seed=0, octaves=4):
    """Cheap value noise (tileable enough for painting), u/v arrays in [0,1]."""
    rng = np.random.default_rng(seed)
    out = np.zeros_like(u, dtype=np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        n = int(scale * (2 ** o)) + 2
        grid = rng.random((n + 1, n + 1)).astype(np.float32)
        x = np.clip(u, 0, 1) * n
        y = np.clip(v, 0, 1) * n
        x0 = np.floor(x).astype(int).clip(0, n - 1)
        y0 = np.floor(y).astype(int).clip(0, n - 1)
        fx = x - x0
        fy = y - y0
        fx = fx * fx * (3 - 2 * fx)
        fy = fy * fy * (3 - 2 * fy)
        a = grid[y0, x0]
        b = grid[y0, x0 + 1]
        c = grid[y0 + 1, x0]
        d = grid[y0 + 1, x0 + 1]
        out += amp * (a * (1 - fx) * (1 - fy) + b * fx * (1 - fy) + c * (1 - fx) * fy + d * fx * fy)
        tot += amp
        amp *= 0.5
    return out / tot


def hex_scales(x, y, size):
    """Scale pattern: 0 at scale centres .. 1 at the overlapping edges (x, y in metres)."""
    sx = size
    sy = size * 0.866
    row = np.floor(y / sy)
    xo = x / sx + 0.5 * (row % 2)
    cx = (np.floor(xo) + 0.5)
    dx = xo - cx
    dy = y / sy - (row + 0.5)
    d = np.sqrt(dx * dx + (dy * 1.15) ** 2)
    # scales overlap toward the tail: shade the trailing edge
    return np.clip(d * 1.6 + dx * 0.4, 0.0, 1.0)


# ----------------------------------------------------------------------------- atlas
class Atlas:
    """RGBA float texture painted per region; regions are (u0, v0, u1, v1) in 0..1 with
    v measured from the top of the image."""

    def __init__(self, w, h, base=(0.5, 0.5, 0.5, 1.0)):
        self.w, self.h = w, h
        self.px = np.zeros((h, w, 4), dtype=np.float32)
        self.px[:] = base
        self.rough = np.full((h, w), 0.5, dtype=np.float32)

    def region(self, rect, fn):
        """fn(t, s) -> (rgb[...,3], alpha[...], roughness[...]) over the rectangle,
        t across (u), s down (v), both 0..1."""
        u0, v0, u1, v1 = rect
        x0, x1 = int(u0 * self.w), int(math.ceil(u1 * self.w))
        y0, y1 = int(v0 * self.h), int(math.ceil(v1 * self.h))
        ys, xs = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        t = (xs + 0.5 - u0 * self.w) / ((u1 - u0) * self.w)
        s = (ys + 0.5 - v0 * self.h) / ((v1 - v0) * self.h)
        rgb, a, r = fn(t, s)
        self.px[y0:y1, x0:x1, :3] = np.clip(rgb, 0, 1)
        self.px[y0:y1, x0:x1, 3] = np.clip(a, 0, 1)
        self.rough[y0:y1, x0:x1] = np.clip(r, 0, 1)

    def image(self, name, with_alpha=True):
        img = bpy.data.images.new(name, self.w, self.h, alpha=with_alpha)
        # Blender rows are bottom-up; colours are stored as sRGB bytes on export
        img.pixels[:] = np.ascontiguousarray(self.px[::-1]).ravel()
        img.pack()
        return img

    def rough_image(self, name):
        img = bpy.data.images.new(name, self.w, self.h, alpha=False)
        p = np.ones((self.h, self.w, 4), dtype=np.float32)
        # glTF metallicRoughness: G = roughness, B = metallic
        p[..., 0] = 1.0
        p[..., 1] = self.rough
        p[..., 2] = 0.0
        img.pixels[:] = np.ascontiguousarray(p[::-1]).ravel()
        img.colorspace_settings.name = "Non-Color"
        img.pack()
        return img


UV_INSET = 0.0025      # keep samples (and their mip blur) off the neighbouring regions


def uv_rect(uv, rect):
    """Map 0..1 (t, s) into an atlas rectangle (v from the top) -> Blender UV."""
    u0, v0, u1, v1 = rect
    u0, v0, u1, v1 = u0 + UV_INSET, v0 + UV_INSET, u1 - UV_INSET, v1 - UV_INSET
    return (u0 + (u1 - u0) * uv[0], 1.0 - (v0 + (v1 - v0) * uv[1]))


# ----------------------------------------------------------------------------- materials
def pbr_material(name, albedo_img, rough_img=None, blend=None, double=False, spec=0.5, sss=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = albedo_img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if blend:
        nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
        m.surface_render_method = "BLENDED" if blend == "blend" else "DITHERED"
    if rough_img is not None:
        rt = nt.nodes.new("ShaderNodeTexImage")
        rt.image = rough_img
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(rt.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    bsdf.inputs["Specular IOR Level"].default_value = spec
    m.use_backface_culling = not double
    return m


def flat_material(name, rgb, rough=0.3, metal=0.0, alpha=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if alpha < 1.0:
        b.inputs["Alpha"].default_value = alpha
        m.surface_render_method = "BLENDED"
    return m


# ----------------------------------------------------------------------------- geometry
class Mesh:
    """bmesh accumulator with a UV layer and per-face material indices."""

    def __init__(self):
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")
        self.mats = []

    def n(self):
        """Vertex count so far: part ranges for skinning are [n() before, n() after)."""
        return len(self.bm.verts)

    def mi(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    def face(self, verts, uvs, m, smooth=True):
        f = self.bm.faces.new(verts)
        f.material_index = self.mi(m)
        f.smooth = smooth
        for loop, uv in zip(f.loops, uvs):
            loop[self.uv].uv = uv
        return f

    def obj(self, name):
        me = bpy.data.meshes.new(name)
        self.bm.normal_update()
        self.bm.to_mesh(me)
        self.bm.free()
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        for m in self.mats:
            me.materials.append(m)
        return ob


def loft(mesh, sections, mat, rect, ring=20, cap0=True, cap1=True, both_sides=True):
    """sections: list of (centre Vector, half-width rx, half-height ry, frame (side, up) or None,
    squareness p); a tube through them. UVs: t along the sections, s around (top->bottom),
    mirrored on the two flanks so both share the painted texels."""
    bm = mesh.bm
    rows = []
    n = len(sections)
    lengths = [0.0]
    for i in range(1, n):
        lengths.append(lengths[-1] + (sections[i][0] - sections[i - 1][0]).length)
    total = lengths[-1] or 1.0
    for i, sec in enumerate(sections):
        c, rx, ry = sec[0], sec[1], sec[2]
        frame = sec[3] if len(sec) > 3 and sec[3] is not None else None
        p = sec[4] if len(sec) > 4 else 2.0
        if frame is None:
            # tangent from neighbours; side = X projected, up = tangent x side
            a = sections[max(0, i - 1)][0]
            b = sections[min(n - 1, i + 1)][0]
            tan = (b - a).normalized() if (b - a).length > 1e-9 else Vector((0, -1, 0))
            side = Vector((1, 0, 0))
            side = (side - tan * side.dot(tan))
            if side.length < 0.3:      # running sideways (a lizard's upper leg): use Y
                side = Vector((0, -1 if tan.x > 0 else 1, 0))
                side = side - tan * side.dot(tan)
            side = side.normalized()
            up = side.cross(tan).normalized()
            if up.z < 0:
                up = -up
        else:
            side, up = frame
        row = []
        for k in range(ring):
            ang = 2 * math.pi * k / ring          # 0 = top, increasing toward the left flank
            ca, sa = math.cos(ang), math.sin(ang)
            e = 2.0 / p
            x = math.copysign(abs(sa) ** e, sa) * rx
            y = math.copysign(abs(ca) ** e, ca) * ry
            row.append(bm.verts.new(c + side * x + up * y))
        rows.append(row)
    for i in range(n - 1):
        t0, t1 = lengths[i] / total, lengths[i + 1] / total
        for k in range(ring):
            k1 = (k + 1) % ring

            def sv(kk):
                a = kk / ring
                return a * 2 if a <= 0.5 else (1 - a) * 2   # top 0 -> bottom 1 -> top 0
            s0 = sv(k)
            s1 = sv(k + 1 if k + 1 <= ring else 0)
            if k1 == 0:
                s1 = 0.0
            quad = [rows[i][k], rows[i][k1], rows[i + 1][k1], rows[i + 1][k]]
            uvs = [uv_rect((t0, s0), rect), uv_rect((t0, s1), rect), uv_rect((t1, s1), rect),
                   uv_rect((t1, s0), rect)]
            # faces wind outward
            mesh.face(quad[::-1], uvs[::-1], mat)
    for cap, idx, tval in ((cap0, 0, 0.0), (cap1, n - 1, 1.0)):
        if not cap:
            continue
        row = rows[idx]
        cen = sum((v.co for v in row), Vector()) / len(row)
        cv = bm.verts.new(cen)
        for k in range(ring):
            k1 = (k + 1) % ring
            tri = [row[k], row[k1], cv] if idx == 0 else [row[k1], row[k], cv]
            uv = uv_rect((tval, 0.5), rect)
            mesh.face(tri, [uv, uv, uv], mat)
    return rows


def plate(mesh, outline, origin, axis_u, axis_v, mat, rect, thickness=0.0006, normal=None, bend=None, rect_back=None):
    """Double-sided membrane from a 2D outline [(u, v) in metres]. UVs map the outline's
    bounding box into rect (rect_back for the back face, if given). bend(u, v) -> offset
    along the plate normal (curl, droop)."""
    bm = mesh.bm
    us = [p[0] for p in outline]
    vs = [p[1] for p in outline]
    umin, umax, vmin, vmax = min(us), max(us), min(vs), max(vs)
    nrm = normal if normal is not None else axis_u.cross(axis_v).normalized()
    centre2 = (sum(us) / len(us), sum(vs) / len(vs))

    def pos(u, v, side):
        off = bend(u, v) if bend else 0.0
        return origin + axis_u * u + axis_v * v + nrm * (off + side * thickness * 0.5)

    def tuv(u, v, r=None):
        return uv_rect(((u - umin) / max(umax - umin, 1e-9), (v - vmin) / max(vmax - vmin, 1e-9)), r or rect)

    # fan triangulation from the centroid, with one interior ring for smoother bending
    flip = axis_u.cross(axis_v).dot(nrm) < 0      # mirrored axes: keep faces winding outward
    for side in (1, -1):
        c = bm.verts.new(pos(*centre2, side))
        mid = [bm.verts.new(pos(lerp(centre2[0], u, 0.55), lerp(centre2[1], v, 0.55), side)) for u, v in outline]
        rim = [bm.verts.new(pos(u, v, side)) for u, v in outline]
        m2 = [(lerp(centre2[0], u, 0.55), lerp(centre2[1], v, 0.55)) for u, v in outline]
        k = len(outline)
        for i in range(k):
            j = (i + 1) % k
            rr = rect_back if (side < 0 and rect_back) else rect
            tri = [c, mid[i], mid[j]]
            uvs = [tuv(*centre2, rr), tuv(*m2[i], rr), tuv(*m2[j], rr)]
            quad = [mid[i], rim[i], rim[j], mid[j]]
            quvs = [tuv(*m2[i], rr), tuv(*outline[i], rr), tuv(*outline[j], rr), tuv(*m2[j], rr)]
            if (side < 0) != flip:
                tri, uvs, quad, quvs = tri[::-1], uvs[::-1], quad[::-1], quvs[::-1]
            mesh.face(tri, uvs, mat)
            mesh.face(quad, quvs, mat)


def sphere(mesh, centre, r, mat, rect=(0, 0, 1, 1), seg=12, rings=8, scale=(1, 1, 1), pole=None):
    """UV sphere; pole = direction of the first ring's pole (the eye's pupil, say)."""
    bm = mesh.bm
    a = (pole or Vector((0, 0, 1))).normalized()
    b = Vector((0, 0, 1)) if abs(a.z) < 0.9 else Vector((1, 0, 0))
    b = (b - a * b.dot(a)).normalized()
    c = a.cross(b)
    rows = []
    for i in range(rings + 1):
        th = math.pi * i / rings
        row = []
        for k in range(seg):
            ph = 2 * math.pi * k / seg
            d = (b * (math.sin(th) * math.cos(ph) * scale[0]) + c * (math.sin(th) * math.sin(ph) * scale[1])
                 + a * (math.cos(th) * scale[2]))
            row.append(bm.verts.new(centre + d * r))
        rows.append(row)
    for i in range(rings):
        for k in range(seg):
            k1 = (k + 1) % seg
            q = [rows[i][k], rows[i][k1], rows[i + 1][k1], rows[i + 1][k]]
            uvq = [uv_rect((k / seg, i / rings), rect), uv_rect(((k + 1) / seg, i / rings), rect),
                   uv_rect(((k + 1) / seg, (i + 1) / rings), rect), uv_rect((k / seg, (i + 1) / rings), rect)]
            if i == 0:
                mesh.face([q[0], q[3], q[2]], [uvq[0], uvq[3], uvq[2]], mat)
            elif i == rings - 1:
                mesh.face([q[0], q[3], q[1]], [uvq[0], uvq[3], uvq[1]], mat)
            else:
                mesh.face(q[::-1], uvq[::-1], mat)
    return rows


def clean(ob, merge=1e-5):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge)
    bm.to_mesh(ob.data)
    bm.free()


# ----------------------------------------------------------------------------- export
def export(path, objs, animations=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_yup=True,
        export_image_format="WEBP", export_image_quality=88, export_tangents=True,
        export_animations=animations, export_animation_mode="NLA_TRACKS" if animations else "ACTIONS",
        export_skins=animations, export_morph=False, export_apply=False)
    print(f"wrote {os.path.relpath(path, ROOT)} ({os.path.getsize(path) / 1e3:.0f} kB)", flush=True)


def preview(objs, png, size=(900, 600), cam_loc=(0.0, -0.3, 0.05), target=(0, 0, 0), lens=60, bg=(0.04, 0.09, 0.12)):
    """Cycles QA render."""
    sc = bpy.context.scene
    cam = bpy.data.objects.new("qa_cam", bpy.data.cameras.new("qa_cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.location = cam_loc
    d = Vector(target) - Vector(cam_loc)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    cam.data.clip_start = 0.001
    for i, (rot, e) in enumerate((((0.9, 0.2, 0.6), 3.5), ((1.2, -0.4, -2.2), 1.2))):
        l = bpy.data.objects.new(f"qa_sun{i}", bpy.data.lights.new(f"qa_sun{i}", "SUN"))
        sc.collection.objects.link(l)
        l.rotation_euler = rot
        l.data.energy = e
    w = bpy.data.worlds.new("qa_w")
    sc.world = w
    w.color = bg
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 32
    sc.cycles.use_denoising = True
    sc.render.resolution_x, sc.render.resolution_y = size
    sc.render.filepath = png
    bpy.ops.render.render(write_still=True)


def vnoise(x, y, nx, ny, seed=0):
    """Anisotropic value noise over [0,1]^2 with nx x ny cells (fur strands: few cells
    along the hair, many across it)."""
    rng = np.random.default_rng(seed)
    grid = rng.random((ny + 2, nx + 2)).astype(np.float32)
    gx = np.clip(x, 0, 1) * nx
    gy = np.clip(y, 0, 1) * ny
    x0 = np.floor(gx).astype(int).clip(0, nx)
    y0 = np.floor(gy).astype(int).clip(0, ny)
    fx = gx - x0
    fy = gy - y0
    fx = fx * fx * (3 - 2 * fx)
    fy = fy * fy * (3 - 2 * fy)
    a = grid[y0, x0]
    b = grid[y0, x0 + 1]
    c = grid[y0 + 1, x0]
    d = grid[y0 + 1, x0 + 1]
    return a * (1 - fx) * (1 - fy) + b * fx * (1 - fy) + c * (1 - fx) * fy + d * fx * fy


def fur(t, s, along=18, across=150, seed=0):
    """Hair-strand breakup 0..1: streaks running along t."""
    return 0.55 * vnoise(t, s, along, across, seed) + 0.3 * vnoise(t, s, along * 2, across * 2, seed + 1) \
        + 0.15 * vnoise(t, s, along * 4, across * 3, seed + 2)


def mix(rgb, col, w):
    """Blend an (...,3) array toward colour col by weight array w."""
    return rgb * (1 - w[..., None]) + np.asarray(col, dtype=np.float32) * w[..., None]


def solid(t, col):
    return np.zeros(t.shape + (3,), dtype=np.float32) + np.asarray(col, dtype=np.float32)


def chaikin(pts, it=3, closed=True):
    """Corner-cutting smoothing of a polygon outline."""
    for _ in range(it):
        out = []
        k = len(pts)
        rng = range(k) if closed else range(k - 1)
        if not closed:
            out.append(pts[0])
        for i in rng:
            a, b = pts[i], pts[(i + 1) % k]
            out.append((a[0] * 0.75 + b[0] * 0.25, a[1] * 0.75 + b[1] * 0.25))
            out.append((a[0] * 0.25 + b[0] * 0.75, a[1] * 0.25 + b[1] * 0.75))
        if not closed:
            out.append(pts[-1])
        pts = out
    return pts


def catmull(pts, vals, sub=4):
    """Smooth a polyline (and per-point values) with a Catmull-Rom spline."""
    P = [Vector(p) for p in pts]
    out_p, out_v = [], []
    n = len(P)
    for i in range(n - 1):
        p0, p1, p2 = P[max(i - 1, 0)], P[i], P[i + 1]
        p3 = P[min(i + 2, n - 1)]
        for k in range(sub):
            u = k / sub
            q = 0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u + (-p0 + 3 * p1 - 3 * p2 + p3) * u ** 3)
            out_p.append(q)
            a, b = vals[i], vals[i + 1]
            out_v.append(tuple(x + (y - x) * u for x, y in zip(a, b)))
    out_p.append(P[-1])
    out_v.append(tuple(vals[-1]))
    return out_p, out_v
