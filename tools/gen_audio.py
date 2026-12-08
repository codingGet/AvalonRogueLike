"""程序合成全部音效和背景音乐（不使用任何外部素材）。

用法:  python -I tools/gen_audio.py [输出目录，默认 assets/audio]
输出:  sfx/*.wav（单声道）  music/*.wav（立体声、可无缝循环）
"""
from __future__ import annotations

import sys
import wave
from pathlib import Path

import numpy as np
from scipy import signal

SR = 44100
RNG = np.random.default_rng(20261208)   # 固定种子：每次生成结果一样


# ------------------------------------------------------------------ 基础构件

def t_axis(dur: float) -> np.ndarray:
    return np.arange(int(dur * SR)) / SR


def sweep(f0: float, f1: float, n: int, curve: str = "exp") -> np.ndarray:
    x = np.linspace(0.0, 1.0, n)
    if curve == "exp":
        return f0 * (f1 / f0) ** x
    return f0 + (f1 - f0) * x


def osc(freq, n: int | None = None, shape: str = "sine", phase: float = 0.0) -> np.ndarray:
    freq = np.broadcast_to(np.asarray(freq, dtype=float), (n,)) if n else np.asarray(freq, dtype=float)
    ph = np.cumsum(freq) / SR + phase
    frac = ph % 1.0
    if shape == "sine":
        return np.sin(2 * np.pi * ph)
    if shape == "saw":
        return 2.0 * frac - 1.0
    if shape == "square":
        return np.where(frac < 0.5, 1.0, -1.0)
    if shape == "tri":
        return 4.0 * np.abs(frac - 0.5) - 1.0
    raise ValueError(shape)


def noise(n: int) -> np.ndarray:
    return RNG.uniform(-1.0, 1.0, n)


def butter(x: np.ndarray, kind: str, cutoff, order: int = 2) -> np.ndarray:
    nyq = SR / 2
    wn = np.clip(np.asarray(cutoff, dtype=float) / nyq, 1e-4, 0.999)
    b, a = signal.butter(order, wn, btype=kind)
    return signal.lfilter(b, a, x)


def sweep_filter(x: np.ndarray, kind: str, f0: float, f1: float, blocks: int = 48, curve: str = "exp") -> np.ndarray:
    """分块改变截止频率的滤波（带状态延续，听感上是平滑扫频）。"""
    out = np.zeros_like(x)
    edges = np.linspace(0, len(x), blocks + 1).astype(int)
    freqs = sweep(f0, f1, blocks, curve)
    zi = None
    for i in range(blocks):
        seg = x[edges[i]:edges[i + 1]]
        if len(seg) == 0:
            continue
        wn = min(max(freqs[i] / (SR / 2), 1e-4), 0.999)
        b, a = signal.butter(2, wn, btype=kind)
        if zi is None:
            zi = signal.lfilter_zi(b, a) * seg[0]
        out[edges[i]:edges[i + 1]], zi = signal.lfilter(b, a, seg, zi=zi)
    return out


def env_exp(n: int, decay: float, attack: float = 0.002) -> np.ndarray:
    t = np.arange(n) / SR
    a = np.clip(t / max(attack, 1e-5), 0.0, 1.0)
    return a * np.exp(-t / decay)


def env_ar(n: int, attack: float, release: float) -> np.ndarray:
    t = np.arange(n) / SR
    up = np.clip(t / max(attack, 1e-5), 0, 1)
    down = np.clip((n / SR - t) / max(release, 1e-5), 0, 1)
    return np.minimum(up, down)


def drive(x: np.ndarray, amount: float) -> np.ndarray:
    return np.tanh(x * amount) / np.tanh(amount)


