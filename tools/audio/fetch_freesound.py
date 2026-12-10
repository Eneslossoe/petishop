"""Real recorded sound effects from Freesound, CC0 (public domain) only.

    python3 -I tools/audio/fetch_freesound.py [--list] [name ...]

For every entry of SOUNDS the Freesound search (license filter "Creative Commons 0",
most downloaded first, duration window) is scraped, the high-quality OGG previews of the
best matches are downloaded to tools/_cache/freesound/ and turned into game-ready files
with ffmpeg:

  oneshot  silence trimmed, cut to max_len with a short fade, loudness-normalised, mono
  loop     a steady stretch of the recording with a crossfaded seam, stereo kept

Output: assets/audio/<name>[_<n>].ogg. Every source is listed in assets/audio/SOURCES.md
(CC0 needs no attribution, but the list keeps the origin of each file traceable).
Pinned picks (PINNED) override the search for sounds whose best match was checked by ear.
"""
import html
import json
import os
import re
import subprocess
import sys
import time
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CACHE = os.path.join(ROOT, "tools", "_cache", "freesound")
OUT = os.path.join(ROOT, "assets", "audio")
SOURCES = os.path.join(OUT, "SOURCES.md")
UA = {"User-Agent": "petishop-asset-fetch/1.0"}

# name: (query, variants, (min_dur, max_dur) of the source, max_len of the result, mode, loudness LUFS,
#        words that must NOT appear in the title)
SOUNDS = {
    # --- player / boxes ("split": one recording of many hits cut into separate one-shots)
    "step_concrete": ("footsteps concrete", 4, (4, 90), 0.42, "split", -20, ["run", "snow", "gravel", "heels"]),
    "step_wood": ("footsteps wood floor", 4, (4, 90), 0.42, "split", -20, ["run", "creak", "stairs", "heels"]),
    "box_pick": ("cardboard box", 1, (0.3, 4.0), 0.8, "oneshot", -18, ["tear", "rip", "crush", "drop"]),
    "box_drop": ("cardboard thud", 1, (0.2, 4.0), 0.9, "oneshot", -16, ["glass", "metal", "tool", "punch", "boxing"]),
    "box_flap": ("cardboard flap", 1, (0.3, 5.0), 1.2, "oneshot", -18, ["tear"]),
    "tape_cut": ("packing tape", 1, (0.3, 4.0), 1.0, "oneshot", -18, []),
    "place_box": ("cardboard box handling", 3, (2, 60), 0.45, "split", -20, ["tear", "rip"]),
    "place_can": ("can on table", 3, (0.1, 3.0), 0.5, "oneshot", -20, ["open", "crush", "crumpl", "kick", "spray", "beer"]),
    "place_bag": ("paper bag", 3, (1, 40), 0.5, "split", -20, ["blow", "pop"]),
    "place_soft": ("cloth drop", 3, (0.1, 3.0), 0.4, "oneshot", -22, []),
    "bin_lid": ("bin lid", 1, (0.2, 4.0), 1.0, "oneshot", -16, []),
    # --- store
    "door_move": ("glass door open", 1, (0.5, 6.0), 1.6, "oneshot", -20, ["car", "creak"]),
    "door_chime": ("shop door bell", 1, (0.5, 5.0), 2.5, "oneshot", -20, ["buzzer"]),
    "drawer_open": ("cash register drawer", 1, (0.3, 5.0), 1.2, "oneshot", -18, []),
    "coins": ("coins", 1, (0.3, 4.0), 1.2, "oneshot", -18, ["jar", "game", "pickup", "arcade"]),
    "bills": ("money paper", 1, (0.3, 6.0), 1.0, "oneshot", -20, ["coin"]),
    # --- ambience
    "amb_street": ("city street ambience", 1, (30, 900), 24.0, "loop", -26, ["rain", "siren", "music", "night"]),
    "amb_room": ("room tone", 1, (20, 900), 20.0, "loop", -36, []),
    "amb_aquarium": ("aquarium", 1, (15, 900), 16.0, "loop", -30, []),
    # --- animals
    "kitten_meow": ("kitten meow", 4, (0.3, 5.0), 1.6, "oneshot", -20, ["purr"]),
    "cat_purr": ("cat purring", 1, (8, 300), 8.0, "loop", -28, []),
    "puppy_bark": ("puppy bark", 3, (0.2, 5.0), 1.2, "oneshot", -18, ["growl", "whine", "whimper"]),
    "puppy_whine": ("puppy whine", 2, (0.5, 8.0), 2.0, "oneshot", -22, []),
    "budgie_chirp": ("budgie", 1, (10, 600), 12.0, "loop", -26, []),
    "parrot_squawk": ("parrot", 3, (0.3, 5.0), 1.5, "oneshot", -20, ["cartoon", "creature"]),
    "canary_song": ("canary", 1, (10, 600), 14.0, "loop", -26, []),
    "snake_hiss": ("hiss", 2, (0.4, 5.0), 1.8, "oneshot", -22, ["steam", "radiator", "tire", "kettle"]),
    "guinea_pig": ("guinea pig", 2, (0.3, 8.0), 1.6, "oneshot", -22, []),
    "hamster_chew": ("hamster", 1, (4, 300), 6.0, "loop", -30, []),
    # --- care
    "pellets_pour": ("pouring cereal", 1, (0.5, 8.0), 1.8, "oneshot", -20, []),
    "water_pour": ("pouring water glass", 1, (0.5, 8.0), 1.8, "oneshot", -20, ["rain", "river"]),
}

