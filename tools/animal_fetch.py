#!/usr/bin/env python3
"""Find, download and import FREE animal models for data/animals.json.

    python3 tools/animal_fetch.py search   [species ...]   Sketchfab API search -> tools/animal_picks.json
    python3 tools/animal_fetch.py download [species ...]   -> tools/_cache/sketchfab/<species>/<uid>/
    python3 tools/animal_fetch.py import   [species ...]   -> assets/characters/animals/<species>.glb

Sources of a pick ("source" in tools/animal_picks.json):
  objaverse   a free Sketchfab model from the Objaverse mirror on Hugging Face (allenai/objaverse,
              downloadable without an account; the original Sketchfab licence and author are kept)
  sketchfab   the Sketchfab download API (needs the environment's api.sketchfab.com key,
              sent as "Authorization: Token <key>")
  polyhaven   a CC0 Poly Haven model already in tools/_cache/polyhaven (tools/polyhaven_fetch.py)
  procedural  a model built for this project (tools/blender/build_animals.py)

Only models that are free to download under CC0, CC-BY or CC-BY-SA are used: Store
(paid) models are skipped and nothing is ever purchased. CC-BY requires credit: every
imported model is listed with its author, licence and link in
assets/characters/animals/SOURCES.md and in the in-game credits. A pick's "import"
block holds per-model fixes for tools/blender/import_animal.py (see its docstring).
A pick can be pinned by hand ("pinned": true) so search keeps it.
"""
import json
import os
import subprocess
import sys
import time
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
API = "https://api.sketchfab.com/v3"
PICKS = os.path.join(ROOT, "tools", "animal_picks.json")
OBJAVERSE = "https://huggingface.co/datasets/allenai/objaverse/resolve/main/"
OBJ_CACHE = os.path.join(ROOT, "tools", "_cache", "objaverse")
CACHE = os.path.join(ROOT, "tools", "_cache", "sketchfab")
OUT = os.path.join(ROOT, "assets", "characters", "animals")
FREE_LICENCES = {"cc0": "CC0 1.0", "by": "CC BY 4.0", "by-sa": "CC BY-SA 4.0"}
LABEL_TO_SLUG = {"cc0 public domain": "cc0", "cc attribution": "by", "cc attribution-sharealike": "by-sa",
                 "cc attribution-noderivs": "by-nd", "cc attribution-noncommercial": "by-nc",
                 "cc attribution-noncommercial-sharealike": "by-nc-sa", "cc attribution-noncommercial-noderivs": "by-nc-nd",
                 "free standard": "free-st", "standard": "st", "editorial": "ed"}
# words that mark a model as stylised / not an animal body
REJECT = ["low poly", "lowpoly", "low-poly", "cartoon", "toon", "stylized", "stylised", "chibi", "anime", "voxel",
          "minecraft", "pixel", "plush", "toy", "figurine", "statue", "sculpture", "skeleton", "skull", "bones",
          "origami", "papercraft", "lego", "emoji", "kawaii", "cute", "mascot", "robot", "mech", "zombie", "fantasy",
          "keychain", "print", "logo", "icon", "game ready lowpoly", "ps1", "n64", "psx"]
PREFER = ["realistic", "photoreal", "scan", "rigged", "animated", "fur", "pbr"]


def curl_json(url):
    for attempt in range(4):
        r = subprocess.run(["curl", "-sS", "-L", "--max-time", "60", "-w", "\n%{http_code}", url],
                           capture_output=True, text=True)
        body, _, code = r.stdout.rpartition("\n")
        if code == "200":
            return json.loads(body)
        if code in ("429", "503"):
            time.sleep(10 * (attempt + 1))
            continue
        raise RuntimeError(f"{url} -> HTTP {code}: {body[:200]}")
    raise RuntimeError(f"{url}: rate limited")


def licence_slug(lic):
    if not lic:
        return ""
    if isinstance(lic, str):
        return LABEL_TO_SLUG.get(lic.lower(), lic.lower())
    if lic.get("slug"):
        return lic["slug"]
    return LABEL_TO_SLUG.get((lic.get("label") or "").lower(), "")


def is_free(m):
    """Downloadable without paying: no Store price and a free licence."""
    if m.get("price") or m.get("isStore") or m.get("isPurchasable"):
        return False
    return bool(m.get("isDownloadable", True)) and licence_slug(m.get("license")) in FREE_LICENCES


