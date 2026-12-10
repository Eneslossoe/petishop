"""Packs the Godot project (tracked files) into one zip for sharing.

Leaves out the editor cache (.godot, rebuilt on first open), builds and the
source models that the export filter in export_presets.cfg already drops
(unused Poly Haven models, city source meshes baked into scenes/city/city.scn).
Usage: python3 tools/make_project_zip.py OUT.zip
"""
import fnmatch
import os
import re
import subprocess
import sys
import zipfile

out = sys.argv[1]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(root)
cfg = open("export_presets.cfg", encoding="utf-8").read()
m = re.search(r'exclude_filter="([^"]*)"', cfg)
pats = [p.strip() for p in m.group(1).split(",") if p.strip()]
pats = [p for p in pats if not p.startswith(("tools/", "docs/"))]
files = subprocess.run(["git", "ls-files", "-z"], capture_output=True, check=True).stdout.decode().split("\0")
kept = 0
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for f in files:
        if not f or not os.path.isfile(f):
            continue
        base = f[:-7] if f.endswith(".import") else f
        if any(fnmatch.fnmatch(base, p) for p in pats):
            continue
        # already-compressed media: store, don't waste time deflating
        comp = zipfile.ZIP_STORED if f.lower().endswith((".jpg", ".jpeg", ".png", ".webp", ".ogg", ".mp3")) else zipfile.ZIP_DEFLATED
        z.write(f, "petishop/" + f, compress_type=comp)
        kept += 1
print("files", kept, "bytes", os.path.getsize(out))
