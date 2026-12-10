#!/usr/bin/env python3
"""Procedural PBR textures that Poly Haven does not provide (numpy + Pillow).

    python3 tools/textures/gen_procedural.py

Writes assets/textures/generated/<name>/<name>_{diff,nor_gl,arm}.png
  * pegboard      black powder-coated steel, 25 mm hole grid (alpha holes)
  * cardboard     kraft corrugated board with fibre noise and print-free surface
  * sisal         wound sisal rope for scratching posts (tiles vertically)
  * label_plastic micro-texture for product packaging (roughness/normal only)
All textures tile seamlessly.
"""
import os

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "textures", "generated")
rng = np.random.default_rng(7)


# ----------------------------------------------------------------------------- noise
def tile_noise(size, scale, octaves=4, seed=0):
    """Seamless fractal value noise via wrapped bilinear interpolation."""
    r = np.random.default_rng(seed)
    out = np.zeros((size, size), np.float32)
    amp, total = 1.0, 0.0
    for o in range(octaves):
        cells = max(1, int(scale * (2 ** o)))
        grid = r.random((cells, cells)).astype(np.float32)
        x = np.linspace(0, cells, size, endpoint=False)
        x0 = np.floor(x).astype(int)
        t = x - x0
        t = t * t * (3 - 2 * t)
        x1 = (x0 + 1) % cells
        a = grid[x0][:, x0]
        b = grid[x0][:, x1]
        c = grid[x1][:, x0]
        d = grid[x1][:, x1]
        ty = t[:, None]
        tx = t[None, :]
        layer = (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty
        out += layer * amp
        total += amp
        amp *= 0.5
    return out / total


def normal_from_height(h, strength):
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * strength
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * strength
    n = np.stack([-dx, dy, np.ones_like(h)], axis=-1)  # OpenGL (+Y up)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return ((n * 0.5 + 0.5) * 255).astype(np.uint8)


def save(name, diff, nor, arm):
    d = os.path.join(OUT, name)
    os.makedirs(d, exist_ok=True)
    mode = "RGBA" if diff.shape[-1] == 4 else "RGB"
    Image.fromarray(diff, mode).save(os.path.join(d, f"{name}_diff.png"), optimize=True)
    Image.fromarray(nor, "RGB").save(os.path.join(d, f"{name}_nor_gl.png"), optimize=True)
    Image.fromarray(arm, "RGB").save(os.path.join(d, f"{name}_arm.png"), optimize=True)
    print("wrote", name)


def to8(a):
    return (np.clip(a, 0, 1) * 255).astype(np.uint8)


# ----------------------------------------------------------------------------- textures
def pegboard(size=1024, holes=20):
    """Tile = 0.5 m with 20 holes per side (25 mm pitch), 7 mm holes."""
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    pitch = size / holes
    cx = (xx % pitch) - pitch / 2
    cy = (yy % pitch) - pitch / 2
    r = np.sqrt(cx * cx + cy * cy)
    hole_r = pitch * 0.14
    rim = np.clip((r - hole_r) / (pitch * 0.06), 0, 1)       # 0 in hole -> 1 on sheet
    grain = tile_noise(size, 64, 3, seed=3) * 0.04
    base = 0.032 + grain * 0.4
    col = np.stack([base, base * 1.02, base * 1.08], -1)
    alpha = (r > hole_r).astype(np.float32)
    diff = np.dstack([to8(col), to8(alpha)])
    height = rim * 0.6 + tile_noise(size, 128, 2, seed=4) * 0.05
    nor = normal_from_height(height, 6.0)
    rough = 0.42 + tile_noise(size, 32, 3, seed=5) * 0.12
    arm = np.dstack([to8(np.ones_like(rough)), to8(rough), to8(np.zeros_like(rough))])
    save("pegboard", diff, nor, arm)


def cardboard(size=1024):
    """Kraft corrugated board, tile = 0.6 m. Flutes run along V."""
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    fibres = tile_noise(size, 256, 3, seed=11)
    blotch = tile_noise(size, 6, 4, seed=12)
    flutes = 0.5 + 0.5 * np.sin(xx / size * 2 * np.pi * 120)   # ~5 mm pitch visible as soft ribs
    base = np.array([0.56, 0.41, 0.25])
    shade = 0.88 + 0.12 * blotch + 0.06 * (fibres - 0.5) + 0.015 * flutes
    col = base[None, None, :] * shade[..., None]
    height = 0.25 * flutes + 0.35 * fibres + 0.4 * blotch
    nor = normal_from_height(height, 1.2)
    rough = 0.82 + 0.1 * fibres
    arm = np.dstack([to8(np.ones_like(rough)), to8(rough), to8(np.zeros_like(rough))])
    save("cardboard", to8(col), nor, arm)


def sisal(size=512):
    """Rope wound horizontally: tile 0.12 m tall (8 turns) x 0.4 m circumference."""
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    turns = 8
    phase = (yy / size * turns + xx / size * 0.0) % 1.0          # one band per turn
    strand = np.abs(np.sin((phase) * np.pi))                      # rounded rope profile
    twist = 0.5 + 0.5 * np.sin((xx / size * 2 * np.pi * 36) + phase * 2 * np.pi * 3)
    fibre = tile_noise(size, 128, 3, seed=21)
    height = strand * 0.7 + twist * 0.2 + fibre * 0.1
    base = np.array([0.74, 0.62, 0.43])
    shade = 0.62 + 0.38 * strand * (0.85 + 0.15 * twist) + 0.08 * (fibre - 0.5)
    col = base[None, None, :] * shade[..., None]
    nor = normal_from_height(height, 4.0)
    ao = 0.55 + 0.45 * strand
    rough = np.full_like(ao, 0.92)
    arm = np.dstack([to8(ao), to8(rough), to8(np.zeros_like(ao))])
    save("sisal", to8(col), nor, arm)


def label_plastic(size=512):
    """Subtle wrinkles/print sheen for packaging (normal + roughness only)."""
    wr = tile_noise(size, 6, 5, seed=31)
    fine = tile_noise(size, 96, 2, seed=32)
    height = wr * 0.8 + fine * 0.2
    nor = normal_from_height(height, 2.0)
    rough = 0.32 + 0.18 * tile_noise(size, 12, 3, seed=33)
    arm = np.dstack([to8(np.ones_like(rough)), to8(rough), to8(np.zeros_like(rough))])
    save("label_plastic", to8(np.ones((size, size, 3)) * 0.8), nor, arm)


if __name__ == "__main__":
    pegboard()
    cardboard()
    sisal()
    label_plastic()
