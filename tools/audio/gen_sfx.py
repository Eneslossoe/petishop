#!/usr/bin/env python3
"""Synthesised sound effects -> assets/audio/*.wav (44.1 kHz, 16-bit mono)

    python3 tools/audio/gen_sfx.py

Everything is generated from noise / modal synthesis with numpy, so there are no
third-party licences involved. Variants (_1.._n) are picked at random in game.
"""
import os
import wave

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "audio")
SR = 44100
rng = np.random.default_rng(7)


def t_axis(dur):
    return np.arange(int(SR * dur)) / SR


def env_exp(dur, decay, attack=0.002):
    t = t_axis(dur)
    a = np.clip(t / attack, 0, 1)
    return a * np.exp(-t / decay)


def lp(x, cutoff):
    """One-pole low-pass (applied twice for 12 dB/oct)."""
    a = np.exp(-2 * np.pi * cutoff / SR)
    for _ in range(2):
        y = np.empty_like(x)
        acc = 0.0
        for i in range(len(x)):
            acc = (1 - a) * x[i] + a * acc
            y[i] = acc
        x = y
    return x


def lp_fast(x, cutoff):
    # FFT brick-ish low-pass with a soft knee (fast for long signals)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / SR)
    X *= 1 / (1 + (f / cutoff) ** 4)
    return np.fft.irfft(X, len(x))


def hp_fast(x, cutoff):
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / SR)
    X *= 1 / (1 + (cutoff / np.maximum(f, 1)) ** 4)
    return np.fft.irfft(X, len(x))


def bp_fast(x, lo, hi):
    return hp_fast(lp_fast(x, hi), lo)


def noise(dur):
    return rng.standard_normal(int(SR * dur))


def modal(dur, freqs, decays, amps):
    t = t_axis(dur)
    s = np.zeros_like(t)
    for f, d, a in zip(freqs, decays, amps):
        s += a * np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28)) * np.exp(-t / d)
    return s


def norm(x, peak=0.8):
    m = np.max(np.abs(x)) or 1.0
    return x / m * peak


def fade(x, ms=4):
    n = int(SR * ms / 1000)
    if n and len(x) > 2 * n:
        x[:n] *= np.linspace(0, 1, n)
        x[-n:] *= np.linspace(1, 0, n)
    return x


def save(name, x, peak=0.8):
    os.makedirs(OUT, exist_ok=True)
    x = fade(norm(np.asarray(x, dtype=np.float64), peak))
    data = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())


def pad(x, dur):
    out = np.zeros(int(SR * dur))
    out[:min(len(x), len(out))] = x[:len(out)]
    return out


# ----------------------------------------------------------------------------- foley
def footstep(surface, i):
    dur = 0.28
    heel = bp_fast(noise(dur), 60, 900) * env_exp(dur, 0.018)
    thump = modal(dur, [70 + i * 6, 118], [0.03, 0.02], [1.0, 0.4])
    if surface == "concrete":
        grit = bp_fast(noise(dur), 1800, 7000) * env_exp(dur, 0.012) * 0.35
        toe = np.roll(bp_fast(noise(dur), 300, 3000) * env_exp(dur, 0.01) * 0.5, int(SR * (0.045 + 0.01 * i)))
        s = heel * 1.0 + thump * 0.6 + grit + toe
    else:  # wood
        body = modal(dur, [190 + 15 * i, 410 + 20 * i, 780], [0.05, 0.03, 0.015], [0.8, 0.4, 0.2])
        toe = np.roll(bp_fast(noise(dur), 200, 2500) * env_exp(dur, 0.012) * 0.45, int(SR * (0.05 + 0.008 * i)))
        s = heel * 0.6 + thump * 0.5 + body * env_exp(dur, 0.06) + toe
    return s


def plastic_bag(i):
    dur = 0.42
    s = np.zeros(int(SR * dur))
    for k in range(18 + i * 3):   # crinkle impulses
        pos = int(rng.uniform(0, 0.3) * SR)
        ln = int(rng.uniform(0.004, 0.02) * SR)
        burst = bp_fast(noise(ln / SR + 0.01), 1500, 9000)[:ln] * np.exp(-np.arange(ln) / (ln / 3))
        s[pos:pos + ln] += burst * rng.uniform(0.2, 1.0)
    thud = bp_fast(noise(dur), 50, 400) * env_exp(dur, 0.04) * 1.6
    return s * np.exp(-t_axis(dur) / 0.18) + thud


def can_clink(i):
    dur = 0.5
    base = 900 + i * 70
    ring = modal(dur, [base, base * 2.32, base * 3.9, base * 5.1], [0.12, 0.07, 0.04, 0.02], [1, 0.6, 0.35, 0.2])
    tap = bp_fast(noise(dur), 2000, 9000) * env_exp(dur, 0.004) * 0.6
    thud = bp_fast(noise(dur), 80, 500) * env_exp(dur, 0.02) * 0.8
    return ring * 0.5 + tap + thud