def reverb(x: np.ndarray, room: float = 0.35, mix: float = 0.25, tail: float = 0.6) -> np.ndarray:
    """几条反馈梳状滤波 + 全通，够用的小房间混响。"""
    n = len(x) + int(tail * SR)
    x = x.copy()
    f = min(len(x), int(0.03 * SR))
    x[-f:] *= np.linspace(1.0, 0.0, f) ** 2   # 干声尾部淡出，避免截断产生咔哒
    dry = np.zeros(n)
    dry[:len(x)] = x
    wet = np.zeros(n)
    for ms, g in ((29.7, 0.80), (37.1, 0.78), (41.1, 0.76), (43.7, 0.74)):
        d = int(ms * SR / 1000)
        gg = g * (0.6 + room * 0.4)
        b = np.zeros(d + 1)
        b[0] = 1.0
        a = np.zeros(d + 1)
        a[0] = 1.0
        a[d] = -gg
        wet += signal.lfilter(b, a, dry)
    for ms in (5.0, 1.7):
        d = int(ms * SR / 1000)
        b = np.zeros(d + 1)
        b[0] = -0.7
        b[d] = 1.0
        a = np.zeros(d + 1)
        a[0] = 1.0
        a[d] = -0.7
        wet = signal.lfilter(b, a, wet)
    wet = butter(wet, "low", 6000)
    return dry * (1 - mix) + wet * mix * 0.25


def bells(freq: float, n: int, decay: float, partials=((1, 1.0), (2.76, 0.5), (5.4, 0.25), (8.93, 0.12))) -> np.ndarray:
    out = np.zeros(n)
    for ratio, amp in partials:
        out += amp * osc(freq * ratio, n) * env_exp(n, decay / ratio ** 0.5)
    return out


def mix_at(dst: np.ndarray, src: np.ndarray, at: float, gain: float = 1.0) -> None:
    i = int(at * SR)
    if i >= len(dst):
        return
    m = min(len(src), len(dst) - i)
    dst[i:i + m] += src[:m] * gain


def finish(x: np.ndarray, peak_db: float = -3.0) -> np.ndarray:
    x = x - np.mean(x)
    fade = min(len(x), int(0.006 * SR))
    x[-fade:] *= np.linspace(1, 0, fade)
    x[:32] *= np.linspace(0, 1, 32)
    p = np.max(np.abs(x)) or 1.0
    return x / p * 10 ** (peak_db / 20)


def note(name: str) -> float:
    """'D3' / 'A#4' / 'Bb2' → 频率。"""
    names = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
    k = names[name[0]]
    i = 1
    if name[i] == "#":
        k += 1
        i += 1
    elif name[i] == "b":
        k -= 1
        i += 1
    octave = int(name[i:])
    midi = 12 * (octave + 1) + k
    return 440.0 * 2 ** ((midi - 69) / 12)


# ------------------------------------------------------------------ 音效

def sfx_swing(low: float = 1.0) -> np.ndarray:
    n = int(0.24 * SR)
    x = noise(n)
    body = sweep_filter(x, "low", 900 * low, 4200 * low)
    body = sweep_filter(body, "high", 300 * low, 1200 * low)
    e = np.sin(np.linspace(0, np.pi, n)) ** 1.6
    whoosh = osc(sweep(260 * low, 520 * low, n), n) * 0.12
    return finish((body * 1.6 + whoosh) * e, -4.0)


def sfx_thrust() -> np.ndarray:
    n = int(0.18 * SR)
    x = sweep_filter(noise(n), "high", 1500, 5000) * env_exp(n, 0.05, 0.004)
    ring = bells(2100, n, 0.08, ((1, 1.0), (1.51, 0.6), (2.37, 0.3))) * 0.35
    return finish(x + ring, -4.0)


def sfx_hit(heavy: bool = False) -> np.ndarray:
    dur = 0.38 if heavy else 0.24
    n = int(dur * SR)
    thud = osc(sweep(150 if heavy else 190, 40 if heavy else 60, n), n) * env_exp(n, 0.12 if heavy else 0.07)
    crunch = butter(noise(n), "bandpass", [700, 4500]) * env_exp(n, 0.035 if heavy else 0.025)
    click = butter(noise(n), "high", 4000) * env_exp(n, 0.006)
    x = drive(thud * 1.4 + crunch * 0.9 + click * 0.6, 3.0 if heavy else 2.0)
    if heavy:
        x = reverb(x, 0.3, 0.2, 0.3)
    return finish(x, -2.0 if heavy else -3.0)


