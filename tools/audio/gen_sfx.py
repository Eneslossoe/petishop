#!/usr/bin/env python3
"""Synthesised electronic UI tones -> assets/audio/*.wav (44.1 kHz, 16-bit mono)

    python3 tools/audio/gen_sfx.py

Only the sounds of electronic devices (UI clicks, scanner and card-terminal beeps,
notifications) are synthesised; every physical sound is a CC0 recording fetched by
tools/audio/fetch_freesound.py.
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


def main():
    save("scanner_beep", scanner_beep(), 0.45)
    save("terminal_ok", terminal_ok(), 0.45)
    save("keypad", keypad(), 0.4)
    save("ui_click", ui_click(), 0.35)
    save("ui_hover", ui_hover(), 0.2)
    save("notify_good", notify_good(), 0.4)
    save("notify_warn", notify_warn(), 0.4)
    print("ui sounds written to", os.path.relpath(OUT, ROOT))

if __name__ == "__main__":
    main()
