"""Cuts the Movie Maker footage from reel_capture into a 1080x1920 promo reel.

    python3 tools/reel/compose.py <frames dir> <capture log> <out.mp4>

Frames are <dir>/fNNNNNNNN.png at the capture rate (REEL_FPS); the log holds the
"REEL_SHOT name first count" and "REEL_SCAN frame" lines. Adds Turkish captions,
the logo intro and end card, the music (Freesound CC0 "Rabbit Bop" by code_box,
fetched into tools/_cache) and the game's own CC0 sound effects.
"""
import math
import os
import re
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FONT_B = os.path.join(ROOT, "assets/fonts/BarlowCondensed_700Bold.ttf")
FONT_S = os.path.join(ROOT, "assets/fonts/Inter_600SemiBold.ttf")
LOGO = os.path.join(ROOT, "assets/ui/logo.png")
SFX = os.path.join(ROOT, "assets/audio")
CACHE = os.path.join(ROOT, "tools/_cache/reel")
MUSIC_URL = "https://cdn.freesound.org/previews/575/575759_10962806-hq.ogg"   # CC0, code_box
W, H = 1080, 1920
SR = 48000
BAR = 2.4               # the music runs at 100 BPM
ORANGE = (237, 140, 51)
CREAM = (245, 240, 230)

# shot, seconds on screen, caption, sub-caption
EDIT = [
    ("hook", 2.4, "Kendi pet shop'unu aç!", ""),
    ("storefront", 2.4, "Boş dükkânla başla", "Biriktir, her şeyi sen kur"),
    ("aisle", 2.4, "Rafları doldur", "Fiyatları sen belirle"),
    ("kittens", 2.4, "Kedi ve köpek yavruları", "Besle, bak, yeni yuvasına gönder"),
    ("birds", 2.4, "Kuşlar ve papağanlar", "Kafesleri temiz tut"),
    ("aquarium", 2.4, "Akvaryum balıkları", "Kemirgen ve sürüngenler de var"),
    ("customers", 2.4, "Müşteriler kapıda!", "Her gün daha kalabalık"),
    ("checkout", 3.6, "Okut, ödemeyi al", "Kartla ya da nakitle"),
    ("night", 3.6, "Arkadaşınla co-op", "Dükkânı birlikte işletin"),
]
END = 4.8               # end card over the last night frame


def font(path, size):
    return ImageFont.truetype(path, size)


def ease_out(t):
    t = min(max(t, 0.0), 1.0)
    return 1.0 - (1.0 - t) ** 3


def back_out(t):
    t = min(max(t, 0.0), 1.0)
    c = 1.70158
    return 1 + (c + 1) * (t - 1) ** 3 + c * (t - 1) ** 2