def sfx_enemy_die() -> np.ndarray:
    n = int(0.5 * SR)
    f = sweep(1100, 70, n)
    zap = (osc(f, n, "square") * 0.5 + osc(f * 1.5, n, "saw") * 0.3) * env_exp(n, 0.16)
    crush = np.round(zap * 14) / 14                   # 轻度位压缩：电子碎裂感
    crackle = butter(noise(n), "high", 2500) * (RNG.random(n) < 0.015) * env_exp(n, 0.12) * 1.2
    boom = osc(sweep(130, 45, n), n) * env_exp(n, 0.11)
    return finish(butter(crush, "low", 4500) * 0.8 + crackle + boom * 1.2, -3.0)


def sfx_boss_die() -> np.ndarray:
    n = int(2.2 * SR)
    rumble = sweep_filter(noise(n), "low", 3000, 120) * env_exp(n, 0.7, 0.01)
    sub = osc(sweep(80, 28, n), n) * env_exp(n, 0.8)
    zap = osc(sweep(1400, 50, n, "exp"), n, "saw") * env_exp(n, 0.35) * 0.4
    x = drive(rumble * 1.2 + sub * 1.2 + zap, 2.5)
    return finish(reverb(x, 0.7, 0.4, 1.2), -1.5)


def sfx_hurt() -> np.ndarray:
    n = int(0.34 * SR)
    thump = osc(sweep(110, 42, n), n) * env_exp(n, 0.1)
    buzz = osc(105, n, "saw") * (0.6 + 0.4 * osc(32, n, "square")) * env_exp(n, 0.12)
    buzz = butter(buzz, "low", 1800)
    return finish(drive(thump * 1.5 + buzz * 0.7, 3.0), -2.5)


def sfx_dash() -> np.ndarray:
    n = int(0.26 * SR)
    x = sweep_filter(noise(n), "high", 700, 6500)
    e = env_ar(n, 0.05, 0.2)
    return finish(x * e, -6.0)


def sfx_bolt(base: float = 1800, end: float = 320, dur: float = 0.17) -> np.ndarray:
    n = int(dur * SR)
    f = sweep(base, end, n)
    x = osc(f, n) * 0.7 + osc(f * 2.01, n, "square") * 0.15
    x += butter(noise(n), "high", 3000) * env_exp(n, 0.01) * 0.5
    return finish(x * env_exp(n, dur * 0.45), -5.0)


def sfx_enemy_bolt() -> np.ndarray:
    n = int(0.22 * SR)
    f = sweep(820, 170, n)
    x = butter(osc(f, n, "square"), "low", 2500) * env_exp(n, 0.09)
    return finish(x, -6.0)


def sfx_reflect() -> np.ndarray:
    n = int(0.6 * SR)
    x = bells(1250, n, 0.25) + bells(1880, n, 0.18) * 0.5
    x += butter(noise(n), "high", 5000) * env_exp(n, 0.008)
    return finish(reverb(x, 0.4, 0.3, 0.4), -3.0)


def sfx_nova() -> np.ndarray:
    n = int(1.0 * SR)
    sub = osc(sweep(85, 32, n), n) * env_exp(n, 0.3)
    blast = sweep_filter(noise(n), "low", 5000, 180) * env_exp(n, 0.22)
    shimmer = sum(osc(f, n) for f in (1760, 2217, 2637)) * env_exp(n, 0.35) * 0.08
    x = drive(sub * 1.4 + blast * 0.9, 2.0) + shimmer
    return finish(reverb(x, 0.6, 0.35, 0.8), -2.0)


