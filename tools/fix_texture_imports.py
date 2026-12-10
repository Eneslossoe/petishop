#!/usr/bin/env python3
"""Forces GPU (VRAM) compression + mipmaps on every 3D texture import.

Godot only switches "detect_3d" textures to VRAM compression when the editor sees them
used in 3D, which never happens in headless/CI imports: they stay lossless, which is
large on disk and is expanded to raw RGBA in video memory (fatal on phones).
Run after a first import, then re-import:  python3 tools/fix_texture_imports.py
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIRS = ["assets/models", "assets/textures", "assets/products", "assets/characters", "assets/animals"]
SKIP = ["assets/ui", "assets/hdri"]


def patch(path):
    s = open(path, encoding="utf-8").read()
    if 'importer="texture"' not in s or "[params]" not in s:
        return False
    name = os.path.basename(path).lower()
    is_normal = bool(re.search(r"(_nor|normal|_nrm)", name))
    want = {
        "compress/mode": "2",
        "mipmaps/generate": "true",
        "detect_3d/compress_to": "0",
        "compress/normal_map": "1" if is_normal else "0",
    }
    out = s
    for k, v in want.items():
        pat = re.compile(r"^" + re.escape(k) + r"=.*$", re.M)
        if pat.search(out):
            out = pat.sub(f"{k}={v}", out)
        else:
            out = out.replace("[params]\n", f"[params]\n\n{k}={v}\n", 1)
    if out != s:
        open(path, "w", encoding="utf-8").write(out)
        return True
    return False


def main():
    n = 0
    for d in DIRS:
        base = os.path.join(ROOT, d)
        for dp, _, files in os.walk(base):
            if any(os.path.join(ROOT, sk) in dp for sk in SKIP):
                continue
            for f in files:
                if f.endswith(".import") and patch(os.path.join(dp, f)):
                    n += 1
    print(n, "texture imports switched to VRAM compression")


if __name__ == "__main__":
    sys.exit(main())