def cardboard_tap(i, heavy=False):
    dur = 0.4
    body = modal(dur, [140 + i * 12, 320 + i * 20, 610], [0.05, 0.03, 0.02], [1.0, 0.5, 0.2])
    n = bp_fast(noise(dur), 150, 2600) * env_exp(dur, 0.03 if heavy else 0.02)
    s = body * env_exp(dur, 0.06) * 0.7 + n
    if heavy:
        s += bp_fast(noise(dur), 40, 220) * env_exp(dur, 0.07) * 2.0
    return s


def soft_place(i):
    dur = 0.25
    return bp_fast(noise(dur), 120, 1600) * env_exp(dur, 0.025) + modal(dur, [110 + 10 * i], [0.03], [0.4])


def tape_rip():
    dur = 0.7
    t = t_axis(dur)
    s = bp_fast(noise(dur), 900, 7000)
    # stick-slip modulation that speeds up
    mod = 0.5 + 0.5 * np.sign(np.sin(2 * np.pi * (35 + 60 * t) * t))
    env = np.clip(t / 0.03, 0, 1) * np.clip((dur - t) / 0.12, 0, 1)
    return s * (0.4 + 0.6 * mod) * env


def flap():
    dur = 0.35
    whoosh = bp_fast(noise(dur), 200, 1500) * np.sin(np.pi * np.clip(t_axis(dur) / 0.2, 0, 1)) * 0.3
    tap = np.roll(cardboard_tap(1) * 0.7, int(SR * 0.16))[:int(SR * dur)]
    return whoosh + tap


# ----------------------------------------------------------------------------- checkout
def scanner_beep():
    dur = 0.16
    t = t_axis(dur)
    tone = np.sin(2 * np.pi * 2740 * t) * 0.8 + np.sin(2 * np.pi * 5480 * t) * 0.15
    env = np.clip(t / 0.003, 0, 1) * np.clip((0.12 - t) / 0.01, 0, 1)
    return tone * env


def terminal_ok():
    s1 = pad(scanner_beep() * 0.7, 0.5)
    t = t_axis(0.5)
    s2 = np.sin(2 * np.pi * 1760 * t) * np.clip(t / 0.003, 0, 1) * np.clip((0.26 - t) / 0.01, 0, 1) * (t > 0.14)
    return s1 * 0.6 + s2 * 0.6


def keypad():
    dur = 0.09
    t = t_axis(dur)
    return np.sin(2 * np.pi * 1320 * t) * np.clip((0.06 - t) / 0.01, 0, 1) * 0.6 + \
        bp_fast(noise(dur), 2000, 8000) * env_exp(dur, 0.004) * 0.3


def drawer_open():
    dur = 0.9
    t = t_axis(dur)
    slide = bp_fast(noise(dur), 300, 4000) * np.clip(t / 0.05, 0, 1) * np.clip((0.35 - t) / 0.05, 0, 1) * 0.35
    bell = modal(dur, [2093, 2637], [0.35, 0.25], [0.5, 0.3]) * (t < 10)
    stop = np.roll(modal(dur, [380, 900], [0.04, 0.02], [1, 0.5]) + bp_fast(noise(dur), 200, 3000) * env_exp(dur, 0.01),
                   int(SR * 0.33))
    return slide + bell * 0.4 + stop * 0.7


def coins():
    dur = 0.6
    s = np.zeros(int(SR * dur))
    for k in range(5):
        p = int(SR * (0.02 + 0.06 * k + rng.uniform(0, 0.03)))
        f = rng.uniform(3500, 6200)
        c = modal(0.25, [f, f * 1.47, f * 2.1], [0.06, 0.04, 0.02], [1, 0.5, 0.3])
        s[p:p + len(c)] += c[:len(s) - p] * rng.uniform(0.4, 1.0)
    return s


def bills():
    dur = 0.4
    t = t_axis(dur)
    return bp_fast(noise(dur), 1200, 8000) * np.exp(-((t - 0.12) / 0.07) ** 2) * 0.8


def door_chime():
    dur = 2.4
    t = t_axis(dur)
    s = np.zeros_like(t)
    for start, f in ((0.0, 1318.5), (0.32, 1046.5)):
        tt = np.clip(t - start, 0, None)
        on = t >= start
        s += on * (np.sin(2 * np.pi * f * tt) + 0.35 * np.sin(2 * np.pi * f * 2.76 * tt) + 0.15 * np.sin(2 * np.pi * f * 5.4 * tt)) * np.exp(-tt / 0.7)
    return s


def door_move():
    dur = 0.8
    t = t_axis(dur)
    return bp_fast(noise(dur), 80, 900) * np.sin(np.pi * np.clip(t / 0.6, 0, 1)) * 0.5 + \
        np.roll(modal(dur, [95, 210], [0.08, 0.05], [1, 0.4]), int(SR * 0.55))


def ui_click():
    dur = 0.05
    return bp_fast(noise(dur), 2500, 9000) * env_exp(dur, 0.003) + modal(dur, [1900], [0.008], [0.4])


def ui_hover():
    dur = 0.04
    return bp_fast(noise(dur), 3000, 9000) * env_exp(dur, 0.002) * 0.4