def sfx_heal() -> np.ndarray:
    n = int(1.2 * SR)
    x = np.zeros(n)
    for i, nm in enumerate(("C5", "E5", "G5", "C6", "E6")):
        b = bells(note(nm), int(0.7 * SR), 0.35, ((1, 1.0), (2.0, 0.3), (3.0, 0.1)))
        mix_at(x, b, i * 0.07, 0.6)
    return finish(reverb(x, 0.6, 0.45, 0.8), -5.0)


def sfx_guard() -> np.ndarray:
    n = int(0.6 * SR)
    clang = bells(620, n, 0.22, ((1, 1.0), (2.41, 0.6), (3.87, 0.35), (5.2, 0.2)))
    hum = butter(osc(220 * (1 + 0.01 * osc(6, n)), n, "saw"), "low", 900) * env_ar(n, 0.02, 0.4) * 0.5
    return finish(clang + hum, -3.5)


def sfx_portal() -> np.ndarray:
    n = int(1.8 * SR)
    pad = np.zeros(n)
    for nm in ("D4", "F4", "A4", "D5"):
        f = note(nm)
        pad += osc(f * 0.997, n, "saw") + osc(f * 1.003, n, "saw")
    pad = sweep_filter(pad, "low", 250, 4500) * env_ar(n, 0.6, 0.8) * 0.15
    sparkle = np.zeros(n)
    for i, nm in enumerate(("A5", "D6", "F6", "A6", "D7")):
        mix_at(sparkle, bells(note(nm), int(0.5 * SR), 0.2), 0.5 + i * 0.09, 0.25)
    return finish(reverb(pad + sparkle, 0.7, 0.4, 1.0), -4.0)


def sfx_teleport() -> np.ndarray:
    n = int(0.8 * SR)
    riser = osc(sweep(180, 1700, n), n) * env_ar(n, 0.3, 0.25) * 0.5
    air = sweep_filter(noise(n), "high", 400, 7000) * env_ar(n, 0.4, 0.3) * 0.6
    return finish(reverb(riser + air, 0.5, 0.3, 0.5), -4.0)


def sfx_pick() -> np.ndarray:
    n = int(0.9 * SR)
    x = np.zeros(n)
    mix_at(x, bells(note("A5"), int(0.6 * SR), 0.3), 0.0)
    mix_at(x, bells(note("E6"), int(0.7 * SR), 0.35), 0.09)
    return finish(reverb(x, 0.5, 0.35, 0.5), -5.0)


def sfx_lock() -> np.ndarray:
    n = int(0.14 * SR)
    x = np.zeros(n)
    mix_at(x, butter(osc(1400, int(0.05 * SR), "square"), "low", 4000) * env_exp(int(0.05 * SR), 0.03), 0.0)
    mix_at(x, butter(osc(1900, int(0.06 * SR), "square"), "low", 4000) * env_exp(int(0.06 * SR), 0.03), 0.06)
    return finish(x, -9.0)


def sfx_tick() -> np.ndarray:
    n = int(0.03 * SR)
    return finish(butter(noise(n), "bandpass", [2500, 6000]) * env_exp(n, 0.004), -12.0)


def sfx_click() -> np.ndarray:
    n = int(0.08 * SR)
    return finish(osc(sweep(900, 500, n), n, "tri") * env_exp(n, 0.025), -8.0)


def sfx_start() -> np.ndarray:
    n = int(1.3 * SR)
    riser = osc(sweep(110, 880, int(0.5 * SR)), int(0.5 * SR), "saw")
    riser = butter(riser, "low", 3000) * env_ar(len(riser), 0.4, 0.05) * 0.4
    x = np.zeros(n)
    mix_at(x, riser, 0.0)
    chord = np.zeros(int(0.9 * SR))
    for nm in ("D3", "A3", "D4", "F4", "A4"):
        chord += osc(note(nm), len(chord), "saw")
    chord = butter(chord, "low", 2200) * env_exp(len(chord), 0.4) * 0.15
    mix_at(x, chord, 0.45)
    mix_at(x, sfx_hit(True) * 0.6, 0.45)
    return finish(reverb(x, 0.6, 0.35, 0.8), -3.0)