def shadowed(layer, radius=14, opacity=150):
    """Soft dark shadow under everything drawn on an RGBA layer."""
    a = layer.split()[3].filter(ImageFilter.GaussianBlur(radius))
    sh = Image.new("RGBA", layer.size, (0, 0, 0, 0))
    sh.putalpha(a.point(lambda v: min(255, v * opacity // 255)))
    out = Image.new("RGBA", layer.size, (0, 0, 0, 0))
    out.alpha_composite(sh, (0, 6))
    out.alpha_composite(layer)
    return out


def caption_layer(title, sub):
    """Caption card: big condensed title with an orange bar, optional sub line."""
    fb = font(FONT_B, 104)
    fs = font(FONT_S, 40)
    lay = Image.new("RGBA", (W, 330), (0, 0, 0, 0))
    d = ImageDraw.Draw(lay)
    tw = d.textlength(title, font=fb)
    if tw > W - 120:
        fb = font(FONT_B, int(104 * (W - 120) / tw))
        tw = d.textlength(title, font=fb)
    sw = d.textlength(sub, font=fs) if sub else 0
    half = max(tw, sw) / 2 + 54
    back = Image.new("RGBA", lay.size, (0, 0, 0, 0))
    ImageDraw.Draw(back).rounded_rectangle((W / 2 - half, 30, W / 2 + half, 276 if sub else 204), 34,
                                           fill=(10, 11, 13, 120))
    back = back.filter(ImageFilter.GaussianBlur(2))
    d.text((W / 2, 110), title, font=fb, fill=CREAM, anchor="mm")
    d.rounded_rectangle((W / 2 - 70, 176, W / 2 + 70, 186), 5, fill=ORANGE)
    if sub:
        d.text((W / 2, 232), sub, font=fs, fill=(236, 232, 224), anchor="mm")
    back.alpha_composite(shadowed(lay, 10, 120))
    return back


def load_frames(dirpath, first, count):
    return [os.path.join(dirpath, "f%08d.png" % (first + i)) for i in range(count)]


def graded(path, zoom=1.0):
    im = Image.open(path).convert("RGB")
    if zoom > 1.0001:
        w, h = im.size
        cw, ch = w / zoom, h / zoom
        im = im.crop(((w - cw) / 2, (h - ch) / 2, (w + cw) / 2, (h + ch) / 2))
    im = im.resize((W, H), Image.LANCZOS)
    im = ImageEnhance.Contrast(im).enhance(1.06)
    im = ImageEnhance.Color(im).enhance(1.1)
    return im.filter(ImageFilter.UnsharpMask(radius=2, percent=60, threshold=2))


def vignette():
    y, x = np.mgrid[0:H, 0:W]
    r = np.sqrt(((x - W / 2) / (W / 2)) ** 2 + ((y - H / 2) / (H / 2)) ** 2)
    v = np.clip((r - 0.65) / 0.75, 0, 1) ** 1.6 * 150
    top = np.clip(1 - y / 700.0, 0, 1) ** 1.5 * 120      # keeps captions readable
    a = np.clip(v + top, 0, 200).astype(np.uint8)
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    img.putalpha(Image.fromarray(a))
    return img


def main():
    frames_dir, log_path, out = sys.argv[1:4]
    fps = int(os.environ.get("REEL_FPS", "30"))
    log = open(log_path, encoding="utf-8", errors="replace").read()
    # Movie Maker's file numbers run one behind the capture script's frame counter
    shots = {m.group(1): (int(m.group(2)) - 1, int(m.group(3)))
             for m in re.finditer(r"REEL_SHOT (\w+) (\d+) (\d+)", log)}
    scans = [int(x) - 1 for x in re.findall(r"REEL_SCAN (\d+)", log)]
    stills = [float(x) for x in os.environ.get("REEL_STILLS", "").split(",") if x]
    want = {int(round(t * fps)) for t in stills}
    vig = vignette()
    logo = Image.open(LOGO).convert("RGBA")
    def emit(im):
        if stills:
            im.convert("RGB").save("%s.still_%05.2f.jpg" % (out, n_out / fps), quality=90)
        else:
            pipe.stdin.write(im.convert("RGB").tobytes())

    pipe = None if stills else subprocess.Popen(
        ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24",
         "-s", f"{W}x{H}", "-r", str(fps), "-i", "-", "-c:v", "libx264", "-preset", "slow", "-crf", "17",
         "-pix_fmt", "yuv420p", "-movflags", "+faststart", out + ".video.mp4"], stdin=subprocess.PIPE)
    t_out = 0.0
    n_out = 0
    sfx_events = []          # (seconds, file, gain dB)
    cut_times = []
    last_frame = None
    for name, secs, title, sub in EDIT:
        first, count = shots[name]
        start_n = n_out
        end_n = int(round((t_out + secs) * fps))
        frames = load_frames(frames_dir, first, count)
        cap = caption_layer(title, sub)
        cut_times.append(t_out)
        for i in range(end_n - start_n):
            if stills and n_out not in want:
                n_out += 1
                continue
            src = frames[min(i, len(frames) - 1)]
            local = i / fps
            zoom = 1.0 + 0.07 * (1.0 - ease_out(local / 0.35))          # punch-in on the cut
            im = graded(src, zoom).convert("RGBA")
            im.alpha_composite(vig)
            if name == "hook":
                # logo pops in, caption under it
                s = 0.55 + 0.45 * back_out(local / 0.45)
                lw = int(920 * s)
                lg = logo.resize((lw, int(lw * logo.height / logo.width)), Image.LANCZOS)
                lg = shadowed(lg, 18, 170)
                im.alpha_composite(lg, (int((W - lg.width) / 2), int(560 - lg.height / 2)))
                a = ease_out((local - 0.35) / 0.3)
                if a > 0:
                    c = cap.copy()
                    c.putalpha(c.split()[3].point(lambda v, a=a: int(v * a)))
                    im.alpha_composite(c, (0, int(700 + 30 * (1 - a))))
            else:
                a_in = ease_out(local / 0.25)
                a_out = min(1.0, (secs - local) / 0.15)
                a = max(0.0, min(a_in, a_out))
                c = cap.copy()
                c.putalpha(c.split()[3].point(lambda v, a=a: int(v * a)))
                im.alpha_composite(c, (0, int(250 + 36 * (1 - a_in))))
            emit(im)
            n_out += 1
        last_frame = frames[-1]
        if name == "checkout":
            sc_first = first
            for f in scans:
                ts = t_out + (f - sc_first) / fps
                if t_out <= ts < t_out + secs:
                    sfx_events.append((ts, "scanner_beep.wav", -6))
        t_out += secs
    # end card: the last night frame freezes, blurs and darkens; the logo lands
    base = graded(last_frame).convert("RGBA")
    base.alpha_composite(vig)
    fs = font(FONT_S, 44)
    fb = font(FONT_B, 64)
    pill = Image.new("RGBA", (W, 200), (0, 0, 0, 0))
    d = ImageDraw.Draw(pill)
    txt = "ANDROID  &  PC"
    tw = d.textlength(txt, font=fb)
    d.rounded_rectangle((W / 2 - tw / 2 - 44, 20, W / 2 + tw / 2 + 44, 112), 46, fill=ORANGE)
    d.text((W / 2, 66), txt, font=fb, fill=(24, 22, 20), anchor="mm")
    d.text((W / 2, 168), "Dükkânını kur, büyüt, yönet.", font=fs, fill=CREAM, anchor="mm")
    pill = shadowed(pill, 12, 140)
    end_start = t_out
    end_n = int(round((t_out + END) * fps))
    for i in range(end_n - n_out):
        local = i / fps
        if stills and n_out not in want:
            n_out += 1
            continue
        k = ease_out(local / 0.6)
        z = 1.0 + 0.06 * (local / END)
        w2, h2 = W / z, H / z
        im = base.crop((int((W - w2) / 2), int((H - h2) / 2), int((W + w2) / 2), int((H + h2) / 2))).resize((W, H))
        im = im.filter(ImageFilter.GaussianBlur(18 * k))
        dark = Image.new("RGBA", (W, H), (8, 9, 11, int(150 * k)))
        im.alpha_composite(dark)
        s = 0.6 + 0.4 * back_out((local - 0.25) / 0.5)
        if local >= 0.25:
            lw = int(940 * s)
            lg = logo.resize((lw, int(lw * logo.height / logo.width)), Image.LANCZOS)
            im.alpha_composite(shadowed(lg, 18, 170), (int((W - lw) / 2), int(800 - lg.height / 2)))
        a = ease_out((local - 0.8) / 0.4)
        if a > 0:
            p = pill.copy()
            p.putalpha(p.split()[3].point(lambda v, a=a: int(v * a)))
            im.alpha_composite(p, (0, int(1000 + 30 * (1 - a))))
        fade = min(1.0, max(0.0, (END - local) / 0.5))
        if fade < 1.0:
            im.alpha_composite(Image.new("RGBA", (W, H), (0, 0, 0, int(255 * (1 - fade)))))
        emit(im)
        n_out += 1
    if stills:
        return
    pipe.stdin.close()
    pipe.wait()
    total = n_out / fps
    # ---- audio: music + effects
    os.makedirs(CACHE, exist_ok=True)
    music = os.path.join(CACHE, "rabbit_bop_code_box.ogg")
    if not os.path.exists(music):
        subprocess.run(["curl", "-sS", "-L", "--fail", "-o", music, MUSIC_URL], check=True)

    def pcm(path):
        r = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", path, "-ac", "2", "-ar", str(SR),
                            "-f", "f32le", "-"], capture_output=True, check=True)
        return np.frombuffer(r.stdout, dtype=np.float32).reshape(-1, 2)

    n = int(total * SR)
    mix = np.zeros((n, 2), dtype=np.float32)
    m = pcm(music)
    while len(m) < n:
        m = np.concatenate([m, pcm(music)])
    m = m[:n].copy()
    fade = int(1.4 * SR)
    m[-fade:] *= np.linspace(1, 0, fade)[:, None] ** 1.5
    mix += m * 0.8
    sfx_events += [
        (2.55, "door_chime.ogg", -9), (7.45, "puppy_bark_2.ogg", -13), (8.4, "kitten_meow_4.ogg", -9),
        (9.75, "budgie_chirp.ogg", -10), (10.9, "parrot_squawk_1.ogg", -16), (12.0, "amb_aquarium.ogg", -14),
        (19.9, "terminal_ok.wav", -10), (20.05, "coins.ogg", -12), (20.4, "amb_street.ogg", -18),
        (end_start + 0.3, "door_chime.ogg", -11),
    ]
    for ts, f, db in sfx_events:
        s = pcm(os.path.join(SFX, f))
        if f.startswith("amb_"):
            s = s[: int(2.4 * SR)].copy()
            k = int(0.3 * SR)
            s[:k] *= np.linspace(0, 1, k)[:, None]
            s[-k:] *= np.linspace(1, 0, k)[:, None]
        a = int(ts * SR)
        b = min(n, a + len(s))
        if a < n:
            mix[a:b] += s[: b - a] * (10 ** (db / 20))
    peak = np.abs(mix).max()
    if peak > 0.97:
        mix *= 0.97 / peak
    wav = out + ".audio.f32"
    mix.astype(np.float32).tofile(wav)
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", out + ".video.mp4",
                    "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", wav,
                    "-af", "loudnorm=I=-14:TP=-1.0:LRA=11", "-c:v", "copy", "-c:a", "aac", "-b:a", "192k",
                    "-ar", str(SR), "-shortest", "-movflags", "+faststart", out], check=True)
    os.remove(wav)
    os.remove(out + ".video.mp4")
    print("reel %.1f s, %d frames -> %s" % (total, n_out, out))


if __name__ == "__main__":
    main()