def notify_good():
    dur = 0.7
    t = t_axis(dur)
    s = np.zeros_like(t)
    for st, f in ((0.0, 880.0), (0.09, 1318.5)):
        tt = np.clip(t - st, 0, None)
        s += (t >= st) * np.sin(2 * np.pi * f * tt) * np.exp(-tt / 0.18)
    return s


def notify_warn():
    dur = 0.5
    t = t_axis(dur)
    return np.sin(2 * np.pi * 440 * t) * np.exp(-t / 0.12) + np.sin(2 * np.pi * 415 * t) * np.exp(-t / 0.12) * 0.6


def cash_register():
    return pad(scanner_beep(), 0.2).tolist() + (drawer_open() * 0.9).tolist()


# ----------------------------------------------------------------------------- ambience (loops)
def loop_xfade(x, xf=1.0):
    """Make a seamless loop: the tail is cross-faded into the head."""
    n = int(SR * xf)
    w = np.linspace(0, 1, n)
    y = x[:-n].copy()
    y[:n] = x[-n:] * (1 - w) + x[:n] * w
    return y


def room_tone():
    dur = 24.0
    t = t_axis(dur)
    hvac = lp_fast(noise(dur), 380) * 0.9 + bp_fast(noise(dur), 400, 2200) * 0.08
    hum = 0.05 * np.sin(2 * np.pi * 50 * t) + 0.03 * np.sin(2 * np.pi * 100 * t) + 0.012 * np.sin(2 * np.pi * 150 * t)
    fridge = 0.03 * np.sin(2 * np.pi * 120 * t) * (0.6 + 0.4 * np.sin(2 * np.pi * 0.07 * t))
    return loop_xfade(hvac * (0.85 + 0.15 * np.sin(2 * np.pi * 0.05 * t)) + hum + fridge)


def street():
    dur = 40.0
    t = t_axis(dur)
    bed = lp_fast(noise(dur), 600) * 0.6 + bp_fast(noise(dur), 600, 3000) * 0.05
    s = bed
    for k in range(7):   # passing cars: band-limited swell with doppler-ish tilt
        c = rng.uniform(2, dur - 4)
        w = rng.uniform(1.6, 3.2)
        envc = np.exp(-((t - c) / w) ** 2)
        car = lp_fast(noise(dur), rng.uniform(500, 1100)) * envc * rng.uniform(1.2, 2.4)
        s = s + car
    for k in range(9):   # distant birds
        c = rng.uniform(0.5, dur - 1)
        f0 = rng.uniform(2800, 4200)
        tt = t - c
        on = (tt > 0) & (tt < 0.25)
        chirp = np.sin(2 * np.pi * (f0 + 2500 * tt) * tt) * np.exp(-((tt - 0.06) / 0.04) ** 2) * on
        s = s + chirp * 0.08
    return loop_xfade(s)


def aquarium():
    dur = 16.0
    t = t_axis(dur)
    bubbles = np.zeros_like(t)
    for k in range(420):
        c = int(rng.uniform(0, dur - 0.05) * SR)
        f = rng.uniform(600, 1800)
        b = np.sin(2 * np.pi * f * (1 + 2.0 * t_axis(0.03)) * t_axis(0.03)) * np.exp(-t_axis(0.03) / 0.008)
        bubbles[c:c + len(b)] += b * rng.uniform(0.1, 0.5)
    pump = lp_fast(noise(dur), 250) * 0.6 + 0.04 * np.sin(2 * np.pi * 100 * t)
    water = bp_fast(noise(dur), 400, 3000) * 0.12
    return loop_xfade(bubbles * 0.5 + pump + water)


def main():
    for i in range(4):
        save(f"step_concrete_{i + 1}", footstep("concrete", i), 0.6)
        save(f"step_wood_{i + 1}", footstep("wood", i), 0.6)
    for i in range(3):
        save(f"place_bag_{i + 1}", plastic_bag(i), 0.6)
        save(f"place_can_{i + 1}", can_clink(i), 0.5)
        save(f"place_box_{i + 1}", cardboard_tap(i), 0.6)
        save(f"place_soft_{i + 1}", soft_place(i), 0.5)
    save("box_pick", cardboard_tap(2), 0.55)
    save("box_drop", cardboard_tap(0, heavy=True), 0.8)
    save("box_flap", flap(), 0.5)
    save("tape_cut", tape_rip(), 0.55)
    save("scanner_beep", scanner_beep(), 0.45)
    save("terminal_ok", terminal_ok(), 0.45)
    save("keypad", keypad(), 0.4)
    save("drawer_open", drawer_open(), 0.6)
    save("coins", coins(), 0.5)
    save("bills", bills(), 0.5)
    save("door_chime", door_chime(), 0.45)
    save("door_move", door_move(), 0.5)
    save("ui_click", ui_click(), 0.35)
    save("ui_hover", ui_hover(), 0.2)
    save("notify_good", notify_good(), 0.4)
    save("notify_warn", notify_warn(), 0.4)
    save("amb_room", room_tone(), 0.35)
    save("amb_street", street(), 0.5)
    save("amb_aquarium", aquarium(), 0.4)
    print("sfx written to", os.path.relpath(OUT, ROOT))


if __name__ == "__main__":
    main()