def sfx_warn() -> np.ndarray:
    n = int(0.5 * SR)
    x = butter(osc(sweep(280, 950, n), n, "saw"), "low", 2000) * env_ar(n, 0.35, 0.1)
    return finish(x, -9.0)


def sfx_roar() -> np.ndarray:
    n = int(1.4 * SR)
    vib = 1 + 0.06 * osc(7, n)
    growl = osc(58 * vib, n, "saw") + osc(87 * vib, n, "saw") * 0.6
    growl = butter(growl, "bandpass", [180, 900])
    rasp = butter(noise(n), "bandpass", [300, 1200]) * 0.6
    x = drive((growl + rasp) * env_ar(n, 0.15, 0.6), 4.0)
    return finish(reverb(x, 0.7, 0.35, 0.8), -2.5)


def sfx_fizzle() -> np.ndarray:
    n = int(0.1 * SR)
    x = butter(noise(n), "high", 2000) * (RNG.random(n) < 0.25) * env_exp(n, 0.03)
    return finish(x, -12.0)


def _chord_pad(names, dur, bright=1800.0, saw_detune=0.004) -> np.ndarray:
    n = int(dur * SR)
    x = np.zeros(n)
    for nm in names:
        f = note(nm)
        x += osc(f * (1 - saw_detune), n, "saw") + osc(f * (1 + saw_detune), n, "saw")
    return butter(butter(x, "low", bright), "high", 200)


def sfx_victory() -> np.ndarray:
    n = int(3.2 * SR)
    x = np.zeros(n)
    seq = [(("D4", "F#4", "A4"), 0.0, 0.45), (("G4", "B4", "D5"), 0.45, 0.45), (("A4", "C#5", "E5"), 0.9, 0.45), (("D4", "F#4", "A4", "D5"), 1.35, 1.8)]
    for names, at, dur in seq:
        p = _chord_pad(names, dur + 0.3, 2600) * env_ar(int((dur + 0.3) * SR), 0.02, 0.4) * 0.12
        mix_at(x, p, at)
        mix_at(x, bells(note(names[-1]) * 2, int(0.8 * SR), 0.35) * 0.4, at)
    return finish(reverb(x, 0.8, 0.45, 1.2), -3.0)


def sfx_death() -> np.ndarray:
    n = int(2.8 * SR)
    pad = np.zeros(n)
    for nm in ("D3", "F3", "A3", "D4"):
        f = note(nm) * sweep(1.0, 0.89, n)          # 整体下滑两个半音
        pad += osc(f * 0.996, n, "saw") + osc(f * 1.004, n, "saw")
    pad = sweep_filter(pad, "low", 2400, 300) * env_ar(n, 0.05, 1.6) * 0.12
    boom = osc(sweep(70, 30, n), n) * env_exp(n, 0.5)
    return finish(reverb(pad + boom, 0.8, 0.45, 1.2), -3.0)


SFX = {
    "swing": sfx_swing,
    "enemy_swing": lambda: sfx_swing(0.55),
    "thrust": sfx_thrust,
    "hit": sfx_hit,
    "hit_heavy": lambda: sfx_hit(True),
    "enemy_die": sfx_enemy_die,
    "boss_die": sfx_boss_die,
    "hurt": sfx_hurt,
    "dash": sfx_dash,
    "bolt": sfx_bolt,
    "enemy_bolt": sfx_enemy_bolt,
    "reflect": sfx_reflect,
    "nova": sfx_nova,
    "heal": sfx_heal,
    "guard": sfx_guard,
    "portal": sfx_portal,
    "teleport": sfx_teleport,
    "pick": sfx_pick,
    "lock": sfx_lock,
    "tick": sfx_tick,
    "click": sfx_click,
    "start": sfx_start,
    "warn": sfx_warn,
    "roar": sfx_roar,
    "fizzle": sfx_fizzle,
    "victory": sfx_victory,
    "death": sfx_death,
}


# ------------------------------------------------------------------ 音乐