def score(m, words):
    title = (m.get("name") or "").lower()
    tags = " ".join(t.get("name", "") if isinstance(t, dict) else str(t) for t in m.get("tags", [])).lower()
    text = title + " " + tags + " " + (m.get("description") or "")[:400].lower()
    if any(w in title or w in tags for w in REJECT):
        return None
    if not any(w in text for w in words):
        return None
    faces = m.get("faceCount") or 0
    if faces < 2500:                     # too crude for the look we want
        return None
    s = 0.0
    s += min(m.get("likeCount", 0), 2000) * 1.0 + min(m.get("viewCount", 0), 200000) / 200.0
    s += 400 if (m.get("animationCount") or 0) > 0 else 0
    s += 150 if m.get("isAgeRestricted") is False else 0
    s += 120 * sum(1 for w in PREFER if w in text)
    s += 300 if any(w in title for w in words) else 0
    if faces > 150000:
        s -= 300
    elif faces > 60000:
        s -= 100
    if (m.get("animationCount") or 0) == 0:
        s -= 500                          # rigged but not animated: last resort
    return s


def species_list(names):
    data = json.load(open(os.path.join(ROOT, "data", "animals.json"), encoding="utf-8"))
    sp = {s["id"]: s for s in data["species"]}
    return [sp[n] for n in (names or sp.keys())]


def search(names):
    picks = json.load(open(PICKS)) if os.path.exists(PICKS) else {}
    for sp in species_list(names):
        if picks.get(sp["id"], {}).get("pinned"):
            print(f"{sp['id']}: pinned, kept", flush=True)
            continue
        words = [w.lower() for q in sp["search"] for w in [q.split()[-1], q]]
        cands = {}
        for q in sp["search"]:
            for anim in ("true", "false"):
                for lic in FREE_LICENCES:
                    params = dict(type="models", q=q, downloadable="true", license=lic, count=24, sort_by="-likeCount")
                    if anim == "true":
                        params["animated"] = "true"
                    else:
                        params["rigged"] = "true"
                    try:
                        res = curl_json(f"{API}/search?{urllib.parse.urlencode(params)}")
                    except RuntimeError as e:
                        print("  search failed:", e, flush=True)
                        continue
                    for m in res.get("results", []):
                        if m["uid"] in cands or not is_free(m):
                            continue
                        sc = score(m, words)
                        if sc is not None:
                            cands[m["uid"]] = (sc, m)
                    time.sleep(1.0)
            if len(cands) >= 6:
                break
        ranked = sorted(cands.values(), key=lambda x: -x[0])[:5]
        if not ranked:
            print(f"{sp['id']}: no free rigged model found", flush=True)
            picks[sp["id"]] = {"uid": None, "alternatives": []}
            continue
        best = ranked[0][1]
        picks[sp["id"]] = {
            "uid": best["uid"], "name": best.get("name"), "author": (best.get("user") or {}).get("displayName")
            or (best.get("user") or {}).get("username"), "author_url": (best.get("user") or {}).get("profileUrl"),
            "licence": licence_slug(best.get("license")), "url": best.get("viewerUrl"),
            "faces": best.get("faceCount"), "animations": best.get("animationCount"),
            "alternatives": [{"uid": m["uid"], "name": m.get("name"), "score": round(s), "faces": m.get("faceCount"),
                              "animations": m.get("animationCount"), "licence": licence_slug(m.get("license"))}
                             for s, m in ranked[1:]]}
        print(f"{sp['id']}: {best.get('name')!r} by {picks[sp['id']]['author']} "
              f"({picks[sp['id']]['licence']}, {best.get('faceCount')} faces, {best.get('animationCount')} anims)", flush=True)
        with open(PICKS, "w") as f:
            json.dump(picks, f, indent=1, ensure_ascii=False)
    with open(PICKS, "w") as f:
        json.dump(picks, f, indent=1, ensure_ascii=False)


def download(names):
    picks = json.load(open(PICKS))
    for sp in species_list(names):
        p = picks.get(sp["id"]) or {}
        uid = p.get("uid")
        if not uid:
            continue
        d = os.path.join(CACHE, sp["id"], uid)
        os.makedirs(d, exist_ok=True)
        if any(f.endswith(".glb") for f in os.listdir(d)):
            print(f"{sp['id']}: cached", flush=True)
            continue
        if p.get("source") == "objaverse":
            download_objaverse(uid, os.path.join(d, "model.glb"))
            print(f"{sp['id']}: downloaded {uid} (Objaverse)", flush=True)
            continue
        info = curl_json(f"{API}/models/{uid}")
        if not is_free(info):
            print(f"{sp['id']}: {uid} is not free to download, skipped", flush=True)
            continue
        p["licence"] = licence_slug(info.get("license"))
        p["author"] = (info.get("user") or {}).get("displayName") or (info.get("user") or {}).get("username")
        p["url"] = info.get("viewerUrl")
        links = curl_json(f"{API}/models/{uid}/download")
        if "glb" in links:
            dst = os.path.join(d, "model.glb")
            subprocess.run(["curl", "-sS", "-L", "--max-time", "600", "-o", dst, links["glb"]["url"]], check=True)
        elif "gltf" in links:
            z = os.path.join(d, "model.zip")
            subprocess.run(["curl", "-sS", "-L", "--max-time", "600", "-o", z, links["gltf"]["url"]], check=True)
            subprocess.run(["unzip", "-q", "-o", z, "-d", d], check=True)
        else:
            print(f"{sp['id']}: no glTF archive offered", flush=True)
            continue
        print(f"{sp['id']}: downloaded {uid}", flush=True)
        time.sleep(2)
    with open(PICKS, "w") as f:
        json.dump(picks, f, indent=1, ensure_ascii=False)


