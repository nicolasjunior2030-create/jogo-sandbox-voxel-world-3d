#!/usr/bin/env python3
"""Procedural audio generator for Voxel World 3D.

Every sound effect, ambient loop and music track is synthesised here from
scratch (noise, oscillators, FFT filters, envelopes, convolution reverb), so
the game ships only original audio. Output: OGG Vorbis files in
assets/audio/{sfx,ambient,music} plus assets/audio/manifest.json.

Usage: python3 tools/gen_audio.py [--only weather,music,...]   (needs numpy + ffmpeg)
"""
import json
import os
import subprocess
import tempfile
import wave

import numpy as np

SR = 22050
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "assets", "audio")
rng = np.random.default_rng(1234)
manifest = {"sfx": {}, "ambient": {}, "music": {}}


# ---------------------------------------------------------------- primitives
def t_axis(dur):
    return np.arange(int(SR * dur)) / SR


def noise(dur):
    return rng.uniform(-1, 1, int(SR * dur))


def fft_filter(x, lo=0.0, hi=None, peaks=None, tilt=0.0):
    """Band-limit a signal with an FFT mask; peaks = [(freq, width, gain)]."""
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    m = np.ones_like(f)
    if lo > 0:
        m *= 1 / (1 + (lo / np.maximum(f, 1)) ** 4)
    if hi:
        m *= 1 / (1 + (f / hi) ** 4)
    if peaks:
        pk = np.zeros_like(f)
        for fr, w, g in peaks:
            pk += g * np.exp(-((f - fr) / w) ** 2)
        m *= 0.15 + pk
    if tilt:
        m *= (np.maximum(f, 20) / 1000.0) ** tilt
    return np.fft.irfft(X * m, n)


def env(n, a=0.005, d=0.1, s=0.0, r=0.05, hold=0.0):
    a_n, d_n, h_n, r_n = int(a * SR), int(d * SR), int(hold * SR), int(r * SR)
    e = np.zeros(n)
    i = 0
    seg = min(a_n, n - i); e[i:i + seg] = np.linspace(0, 1, seg, endpoint=False); i += seg
    seg = min(d_n, n - i); e[i:i + seg] = np.linspace(1, s if s > 0 else 0.0, seg, endpoint=False) if s > 0 else np.exp(-np.linspace(0, 5, seg)); i += seg
    seg = min(h_n, n - i)
    if seg > 0:
        e[i:i + seg] = s; i += seg
    if s > 0 and i < n:
        seg = min(r_n, n - i); e[i:i + seg] = np.linspace(s, 0, seg); i += seg
    return e


def expdec(n, k):
    return np.exp(-np.arange(n) / SR * k)


def osc(freq, dur, kind="sine", phase_mod=None):
    t = t_axis(dur)
    if np.isscalar(freq):
        ph = 2 * np.pi * freq * t
    else:
        ph = 2 * np.pi * np.cumsum(freq) / SR
    if phase_mod is not None:
        ph = ph + phase_mod
    if kind == "sine":
        return np.sin(ph)
    if kind == "saw":
        return 2 * ((ph / (2 * np.pi)) % 1.0) - 1
    if kind == "square":
        return np.sign(np.sin(ph))
    if kind == "tri":
        return 2 * np.abs(2 * ((ph / (2 * np.pi)) % 1.0) - 1) - 1
    raise ValueError(kind)


def glide(f0, f1, dur, curve=1.0):
    t = np.linspace(0, 1, int(SR * dur)) ** curve
    return f0 + (f1 - f0) * t


def norm(x, peak=0.9):
    m = np.max(np.abs(x)) + 1e-9
    return x / m * peak


def fade(x, fi=0.003, fo=0.01):
    n = len(x)
    a, b = int(fi * SR), int(fo * SR)
    if a:
        x[:a] *= np.linspace(0, 1, a)
    if b:
        x[-b:] *= np.linspace(1, 0, b)
    return x


def reverb(x, dur=1.2, mix=0.25, damp=4000):
    n = int(SR * dur)
    ir = rng.uniform(-1, 1, n) * np.exp(-np.arange(n) / SR * (6.0 / dur))
    ir = fft_filter(ir, hi=damp)
    ir[0] = 0
    L = len(x) + n
    nfft = 1 << (L - 1).bit_length()
    y = np.fft.irfft(np.fft.rfft(x, nfft) * np.fft.rfft(ir, nfft), nfft)[:len(x)]
    y = y / (np.max(np.abs(y)) + 1e-9) * np.max(np.abs(x))
    return x * (1 - mix) + y * mix


def mix_at(dst, src, pos):
    i = int(pos * SR)
    if i >= len(dst):
        return
    j = min(len(dst), i + len(src))
    dst[i:j] += src[:j - i]