def kick(n: int) -> np.ndarray:
    return drive(osc(sweep(140, 42, n), n) * env_exp(n, 0.13) + butter(noise(n), "high", 3000) * env_exp(n, 0.004) * 0.3, 2.0)


def snare(n: int) -> np.ndarray:
    tone = osc(sweep(240, 170, n), n) * env_exp(n, 0.06)
    nz = butter(noise(n), "bandpass", [1200, 8000]) * env_exp(n, 0.11)
    return tone * 0.5 + nz * 0.9


def hat(n: int, open_: bool = False) -> np.ndarray:
    return butter(noise(n), "high", 7000) * env_exp(n, 0.12 if open_ else 0.03)


def pluck(f: float, n: int, bright: float = 2500, shape: str = "saw") -> np.ndarray:
    x = osc(f, n, shape) * 0.6 + osc(f * 2.0, n, "square") * 0.15
    dark = butter(x, "low", bright * 0.35)
    brightv = butter(x, "low", bright)
    e = env_exp(n, 0.06)
    return (brightv * e + dark * (1 - e)) * env_exp(n, 0.28)


def bass_note(f: float, n: int, cutoff: float = 600) -> np.ndarray:
    x = osc(f, n, "saw") + osc(f * 0.5, n, "sine") * 0.25
    return butter(x, "low", cutoff) * env_ar(n, 0.004, 0.03)


def render_track(bpm: float, bars: int, chords: list[tuple[str, list[str]]], style: str) -> np.ndarray:
    beat = 60.0 / bpm
    length = bars * 4 * beat
    tail = 3.0
    n = int((length + tail) * SR)
    L = np.zeros(n)
    R = np.zeros(n)

    def put(src, at, gl, gr):
        mix_at(L, src, at, gl)
        mix_at(R, src, at, gr)

    for bar in range(bars):
        root, tones = chords[bar % len(chords)]
        t0 = bar * 4 * beat
        # 长音铺底（左右声道不同失谐，拉宽声场）
        pad_dur = 4 * beat + 0.4
        pad_l = _chord_pad(tones, pad_dur, 1100 if style != "boss" else 1500, 0.005) * env_ar(int(pad_dur * SR), 0.5, 0.6)
        pad_r = _chord_pad(tones, pad_dur, 1100 if style != "boss" else 1500, 0.007) * env_ar(int(pad_dur * SR), 0.5, 0.6)
        mix_at(L, pad_l, t0, 0.05 if style == "menu" else 0.035)
        mix_at(R, pad_r, t0, 0.05 if style == "menu" else 0.035)

        # 低音
        rf = note(root)
        if style == "menu":
            put(bass_note(rf, int(4 * beat * SR), 300) * env_ar(int(4 * beat * SR), 0.3, 0.8), t0, 0.14, 0.14)
        else:
            steps = 8 if style == "dungeon" else 16
            dur = 4 * beat / steps
            for s in range(steps):
                f = rf * (2.0 if (style == "boss" and s % 4 == 3) else 1.0)
                put(bass_note(f, int(dur * 0.9 * SR), 500 if style == "dungeon" else 750), t0 + s * dur, 0.12, 0.12)

        # 琶音
        arp_steps = 8 if style == "menu" else 16
        dur = 4 * beat / arp_steps
        pattern = [0, 1, 2, 1, 3, 2, 1, 2] if len(tones) >= 4 else [0, 1, 2, 1]
        for s in range(arp_steps):
            nm = tones[pattern[s % len(pattern)] % len(tones)]
            f = note(nm) * (2.0 if style != "menu" and s % 8 >= 4 else 1.0)
            pan = 0.5 + 0.35 * np.sin(s * 0.8 + bar)
            g = 0.13 if style == "menu" else 0.11
            put(pluck(f, int(0.45 * SR), 3200 if style != "boss" else 4500), t0 + s * dur, g * (1 - pan) * 2, g * pan * 2)

        # 鼓
        if style == "dungeon":
            for b in range(4):
                tb = t0 + b * beat
                if b in (0, 2) or (b == 3 and bar % 2 == 1):
                    put(kick(int(0.3 * SR)), tb, 0.3, 0.3)
                if b in (1, 3):
                    put(snare(int(0.25 * SR)), tb, 0.22, 0.26)
                for h in range(2):
                    put(hat(int(0.08 * SR)), tb + h * beat / 2, 0.13, 0.18)
        elif style == "boss":
            for b in range(4):
                tb = t0 + b * beat
                put(kick(int(0.3 * SR)), tb, 0.34, 0.34)
                if b in (1, 3):
                    put(snare(int(0.25 * SR)), tb, 0.3, 0.34)
                for h in range(4):
                    put(hat(int(0.06 * SR), open_=(h == 2)), tb + h * beat / 4, 0.14, 0.2)
            if bar % 4 == 3:   # 每 4 小节一个军鼓过门
                for k in range(8):
                    put(snare(int(0.15 * SR)), t0 + 3 * beat + k * beat / 8, 0.12 + k * 0.03, 0.12 + k * 0.03)

    # 混响 + 把尾巴折回开头 → 循环点完全无缝
    out = []
    for ch in (L, R):
        wet = reverb(ch, 0.6, 0.25 if style != "menu" else 0.4, 0.0)[:n]
        loop_n = int(length * SR)
        body = wet[:loop_n].copy()
        rest = wet[loop_n:]
        body[:len(rest)] += rest
        out.append(body)
    st = np.stack(out, axis=1)
    st -= st.mean(axis=0)
    st = np.tanh(st / (np.max(np.abs(st)) or 1) * 1.2) / np.tanh(1.2)   # 轻微压缩
    return st * 10 ** (-4.0 / 20)