# name -> [(search query, sound id)]: picks chosen by hand where the automatic match was wrong
PINNED = {
    "place_can": [("tin can", 178183), ("can drop", 259553)],
    "bills": [("counting money", 40952)],
}


def get(url, binary=False):
    # curl goes through the sandbox proxy the same way a browser would
    r = subprocess.run(["curl", "-sS", "-L", "--fail", "--retry", "3", "-A", UA["User-Agent"], url],
                       capture_output=True, check=True, timeout=180)
    return r.stdout if binary else r.stdout.decode("utf-8", "replace")


def search(query, dur, pages=1):
    lo, hi = dur
    out = []
    for page in range(1, pages + 1):
        f = f'license:"Creative Commons 0" duration:[{lo} TO {hi}]'
        url = "https://freesound.org/search/?" + urllib.parse.urlencode(
            {"q": query, "f": f, "s": "Downloads (most first)", "page": page})
        time.sleep(4.0)
        try:
            s = get(url)
        except subprocess.CalledProcessError:
            print(f"  search failed ({query!r} page {page}), waiting", flush=True)
            time.sleep(60)
            try:
                s = get(url)
            except subprocess.CalledProcessError:
                break
        for m in re.finditer(r'<div\s+class="bw-player"(.*?)>', s, re.S):
            a = dict(re.findall(r'data-([a-z0-9-]+)="([^"]*)"', m.group(1)))
            if "sound-id" not in a or "ogg" not in a:
                continue
            out.append({"id": int(a["sound-id"]), "title": html.unescape(a.get("title", "")),
                        "user": a.get("username", ""), "dur": float(a.get("duration", 0) or 0),
                        "ogg": a["ogg"].replace("-lq.ogg", "-hq.ogg"),
                        "downloads": int(a.get("num-downloads", "0") or 0)})
        if len(out) >= 30:
            break
    return out


def ffmpeg(args):
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"] + args, check=True)


def duration(path):
    r = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "json", path],
                       capture_output=True, text=True, check=True)
    return float(json.loads(r.stdout)["format"]["duration"])


def events(src, thresh_db=-32, min_sil=0.07):
    """Non-silent stretches (start, end) of a recording."""
    r = subprocess.run(["ffmpeg", "-hide_banner", "-i", src, "-af",
                        f"silencedetect=noise={thresh_db}dB:d={min_sil}", "-f", "null", "-"],
                       capture_output=True, text=True)
    starts = [float(x) for x in re.findall(r"silence_start: ([0-9.]+)", r.stderr)]
    ends = [float(x) for x in re.findall(r"silence_end: ([0-9.]+)", r.stderr)]
    total = duration(src)
    out = []
    t = 0.0
    for a, b in zip(starts, ends + [total]):
        if a > t:
            out.append((t, a))
        t = b
    if t < total:
        out.append((t, total))
    return out


def split(src, dsts, max_len, lufs):
    """Cut the clearest separate hits out of one recording."""
    ev = [(a, b) for a, b in events(src) if 0.05 < b - a < 1.2]
    if len(ev) < len(dsts):
        ev = [(a, b) for a, b in events(src, -38, 0.05) if 0.04 < b - a < 1.5]
    # spread the picks over the recording (different steps, not one repeated)
    picks = [ev[int(i * len(ev) / len(dsts))] for i in range(len(dsts))] if ev else []
    for (a, b), dst in zip(picks, dsts):
        st = max(0.0, a - 0.01)
        ln = min(max_len, b - st + 0.05)
        fade = min(0.06, ln * 0.3)
        af = f"afade=t=out:st={max(0.0, ln - fade):.3f}:d={fade:.3f},loudnorm=I={lufs}:TP=-1.5:LRA=11"
        ffmpeg(["-ss", f"{st:.3f}", "-t", f"{ln:.3f}", "-i", src, "-af", af, "-ac", "1", "-ar", "44100",
                "-c:a", "libvorbis", "-q:a", "5", dst])
    return len(picks)