def write(kind, name, x, quality=3, loop=False):
    os.makedirs(os.path.join(OUT, kind), exist_ok=True)
    x = np.clip(x, -1, 1)
    pcm = (x * 32767).astype(np.int16)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
        tmp = tf.name
    with wave.open(tmp, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    path = os.path.join(OUT, kind, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libvorbis", "-q:a", str(quality), path], check=True)
    os.remove(tmp)
    manifest[kind][name] = {"path": "res://assets/audio/%s/%s.ogg" % (kind, name), "loop": loop}


# ---------------------------------------------------------------- material sounds
MATERIALS = {
    # name: (lo, hi, decay, grains, pitch_tone)
    "grass": (300, 4500, 28, 9, 0),
    "dirt": (120, 2200, 30, 7, 0),
    "stone": (400, 6000, 45, 3, 900),
    "wood": (150, 2500, 35, 2, 320),
    "sand": (800, 7000, 22, 14, 0),
    "gravel": (250, 5000, 30, 12, 0),
    "snow": (500, 5000, 18, 10, 0),
    "cloth": (200, 2500, 30, 5, 0),
    "glass": (1500, 9000, 50, 3, 2400),
    "metal": (600, 8000, 25, 2, 1300),
}


def material_hit(mat, dur=0.18, loud=1.0, grains_mul=1.0):
    lo, hi, dec, grains, tone = MATERIALS[mat]
    n = int(SR * dur)
    out = np.zeros(n)
    g = max(1, int(grains * grains_mul))
    for k in range(g):
        gl = int(SR * rng.uniform(0.02, 0.06))
        burst = rng.uniform(-1, 1, gl) * expdec(gl, dec * rng.uniform(1.5, 3))
        pos = int(rng.uniform(0, 0.45) * n) if g > 1 else 0
        end = min(n, pos + gl)
        out[pos:end] += burst[:end - pos] * rng.uniform(0.5, 1.0)
    out = fft_filter(out, lo=lo, hi=hi)
    if tone:
        tt = osc(tone * rng.uniform(0.95, 1.05), dur) * expdec(n, dec * 1.6) * 0.35
        out = out + tt * np.max(np.abs(out))
    out *= expdec(n, dec * 0.4)
    return fade(norm(out, 0.85 * loud))


def gen_materials():
    for m in MATERIALS:
        write("sfx", "step_" + m, material_hit(m, 0.16, 0.6))
        write("sfx", "dig_" + m, material_hit(m, 0.22, 0.85, 1.3))
        write("sfx", "break_" + m, material_hit(m, 0.38, 1.0, 2.5))
        write("sfx", "place_" + m, material_hit(m, 0.14, 0.9, 0.7))


# ---------------------------------------------------------------- generic sfx
def gen_sfx():
    # item pickup pop
    n = int(SR * 0.09)
    x = osc(glide(600, 1400, 0.09, 0.5), 0.09) * expdec(n, 35)
    write("sfx", "pop", fade(norm(x, 0.6)))
    # xp ding
    x = sum(osc(f, 0.35) * expdec(int(SR * 0.35), 10 + i * 4) * a for i, (f, a) in enumerate([(1320, 1), (2640, 0.4), (1980, 0.25)]))
    write("sfx", "xp", fade(norm(x, 0.55)))
    # level up arpeggio
    out = np.zeros(int(SR * 1.0))
    for i, f in enumerate([523, 659, 784, 1046]):
        tone = (osc(f, 0.5, "tri") * 0.7 + osc(f * 2, 0.5) * 0.3) * expdec(int(SR * 0.5), 6)
        mix_at(out, tone, i * 0.1)
    write("sfx", "levelup", fade(norm(reverb(out, 0.8, 0.3), 0.7)))
    # player hurt: short vocal-ish grunt
    d = 0.22
    x = osc(glide(260, 170, d), d, "saw")
    x = fft_filter(x, peaks=[(700, 200, 1.0), (1200, 250, 0.6), (2600, 400, 0.3)])
    x = x * env(len(x), 0.01, 0.2)
    x += fft_filter(noise(d), lo=300, hi=3000) * env(len(x), 0.002, 0.05) * 0.3
    write("sfx", "hurt", fade(norm(x, 0.8)))
    # punch / hit
    d = 0.12
    x = fft_filter(noise(d), lo=60, hi=1500) * expdec(int(SR * d), 40) + osc(glide(150, 60, d), d) * expdec(int(SR * d), 30)
    write("sfx", "hit", fade(norm(x, 0.85)))
    write("sfx", "hurt_fall", fade(norm(fft_filter(noise(0.3), lo=40, hi=900) * expdec(int(SR * 0.3), 14) + osc(glide(110, 40, 0.3), 0.3) * expdec(int(SR * 0.3), 10), 0.9)))
    # critical / sword sweep
    d = 0.25
    x = fft_filter(noise(d), lo=1200, hi=6000) * env(int(SR * d), 0.06, 0.18)
    write("sfx", "swing", fade(norm(x, 0.5)))
    # eat (crunch) and drink (gulps)
    d = 0.2
    write("sfx", "eat", fade(norm(fft_filter(noise(d), lo=500, hi=5000) * (env(int(SR * d), 0.003, 0.12) * (1 + np.sin(t_axis(d) * 2 * np.pi * 28))), 0.6)))
    out = np.zeros(int(SR * 0.8))
    for i in range(3):
        g = osc(glide(300, 520, 0.12), 0.12) * env(int(SR * 0.12), 0.01, 0.1)
        mix_at(out, fft_filter(g, hi=1500), 0.05 + i * 0.25)
    write("sfx", "drink", fade(norm(out, 0.6)))
    write("sfx", "burp", fade(norm(fft_filter(osc(glide(120, 90, 0.35), 0.35, "saw"), peaks=[(500, 150, 1), (900, 200, 0.5)]) * env(int(SR * 0.35), 0.02, 0.3), 0.6)))
    # splash / swim
    d = 0.5
    x = fft_filter(noise(d), lo=300, hi=6000) * env(int(SR * d), 0.01, 0.45)
    bubbles = np.zeros(int(SR * d))
    for i in range(10):
        bd = rng.uniform(0.02, 0.05)
        b = osc(glide(rng.uniform(500, 1200), rng.uniform(1200, 2500), bd), bd) * expdec(int(SR * bd), 40)
        mix_at(bubbles, b, rng.uniform(0.0, 0.4))
    write("sfx", "splash", fade(norm(x + bubbles * 0.4, 0.7)))
    d = 0.35
    write("sfx", "swim", fade(norm(fft_filter(noise(d), lo=200, hi=2500) * env(int(SR * d), 0.08, 0.25), 0.4)))
    # bow twang & arrow hit
    d = 0.35
    x = osc(glide(220, 180, d), d, "saw") * expdec(int(SR * d), 12)
    x = fft_filter(x, hi=2500) + fft_filter(noise(d), lo=2000, hi=7000) * env(int(SR * d), 0.002, 0.06) * 0.5
    write("sfx", "bow", fade(norm(x, 0.7)))
    write("sfx", "arrow_hit", material_hit("wood", 0.12, 0.6))
    # fireball whoosh & impact
    d = 0.6
    x = fft_filter(noise(d), lo=100, hi=1800) * env(int(SR * d), 0.15, 0.4)
    write("sfx", "fireball", fade(norm(x, 0.7)))
    d = 0.5
    x = fft_filter(noise(d), lo=50, hi=3000) * expdec(int(SR * d), 9) + osc(glide(90, 40, d), d) * expdec(int(SR * d), 8) * 0.6
    write("sfx", "fire_hit", fade(norm(x, 0.85)))
    write("sfx", "explosion", fade(norm(reverb(fft_filter(noise(1.2), lo=30, hi=1500) * expdec(int(SR * 1.2), 4), 1.0, 0.3), 0.95)))
    # doors and chests
    def creak(d, f0, f1):
        x = osc(glide(f0, f1, d), d, "saw", phase_mod=np.sin(t_axis(d) * 2 * np.pi * 37) * 1.5)
        return fft_filter(x, peaks=[(900, 300, 1), (1800, 400, 0.4)]) * env(int(SR * d), 0.02, d * 0.9)
    write("sfx", "door_open", fade(norm(creak(0.35, 180, 260) * 0.6 + material_hit("wood", 0.35, 1.0) * 0.6, 0.7)))
    write("sfx", "door_close", fade(norm(material_hit("wood", 0.3, 1.0, 1.5), 0.8)))
    write("sfx", "chest_open", fade(norm(creak(0.45, 140, 220), 0.6)))
    write("sfx", "chest_close", fade(norm(material_hit("wood", 0.3, 1.0, 1.0), 0.75)))
    # UI
    d = 0.05
    write("sfx", "click", fade(norm(osc(1800, d, "tri") * expdec(int(SR * d), 80) + fft_filter(noise(d), lo=2000) * expdec(int(SR * d), 150) * 0.3, 0.5)))
    d = 0.07
    write("sfx", "click_back", fade(norm(osc(1100, d, "tri") * expdec(int(SR * d), 60), 0.45)))
    out = np.zeros(int(SR * 0.4))
    for i, f in enumerate([880, 1320]):
        mix_at(out, osc(f, 0.2, "tri") * expdec(int(SR * 0.2), 18), i * 0.07)
    write("sfx", "craft", fade(norm(out + material_hit("wood", 0.4, 0.5) * 0.4, 0.6)))
    write("sfx", "error", fade(norm(osc(220, 0.18, "square") * env(int(SR * 0.18), 0.005, 0.16) * 0.5, 0.4)))
    write("sfx", "toast", fade(norm(sum(osc(f, 0.5) * expdec(int(SR * 0.5), 6) for f in (784, 1175)), 0.4)))
    # portal / teleport / magic
    d = 1.4
    t = t_axis(d)
    x = sum(osc(110 * k * (1 + 0.01 * np.sin(t * 2 * np.pi * (0.5 + k))), d) / k for k in range(1, 7))
    x *= (0.6 + 0.4 * np.sin(t * 2 * np.pi * 3.0)) * env(len(t), 0.3, 1.0)
    write("sfx", "portal", fade(norm(reverb(x, 1.0, 0.35), 0.6)))
    d = 0.45
    x = osc(glide(1600, 200, d, 0.6), d) * env(int(SR * d), 0.005, 0.4) + fft_filter(noise(d), lo=2000) * env(int(SR * d), 0.005, 0.2) * 0.2
    write("sfx", "teleport", fade(norm(reverb(x, 0.6, 0.3), 0.6)))
    # boss sounds
    d = 1.0
    x = fft_filter(noise(d), lo=30, hi=500) * env(int(SR * d), 0.005, 0.9) + osc(glide(60, 30, d), d) * expdec(int(SR * d), 3)
    write("sfx", "slam", fade(norm(x, 0.95)))
    d = 1.6
    x = osc(glide(90, 60, d), d, "saw", phase_mod=np.sin(t_axis(d) * 2 * np.pi * 9) * 3)
    x = fft_filter(x, peaks=[(400, 150, 1), (900, 200, 0.6), (1700, 300, 0.3)]) * env(int(SR * d), 0.1, 1.4)
    write("sfx", "boss_roar", fade(norm(reverb(x, 1.2, 0.3), 0.9)))
    write("sfx", "boss_spawn", fade(norm(reverb(osc(glide(40, 120, 2.0), 2.0, "saw") * env(int(SR * 2.0), 0.5, 1.5) * 0.6
        + fft_filter(noise(2.0), lo=40, hi=700) * env(int(SR * 2.0), 0.8, 1.2), 1.5, 0.4), 0.9)))
    # misc
    write("sfx", "shear", fade(norm(sum(fft_filter(noise(0.08), lo=3000, hi=9000) * expdec(int(SR * 0.08), 50) for _ in range(1)) , 0.5)))
    write("sfx", "milk", fade(norm(fft_filter(noise(0.4), lo=400, hi=2500) * env(int(SR * 0.4), 0.05, 0.3), 0.4)))
    write("sfx", "fizz", fade(norm(fft_filter(noise(0.5), lo=2500, hi=9000) * env(int(SR * 0.5), 0.01, 0.45), 0.5)))
    write("sfx", "ignite", fade(norm(fft_filter(noise(0.3), lo=1500, hi=8000) * env(int(SR * 0.3), 0.003, 0.2) + material_hit("metal", 0.3, 0.6) * 0.5, 0.6)))
    write("sfx", "lava_pop", fade(norm(osc(glide(180, 60, 0.15), 0.15) * expdec(int(SR * 0.15), 25) + fft_filter(noise(0.15), lo=100, hi=1200) * expdec(int(SR * 0.15), 30), 0.6)))
    write("sfx", "furnace", fade(norm(sum(fft_filter(noise(0.6), lo=1000, hi=6000) * (rng.uniform(0, 1, int(SR * 0.6)) > 0.997) for _ in range(2)) + 0.0001, 0.5)))
    write("sfx", "death", fade(norm(reverb(osc(glide(300, 80, 0.8), 0.8, "saw") * env(int(SR * 0.8), 0.01, 0.75), 0.8, 0.3) * 0.5, 0.6)))
    write("sfx", "thunder", fade(norm(reverb(fft_filter(noise(2.5), lo=20, hi=400) * expdec(int(SR * 2.5), 2.0), 2.0, 0.4), 0.9)))


# ---------------------------------------------------------------- creature voices
def voice(f0, f1, dur, formants, vib=0.0, vib_rate=6.0, kind="saw", breath=0.1, a=0.03):
    t = t_axis(dur)
    f = glide(f0, f1, dur)[:len(t)] * (1 + vib * np.sin(2 * np.pi * vib_rate * t))
    x = osc(f, dur, kind)
    x = fft_filter(x, peaks=formants)
    if breath:
        x += fft_filter(noise(dur), lo=500, hi=5000) * breath
    return fade(x * env(len(t), a, dur * 0.85, 0.0))


def gen_mobs():
    V = {
        "cow_idle": voice(140, 110, 1.0, [(500, 150, 1), (900, 180, 0.5)], 0.02, 5),
        "cow_hurt": voice(180, 140, 0.4, [(600, 150, 1), (1100, 200, 0.5)], 0.03, 9),
        "pig_idle": voice(220, 180, 0.25, [(800, 200, 1), (1600, 250, 0.4)], 0.0, 0, breath=0.4),
        "pig_hurt": voice(400, 300, 0.3, [(900, 200, 1), (1800, 300, 0.5)], 0.05, 15, breath=0.3),
        "sheep_idle": voice(330, 300, 0.8, [(700, 180, 1), (1300, 220, 0.6)], 0.06, 11),
        "sheep_hurt": voice(380, 320, 0.4, [(800, 180, 1), (1500, 220, 0.6)], 0.08, 13),
        "chicken_idle": np.concatenate([voice(700, 900, 0.08, [(1500, 400, 1), (3000, 600, 0.5)], kind="square", a=0.005) for _ in range(3)]),
        "chicken_hurt": voice(900, 1200, 0.2, [(1600, 400, 1), (3200, 600, 0.5)], 0.05, 20, kind="square"),
        "horse_idle": voice(500, 300, 1.0, [(900, 250, 1), (1800, 300, 0.6)], 0.12, 14),
        "horse_hurt": voice(450, 350, 0.4, [(900, 250, 1), (2000, 300, 0.6)], 0.08, 16),
        "wolf_idle": np.concatenate([voice(420, 300, 0.12, [(900, 250, 1), (1800, 300, 0.4)], a=0.005, breath=0.3), np.zeros(int(SR * 0.08)),
                                     voice(400, 280, 0.12, [(850, 250, 1), (1700, 300, 0.4)], a=0.005, breath=0.3)]),
        "wolf_hurt": voice(800, 500, 0.3, [(1200, 300, 1), (2400, 400, 0.4)], 0.05, 18),
        "cat_idle": voice(600, 450, 0.6, [(1000, 300, 1), (2200, 400, 0.5)], 0.03, 6, kind="tri"),
        "cat_hurt": voice(900, 700, 0.3, [(1200, 300, 1), (2600, 400, 0.6)], 0.06, 15),
        "rabbit_idle": voice(1600, 1800, 0.06, [(2500, 600, 1)], kind="sine", breath=0.5, a=0.005),
        "rabbit_hurt": voice(1400, 1000, 0.15, [(2000, 500, 1)], kind="tri", breath=0.2),
        "villager_idle": voice(180, 150, 0.45, [(400, 120, 1), (1000, 200, 0.4)], 0.04, 4, breath=0.05),
        "villager_hurt": voice(250, 180, 0.3, [(500, 150, 1), (1200, 200, 0.5)], 0.06, 9),
        "zombie_idle": voice(95, 75, 1.3, [(450, 120, 1), (800, 150, 0.6)], 0.05, 3, breath=0.35),
        "zombie_hurt": voice(130, 90, 0.4, [(500, 120, 1), (900, 150, 0.6)], 0.05, 7, breath=0.3),
        "spider_idle": fft_filter(noise(0.6), lo=2500, hi=8000) * env(int(SR * 0.6), 0.1, 0.45) * (0.6 + 0.4 * np.sin(t_axis(0.6) * 2 * np.pi * 30)),
        "crawler_idle": fft_filter(noise(0.5), lo=1500, hi=5000) * env(int(SR * 0.5), 0.02, 0.45) * (np.sin(t_axis(0.5) * 2 * np.pi * 18) > 0.2),
        "wraith_idle": voice(1300, 900, 1.0, [(1800, 400, 1), (3500, 600, 0.6)], 0.08, 7, breath=0.3),
        "wraith_hurt": voice(1600, 1200, 0.4, [(2000, 400, 1), (3800, 600, 0.6)], 0.08, 12, breath=0.3),
        "imp_idle": np.concatenate([voice(600 + 80 * k, 500 + 80 * k, 0.09, [(1300, 300, 1)], a=0.005, breath=0.1) for k in range(4)]),
        "imp_hurt": voice(800, 600, 0.3, [(1400, 300, 1), (2500, 400, 0.4)], 0.1, 20),
        "ash_idle": fft_filter(noise(1.2), lo=40, hi=400) * env(int(SR * 1.2), 0.3, 0.9) + voice(70, 60, 1.2, [(300, 100, 1)], breath=0.0) * 0.5,
        "ash_hurt": voice(110, 80, 0.4, [(400, 100, 1), (800, 150, 0.4)], 0.05, 6, breath=0.4),
        "wisp_idle": sum(osc(f, 1.0) * expdec(int(SR * 1.0), 3 + i) for i, f in enumerate([1568, 1976, 2349])),
        "wisp_hurt": sum(osc(f, 0.4, "tri") * expdec(int(SR * 0.4), 9) for f in [1200, 1700]),
        "stalker_idle": voice(70, 55, 1.4, [(250, 80, 1), (600, 120, 0.4)], 0.15, 2.5, breath=0.2),
        "stalker_hurt": voice(160, 90, 0.5, [(400, 100, 1), (900, 150, 0.5)], 0.1, 10, breath=0.3),
        "golem_idle": fft_filter(noise(1.5), lo=25, hi=250) * env(int(SR * 1.5), 0.4, 1.0) * 1.2,
        "golem_hurt": material_hit("stone", 0.4, 1.0, 3.0),
        "warden_idle": voice(55, 50, 2.0, [(220, 60, 1), (500, 100, 0.5)], 0.08, 1.5, breath=0.1) + sum(osc(f, 2.0) * 0.1 for f in (660, 990)) * env(int(SR * 2.0), 0.5, 1.4),
        "warden_hurt": voice(140, 80, 0.6, [(300, 80, 1), (700, 120, 0.5)], 0.1, 8),
        "skeleton_idle": np.sum([np.pad(material_hit("wood", 0.05, 0.8), (int(SR * 0.07 * k), 0))[:int(SR * 0.5)] if int(SR * 0.07 * k) < int(SR * 0.5) else np.zeros(int(SR * 0.5)) for k in range(5)], axis=0) if False else None,
        "mob_hurt": voice(300, 220, 0.25, [(700, 200, 1), (1400, 300, 0.5)], 0.05, 10),
        "mob_death": voice(260, 120, 0.7, [(600, 200, 1), (1200, 300, 0.5)], 0.05, 6),
    }
    # skeleton rattle: clicks
    out = np.zeros(int(SR * 0.5))
    for k in range(6):
        mix_at(out, material_hit("wood", 0.05, 1.0, 0.5), 0.03 + k * 0.07 + rng.uniform(-0.01, 0.01))
    V["skeleton_idle"] = out
    V["skeleton_hurt"] = out[: int(SR * 0.3)] * 1.0 + voice(500, 300, 0.3, [(1000, 300, 1)], breath=0.4)[: int(SR * 0.3)] * 0.3
    for k, v in V.items():
        if v is None:
            continue
        write("sfx", k, fade(norm(np.asarray(v, dtype=float), 0.75)))


# ---------------------------------------------------------------- ambient loops
def make_loop(x, xfade=1.0):
    n = int(SR * xfade)
    head, body = x[:n], x[n:]
    body[-n:] = body[-n:] * np.linspace(1, 0, n) + head * np.linspace(0, 1, n)
    return body


def gen_ambient():
    d = 14.0
    t = t_axis(d + 1)
    wind = fft_filter(noise(d + 1), lo=80, hi=900) * (0.55 + 0.45 * np.sin(2 * np.pi * t / 7.0) ** 2)
    birds = np.zeros(len(t))
    for i in range(9):
        bd = rng.uniform(0.08, 0.25)
        f0 = rng.uniform(2200, 3800)
        b = osc(glide(f0, f0 * rng.uniform(0.8, 1.3), bd), bd) * env(int(SR * bd), 0.01, bd * 0.8)
        for r in range(rng.integers(1, 4)):
            mix_at(birds, b * 0.5, rng.uniform(0.5, d - 0.5) if r == 0 else 0)
    write("ambient", "amb_day", make_loop(norm(wind * 0.6 + birds * 0.25, 0.5)), 2, True)
    # night: crickets
    night = fft_filter(noise(d + 1), lo=80, hi=500) * 0.35
    cr = np.zeros(len(t))
    for i in range(int(d * 3)):
        f = rng.uniform(4200, 4800)
        cd = 0.12
        chirp = osc(f, cd) * (np.sin(2 * np.pi * 45 * t_axis(cd)) > 0) * env(int(SR * cd), 0.005, 0.1)
        mix_at(cr, chirp * rng.uniform(0.2, 0.6), rng.uniform(0, d))
    write("ambient", "amb_night", make_loop(norm(night + cr * 0.4, 0.45)), 2, True)
    # cave: drone + drips
    drone = fft_filter(noise(d + 1), lo=30, hi=180) * 1.5 + osc(55, d + 1) * 0.05
    drips = np.zeros(len(t))
    for i in range(10):
        dd = 0.2
        drip = osc(glide(rng.uniform(1400, 2200), 700, dd, 0.3), dd) * expdec(int(SR * dd), 25)
        mix_at(drips, drip, rng.uniform(0, d))
    write("ambient", "amb_cave", make_loop(norm(reverb(drone + drips * 0.5, 1.5, 0.4), 0.45)), 2, True)
    # underwater
    uw = fft_filter(noise(d + 1), lo=20, hi=300) * (0.7 + 0.3 * np.sin(2 * np.pi * t / 3.0))
    write("ambient", "amb_underwater", make_loop(norm(uw, 0.5)), 2, True)
    # volcanic: rumble + crackles
    rum = fft_filter(noise(d + 1), lo=20, hi=200) * (0.6 + 0.4 * np.sin(2 * np.pi * t / 5.0))
    crack = fft_filter(noise(d + 1), lo=1500, hi=7000) * (rng.uniform(0, 1, len(t)) > 0.9993) * 8
    write("ambient", "amb_volcanic", make_loop(norm(rum + crack, 0.55)), 2, True)
    # mystic: shimmering pad
    pad = np.zeros(len(t))
    for f in [220, 277.2, 329.6, 440, 554.4]:
        pad += osc(f * (1 + 0.003 * np.sin(2 * np.pi * t * rng.uniform(0.1, 0.3))), d + 1) * (0.5 + 0.5 * np.sin(2 * np.pi * t / rng.uniform(4, 9) + rng.uniform(0, 6)))
    write("ambient", "amb_mystic", make_loop(norm(reverb(pad, 2.0, 0.5) + fft_filter(noise(d + 1), lo=3000, hi=9000) * 0.05, 0.35)), 2, True)
    # rain-like lava/water flow loop (near liquids)
    flow = fft_filter(noise(d + 1), lo=300, hi=3000) * (0.8 + 0.2 * np.sin(2 * np.pi * t / 2.3))
    write("ambient", "amb_water", make_loop(norm(flow, 0.4)), 2, True)


# ---------------------------------------------------------------- music
def piano(freq, dur, vel=1.0):
    n = int(SR * dur)
    t = np.arange(n) / SR
    x = np.zeros(n)
    for h, a in [(1, 1.0), (2, 0.5), (3, 0.25), (4, 0.15), (5, 0.08), (6, 0.05)]:
        x += a * np.sin(2 * np.pi * freq * h * t * (1 + 0.0004 * h * h)) * np.exp(-t * (1.6 + h * 0.9))
    x *= np.minimum(1, t / 0.004)
    return x * vel


def bell(freq, dur, vel=1.0):
    n = int(SR * dur)
    t = np.arange(n) / SR
    x = np.sin(2 * np.pi * freq * t + 1.5 * np.sin(2 * np.pi * freq * 3.5 * t) * np.exp(-t * 3)) * np.exp(-t * 1.5)
    return x * vel * np.minimum(1, t / 0.002)


def pad_tone(freqs, dur):
    n = int(SR * dur)
    t = np.arange(n) / SR
    x = np.zeros(n)
    for f in freqs:
        for det in (0.997, 1.003):
            x += osc(f * det, dur, "saw") * 0.2
    x = fft_filter(x, hi=1200)
    e = np.minimum(1, t / 1.5) * np.minimum(1, (dur - t) / 1.5)
    return x * e


def midi(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def compose(name, seed, key, scale, chords, bpm, bars, inst="piano", pad=True, bass=True, density=0.6, reverb_mix=0.35):
    r = np.random.default_rng(seed)
    beat = 60.0 / bpm
    bar = beat * 4
    total = bars * bar + 3.0
    out = np.zeros(int(SR * total))
    voice_fn = piano if inst == "piano" else bell
    melody_deg = 0
    for b in range(bars):
        ch = chords[b % len(chords)]
        root = key + ch[0]
        tones = [root + i for i in ch[1]]
        if pad:
            mix_at(out, pad_tone([midi(n - 12) for n in tones], bar + 1.0) * 0.18, b * bar)
        if bass:
            for k in range(2):
                mix_at(out, piano(midi(root - 24), beat * 2, 0.55), b * bar + k * beat * 2)
        # arpeggio
        if b % 2 == 1 or r.random() < 0.5:
            for k in range(8):
                if r.random() < 0.7:
                    n = tones[k % len(tones)] + (12 if k >= 4 else 0)
                    mix_at(out, voice_fn(midi(n), beat * 1.5, 0.22), b * bar + k * beat * 0.5)
        # melody
        k = 0.0
        while k < 4.0:
            dur = r.choice([0.5, 1.0, 1.0, 1.5, 2.0])
            if r.random() < density and b >= 1:
                melody_deg = int(np.clip(melody_deg + r.choice([-2, -1, -1, 0, 1, 1, 2, 3]), -3, 9))
                octave, idx = divmod(melody_deg, len(scale))
                n = key + 12 + scale[idx] + 12 * octave
                if r.random() < 0.6:   # pull towards chord tones
                    n = min([t + 12 * round((n - t) / 12) for t in tones], key=lambda q: abs(q - n))
                mix_at(out, voice_fn(midi(n), beat * dur + 1.0, 0.45), b * bar + k * beat)
            k += dur
    out = reverb(out, 2.5, reverb_mix, 5000)
    fl = int(SR * 3.0)
    out[-fl:] *= np.linspace(1, 0, fl)
    write("music", name, norm(out, 0.6), 2)


MAJ_PENTA = [0, 2, 4, 7, 9]
MIN_PENTA = [0, 3, 5, 7, 10]
DORIAN = [0, 2, 3, 5, 7, 9, 10]
LYDIAN = [0, 2, 4, 6, 7, 9, 11]
I, IV, V, vi, ii, iii = (0, [0, 4, 7]), (5, [0, 4, 7]), (7, [0, 4, 7]), (9, [0, 3, 7]), (2, [0, 3, 7]), (4, [0, 3, 7])


def gen_music():
    compose("menu_theme", 11, 60, MAJ_PENTA, [I, vi, IV, V, I, iii, IV, V], 72, 24, "piano")
    compose("day_meadow", 22, 62, MAJ_PENTA, [I, IV, vi, V], 80, 24, "piano", density=0.55)
    compose("day_horizon", 33, 57, LYDIAN, [I, (2, [0, 4, 7]), vi, IV], 66, 22, "bell", density=0.5)
    compose("night_stars", 44, 57, MIN_PENTA, [(0, [0, 3, 7]), (8, [0, 4, 7]), (3, [0, 4, 7]), (10, [0, 4, 7])], 58, 20, "bell", density=0.4, reverb_mix=0.5)
    compose("volcanic_depths", 55, 50, DORIAN, [(0, [0, 3, 7]), (10, [0, 4, 7]), (5, [0, 4, 7]), (0, [0, 3, 7])], 64, 18, "piano", density=0.45)
    compose("mystic_dream", 66, 64, LYDIAN, [(0, [0, 4, 7, 11]), (2, [0, 4, 7]), (9, [0, 3, 7]), (6, [0, 3, 6])], 54, 18, "bell", density=0.4, reverb_mix=0.55)
    compose("boss_battle", 77, 52, [0, 1, 3, 5, 7, 8, 10], [(0, [0, 3, 7]), (1, [0, 4, 7]), (0, [0, 3, 7]), (10, [0, 4, 7])], 132, 20, "piano", density=0.85, reverb_mix=0.2)


# ---------------------------------------------------------------- weather
def gen_weather():
    """Rain and snow loops and thunder. Uses its own random generator, so it gives
    the same files whether it runs alone (--only weather) or with everything."""
    global rng
    saved, rng = rng, np.random.default_rng(4321)
    d = 14.0
    t = t_axis(d + 1)
    # rain: steady hiss, a low body and many small drops
    hiss = fft_filter(noise(d + 1), lo=600, hi=9000, tilt=-0.4) * (0.85 + 0.15 * np.sin(2 * np.pi * t / 4.3))
    body = fft_filter(noise(d + 1), lo=90, hi=500) * 0.5
    drops = np.zeros(len(t))
    for i in range(int(d * 60)):
        dd = rng.uniform(0.004, 0.012)
        drop = fft_filter(noise(dd + 0.01), lo=1500, hi=7000)[:int(SR * dd)] * expdec(int(SR * dd), 300)
        mix_at(drops, drop * rng.uniform(0.2, 1.0), rng.uniform(0, d))
    write("ambient", "amb_rain", make_loop(norm(hiss * 0.55 + body + drops * 0.6, 0.5)), 2, True)
    # snow: soft wind that rises and falls
    gust = 0.55 + 0.45 * np.sin(2 * np.pi * t / 9.0) ** 2
    wind = fft_filter(noise(d + 1), lo=60, hi=520) * gust + fft_filter(noise(d + 1), lo=2500, hi=6000) * 0.04
    write("ambient", "amb_snow", make_loop(norm(wind, 0.4)), 2, True)
    # thunder: a sharp crack and a long rumble (near), or only the rumble (far)
    for name, crack_amt, dur, hi in (("thunder_near", 1.0, 5.0, 320), ("thunder_far", 0.0, 4.5, 200)):
        n = int(SR * dur)
        rumble = fft_filter(noise(dur), lo=22, hi=hi)
        shape = np.zeros(n)
        for k in range(7):
            start = rng.uniform(0.0, dur * 0.45)
            ln = rng.uniform(0.8, 2.6)
            a = int(SR * start)
            m = min(n - a, int(SR * ln))
            shape[a:a + m] += env(m, 0.08, ln * 0.6) * rng.uniform(0.4, 1.0)
        x = rumble * (shape / (shape.max() + 1e-9)) * env(n, 0.25 if crack_amt == 0 else 0.02, dur * 0.85)
        if crack_amt > 0:
            cl = int(SR * 0.35)
            crack = fft_filter(noise(0.35), lo=300, hi=9000) * expdec(cl, 14)
            for k in range(3):
                mix_at(x, crack * rng.uniform(0.4, 1.0) * 0.8, rng.uniform(0.0, 0.25))
        write("sfx", name, fade(norm(reverb(x, 2.0, 0.35, 2500), 0.9), 0.002, 0.3))
    rng = saved


if __name__ == "__main__":
    import sys
    GENERATORS = {"materials": gen_materials, "sfx": gen_sfx, "mobs": gen_mobs,
                  "ambient": gen_ambient, "music": gen_music, "weather": gen_weather}
    manifest_path = os.path.join(OUT, "manifest.json")
    if "--only" in sys.argv:
        # regenerate some groups only and keep the rest of the manifest
        with open(manifest_path) as f:
            manifest.update(json.load(f))
        for group in sys.argv[sys.argv.index("--only") + 1].split(","):
            GENERATORS[group]()
    else:
        for gen in GENERATORS.values():
            gen()
    with open(manifest_path, "w") as f:
        json.dump(manifest, f, indent=1, sort_keys=True)
    total = sum(len(v) for v in manifest.values())
    print("generated", total, "audio files")