MUSIC = {
    # 菜单：缓慢、空旷，Dm - Bb - F - A（和声小调的期待感）
    "menu": (72, 8, [("D2", ["D4", "F4", "A4", "D5"]), ("Bb1", ["D4", "F4", "Bb4", "D5"]),
                     ("F2", ["C4", "F4", "A4", "C5"]), ("A1", ["C#4", "E4", "A4", "E5"])], "menu"),
    # 地牢：中速推进，Dm - Bb - Gm - A
    "dungeon": (96, 16, [("D2", ["D4", "F4", "A4", "C5"]), ("Bb1", ["D4", "F4", "Bb4", "D5"]),
                         ("G1", ["D4", "G4", "Bb4", "D5"]), ("A1", ["C#4", "E4", "A4", "E5"])], "dungeon"),
    # Boss：快、密、压迫，Dm - C - Bb - A
    "boss": (138, 16, [("D2", ["D4", "F4", "A4", "D5"]), ("C2", ["C4", "E4", "G4", "C5"]),
                       ("Bb1", ["D4", "F4", "Bb4", "D5"]), ("A1", ["C#4", "E4", "A4", "C#5"])], "boss"),
}


# ------------------------------------------------------------------ 写文件

def write_wav(path: Path, data: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    data = np.clip(data, -1.0, 1.0)
    pcm = (data * 32767).astype("<i2")
    ch = 1 if pcm.ndim == 1 else pcm.shape[1]
    with wave.open(str(path), "wb") as w:
        w.setnchannels(ch)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def main() -> None:
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "assets/audio")
    for name, fn in SFX.items():
        x = fn()
        write_wav(out / "sfx" / f"{name}.wav", x)
        print(f"sfx   {name:12s} {len(x) / SR:5.2f}s peak {20 * np.log10(np.max(np.abs(x))):6.1f} dB")
    for name, (bpm, bars, chords, style) in MUSIC.items():
        x = render_track(bpm, bars, chords, style)
        write_wav(out / "music" / f"{name}.wav", x)
        edge = np.abs(x[0] - x[-1]).max()
        print(f"music {name:12s} {len(x) / SR:5.2f}s  loop-edge jump {edge:.4f}")


if __name__ == "__main__":
    main()