def process(src, dst, mode, max_len, lufs):
    if mode == "oneshot":
        fade = min(0.08, max_len * 0.25)
        af = ("silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.01,"
              f"atrim=0:{max_len},afade=t=out:st={max(0.0, max_len - fade):.3f}:d={fade:.3f},"
              f"loudnorm=I={lufs}:TP=-1.5:LRA=11,"
              "areverse,silenceremove=start_periods=1:start_threshold=-50dB:start_silence=0.02,areverse")
        ffmpeg(["-i", src, "-af", af, "-ac", "1", "-ar", "44100", "-c:a", "libvorbis", "-q:a", "5", dst])
    else:
        # loop: take a stretch from the middle, crossfade the end into the start
        total = duration(src)
        x = 1.5
        seg = min(max_len, total - 0.2)
        start = max(0.0, (total - seg) / 2)
        tmp = dst + ".tmp.wav"
        ffmpeg(["-ss", f"{start:.3f}", "-t", f"{seg:.3f}", "-i", src, "-af", f"loudnorm=I={lufs}:TP=-2:LRA=15",
                "-ar", "44100", tmp])
        body = seg - x
        fc = (f"[0:a]atrim=0:{body:.3f},asetpts=PTS-STARTPTS[a];"
              f"[0:a]atrim={body:.3f}:{seg:.3f},asetpts=PTS-STARTPTS,afade=t=out:d={x}[tail];"
              f"[0:a]atrim=0:{x},asetpts=PTS-STARTPTS,afade=t=in:d={x}[head];"
              f"[tail][head]amix=inputs=2:normalize=0[seam];"
              f"[a]atrim={x}:{body:.3f},asetpts=PTS-STARTPTS[mid];"
              f"[seam][mid]concat=n=2:v=0:a=1[out]")
        ffmpeg(["-i", tmp, "-filter_complex", fc, "-map", "[out]", "-c:a", "libvorbis", "-q:a", "5", dst])
        os.remove(tmp)


def pick(name, spec):
    query, n, dur, max_len, mode, lufs, bad = spec
    if name in PINNED:
        res = []
        for q, sid in PINNED[name]:
            res += [r for r in search(q, (0.05, 30.0)) if r["id"] == sid]
        return res
    res = search(query, dur)
    words = [w for w in re.findall(r"[a-z]+", query.lower()) if len(w) > 2]
    good = []
    for r in res:
        t = r["title"].lower()
        if any(b in t for b in bad):
            continue
        # at least one query word in the title keeps unrelated popular sounds out
        if not any(w in t for w in words):
            continue
        good.append(r)
    return good[:n]


def main(names, list_only=False):
    os.makedirs(CACHE, exist_ok=True)
    rows = {}
    if os.path.exists(SOURCES):
        for line in open(SOURCES, encoding="utf-8"):
            m = re.match(r"\| `([a-z_0-9]+)\.ogg` \|", line)
            if m:
                rows[m.group(1)] = line.rstrip("\n")
    for name in names:
        spec = SOUNDS[name]
        chosen = pick(name, spec)
        if not chosen:
            print(f"{name}: NO MATCH", flush=True)
            continue
        if spec[4] == "split":
            chosen = chosen[:1]
        for i, r in enumerate(chosen):
            out_name = name if spec[1] == 1 else f"{name}_{i + 1}"
            if spec[4] == "split":
                out_name = name
            print(f"{out_name}: #{r['id']} '{r['title']}' by {r['user']} ({r['dur']:.1f}s, {r['downloads']} dl)",
                  flush=True)
            if list_only:
                continue
            src = os.path.join(CACHE, f"{r['id']}.ogg")
            if not os.path.exists(src):
                with open(src, "wb") as f:
                    f.write(get(r["ogg"], binary=True))
            url = f"https://freesound.org/people/{r['user']}/sounds/{r['id']}/"
            if spec[4] == "split":
                outs = [f"{name}_{k + 1}" for k in range(spec[1])]
                got = split(src, [os.path.join(OUT, o + ".ogg") for o in outs], spec[3], spec[5])
                for o in outs[:got]:
                    rows[o] = f"| `{o}.ogg` | [{r['title']}]({url}) | {r['user']} | CC0 |"
                print(f"  -> {got} cuts", flush=True)
                continue
            dst = os.path.join(OUT, out_name + ".ogg")
            process(src, dst, spec[4], spec[3], spec[5])
            rows[out_name] = f"| `{out_name}.ogg` | [{r['title']}]({url}) | {r['user']} | CC0 |"
    if not list_only:
        with open(SOURCES, "w", encoding="utf-8") as f:
            f.write("# Sound sources\n\nRecorded sound effects from [Freesound](https://freesound.org), all released "
                    "under **CC0 1.0** (public domain), trimmed and loudness-normalised by "
                    "`tools/audio/fetch_freesound.py`. UI tones are synthesised by `tools/audio/gen_sfx.py`.\n\n"
                    "| File | Source | Author | License |\n|---|---|---|---|\n")
            for k in sorted(rows):
                f.write(rows[k] + "\n")


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    main(args or list(SOUNDS), "--list" in sys.argv)