def download_objaverse(uid, dst):
    """object-paths.json.gz maps a uid to its file in the dataset (glbs/000-NNN/<uid>.glb)."""
    import gzip
    idx = os.path.join(OBJ_CACHE, "object-paths.json.gz")
    if not os.path.exists(idx):
        os.makedirs(OBJ_CACHE, exist_ok=True)
        subprocess.run(["curl", "-sSfL", "--retry", "3", "-o", idx, OBJAVERSE + "object-paths.json.gz"], check=True)
    path = json.load(gzip.open(idx))[uid]
    subprocess.run(["curl", "-sSfL", "--retry", "3", "--max-time", "900", "-o", dst, OBJAVERSE + path], check=True)


def model_file(sp_id, uid, pick=None):
    if pick and pick.get("path"):
        return os.path.join(ROOT, pick["path"])
    d = os.path.join(CACHE, sp_id, uid)
    for base, _, files in os.walk(d):
        for f in files:
            if f.endswith(".glb"):
                return os.path.join(base, f)
    for base, _, files in os.walk(d):
        for f in files:
            if f.endswith(".gltf"):
                return os.path.join(base, f)
    return None


def import_models(names):
    picks = json.load(open(PICKS))
    script = os.path.join(ROOT, "tools", "blender", "import_animal.py")
    for sp in species_list(names):
        p = picks.get(sp["id"]) or {}
        if not p.get("uid") and not p.get("path"):
            continue
        src = model_file(sp["id"], p.get("uid"), p)
        if not src or not os.path.exists(src):
            print(f"{sp['id']}: not downloaded", flush=True)
            continue
        env = dict(os.environ, ANIMAL_SPEC=json.dumps(dict(sp, **p.get("import", {}))))
        if os.environ.get("PREVIEW_DIR"):
            env["PREVIEW"] = os.path.join(os.environ["PREVIEW_DIR"], sp["id"] + ".png")
        r = subprocess.run([sys.executable, "-I", script, src, os.path.join(OUT, sp["id"] + ".glb")], env=env)
        if r.returncode == 0:
            p["imported"] = True
    with open(PICKS, "w") as f:
        json.dump(picks, f, indent=1, ensure_ascii=False)
    write_sources(picks)


def write_sources(picks):
    data = json.load(open(os.path.join(ROOT, "data", "animals.json"), encoding="utf-8"))
    rows = []
    for sp in data["species"]:
        p = picks.get(sp["id"]) or {}
        if not os.path.exists(os.path.join(OUT, sp["id"] + ".glb")):
            continue
        if p.get("source") == "procedural" or not p:
            rows.append(f"| `{sp['id']}.glb` | modelled for this project (`tools/blender/build_animals.py`) | Petishop | project licence |")
            continue
        author = f"[{p['author']}]({p['author_url']})" if p.get("author_url") else p.get("author", "")
        rows.append(f"| `{sp['id']}.glb` | [{p['name']}]({p['url']}) | {author} | {FREE_LICENCES.get(p['licence'], p['licence'])} |")
    with open(os.path.join(OUT, "SOURCES.md"), "w") as f:
        f.write("# Animal model sources\n\nFree models used under the licence shown. CC BY / CC BY-SA models are "
                "credited here and in the in-game credits; they were published on [Sketchfab](https://sketchfab.com) and "
                "fetched from the Objaverse mirror (allenai/objaverse on Hugging Face) or Poly Haven. Changes made: "
                "rescaled, re-oriented, display stands / branches removed, decimated, textures resized to 1024 px, "
                "animation clips renamed; models without a skeleton were given a simple automatic rig and "
                "procedural idle / look / eat / swim clips (`tools/blender/import_animal.py`). "
                "Fetched by `tools/animal_fetch.py`.\n\n"
                "| File | Model | Author | Licence |\n|---|---|---|---|\n" + "\n".join(rows) + "\n")


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in ("search", "download", "import"):
        print(__doc__)
        sys.exit(1)
    {"search": search, "download": download, "import": import_models}[sys.argv[1]](sys.argv[2:])
