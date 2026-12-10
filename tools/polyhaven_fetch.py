#!/usr/bin/env python3
"""Download CC0 assets from Poly Haven (https://polyhaven.com) by manifest.

Usage:
    python3 tools/polyhaven_fetch.py [--only name1,name2] [--preview]

Reads tools/polyhaven_manifest.json:
{
  "models":   {"cardboard_box_01": "1k", ...},   -> tools/_cache/polyhaven/models/<name>/ (gltf + textures)
  "textures": {"concrete_floor_02": "2k", ...},  -> assets/textures/<name>/ (diff / nor_gl / arm jpg)
  "hdris":    {"some_hdri": "2k", ...}           -> assets/hdri/<name>_<res>.hdr
}

Models are fetched into a cache because they are post-processed by Blender
(tools/blender/process_polyhaven.py) into optimised .glb files under assets/models/.
All Poly Haven assets are CC0 (public domain); see assets/third_party/CREDITS.md.
"""
import argparse
import concurrent.futures as cf
import hashlib
import json
import os
import sys
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
API = "https://api.polyhaven.com"
CACHE = os.path.join(ROOT, "tools", "_cache", "polyhaven")
UA = {"User-Agent": "asset-fetch/1.0"}


def get_json(url):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def md5_of(path):
    h = hashlib.md5()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def download(url, dest, md5=None, retries=4):
    if os.path.exists(dest) and (md5 is None or md5_of(dest) == md5):
        return dest, False
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    for attempt in range(retries):
        try:
            req = urllib.request.Request(url, headers=UA)
            tmp = dest + ".part"
            with urllib.request.urlopen(req, timeout=120) as r, open(tmp, "wb") as f:
                while True:
                    chunk = r.read(1 << 20)
                    if not chunk:
                        break
                    f.write(chunk)
            if md5 and md5_of(tmp) != md5:
                raise IOError("md5 mismatch")
            os.replace(tmp, dest)
            return dest, True
        except Exception as e:  # noqa: BLE001
            if attempt == retries - 1:
                raise RuntimeError(f"failed {url}: {e}")
            time.sleep(2 ** attempt)


def model_jobs(name, res):
    files = get_json(f"{API}/files/{name}")
    gl = files["gltf"].get(res) or files["gltf"][sorted(files["gltf"].keys())[0]]
    entry = gl["gltf"]
    out = os.path.join(CACHE, "models", name)
    jobs = [(entry["url"], os.path.join(out, f"{name}.gltf"), entry["md5"])]
    for rel, inc in entry.get("include", {}).items():
        jobs.append((inc["url"], os.path.join(out, rel), inc["md5"]))
    return jobs


def texture_jobs(name, res):
    files = get_json(f"{API}/files/{name}")
    out = os.path.join(ROOT, "assets", "textures", name)
    jobs = []
    for key, short in (("Diffuse", "diff"), ("nor_gl", "nor_gl"), ("arm", "arm")):
        if key not in files:
            continue
        m = files[key].get(res) or files[key][sorted(files[key].keys())[0]]
        f = m["jpg"]
        jobs.append((f["url"], os.path.join(out, f"{name}_{short}_{res}.jpg"), f["md5"]))
    return jobs


def hdri_jobs(name, res):
    files = get_json(f"{API}/files/{name}")
    f = files["hdri"][res]["hdr"]
    return [(f["url"], os.path.join(ROOT, "assets", "hdri", f"{name}_{res}.hdr"), f["md5"])]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--manifest", default=os.path.join(ROOT, "tools", "polyhaven_manifest.json"))
    args = ap.parse_args()
    only = set(filter(None, args.only.split(",")))
    manifest = json.load(open(args.manifest))

    jobs = []
    for kind, fn in (("models", model_jobs), ("textures", texture_jobs), ("hdris", hdri_jobs)):
        for name, res in manifest.get(kind, {}).items():
            if only and name not in only:
                continue
            try:
                jobs += fn(name, res)
            except Exception as e:  # noqa: BLE001
                print(f"!! {kind} {name}: {e}", file=sys.stderr)

    fetched = 0
    with cf.ThreadPoolExecutor(max_workers=4) as ex:
        for dest, new in ex.map(lambda j: download(*j), jobs):
            fetched += int(new)
    print(f"{len(jobs)} files checked, {fetched} downloaded")


if __name__ == "__main__":
    main()
