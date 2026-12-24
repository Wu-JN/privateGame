"""Procedural retro-crisp WAV SFX synthesizer for Rift Clash.

Generates 22050 Hz 16-bit mono PCM WAV files into:
  - content/fighters/qingfeng_swordsman/audio/
  - content/fighters/iron_striker/audio/
  - content/stages/rift_shrine/audio/
  - data/fx_profiles/audio/

Uses only Python stdlib (wave, math, struct, random).
"""

from __future__ import annotations

import math
import os
import random
import struct
import wave
from pathlib import Path

SAMPLE_RATE = 22050
ROOT = Path(__file__).resolve().parents[2]


def clamp(v: float, lo: float = -1.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def write_wav(path: Path, samples: list[float]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    peak = max((abs(s) for s in samples), default=1.0)
    scale = 0.88 / max(peak, 0.001)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        frames = bytearray()
        for s in samples:
            val = int(clamp(s * scale) * 32767.0)
            frames.extend(struct.pack("<h", val))
        wf.writeframes(bytes(frames))


def make_buffer(duration: float) -> list[float]:
    return [0.0] * max(1, int(SAMPLE_RATE * duration))


def env_ad(i: int, n: int, attack: float = 0.005, power: float = 1.8) -> float:
    t = i / SAMPLE_RATE
    total = n / SAMPLE_RATE
    if t < attack:
        return t / max(attack, 1e-5)
    rem = max(0.0, 1.0 - (t - attack) / max(total - attack, 1e-5))
    return rem ** power


def mix_sweep(
    buf: list[float],
    f0: float,
    f1: float,
    amp: float,
    shape: str = "sine",
    attack: float = 0.004,
    power: float = 1.8,
    start_s: float = 0.0,
    dur_s: float | None = None,
) -> None:
    i0 = int(start_s * SAMPLE_RATE)
    n = len(buf) - i0 if dur_s is None else min(len(buf) - i0, int(dur_s * SAMPLE_RATE))
    if n <= 0:
        return
    phase = 0.0
    for k in range(n):
        frac = k / max(n - 1, 1)
        freq = f0 + (f1 - f0) * frac
        phase += 2.0 * math.pi * freq / SAMPLE_RATE
        if shape == "sine":
            w = math.sin(phase)
        elif shape == "tri":
            w = (2.0 / math.pi) * math.asin(math.sin(phase))
        elif shape == "square":
            w = 1.0 if math.sin(phase) >= 0.0 else -1.0
        elif shape == "saw":
            p = (phase / (2.0 * math.pi)) % 1.0
            w = 2.0 * p - 1.0
        else:
            w = math.sin(phase)
        buf[i0 + k] += w * amp * env_ad(k, n, attack=attack, power=power)


def mix_noise(
    buf: list[float],
    amp: float,
    seed: int,
    attack: float = 0.002,
    power: float = 2.2,
    smooth: float = 0.45,
    start_s: float = 0.0,
    dur_s: float | None = None,
) -> None:
    rng = random.Random(seed)
    i0 = int(start_s * SAMPLE_RATE)
    n = len(buf) - i0 if dur_s is None else min(len(buf) - i0, int(dur_s * SAMPLE_RATE))
    if n <= 0:
        return
    prev = 0.0
    for k in range(n):
        raw = rng.uniform(-1.0, 1.0)
        val = prev * smooth + raw * (1.0 - smooth)
        prev = val
        buf[i0 + k] += val * amp * env_ad(k, n, attack=attack, power=power)


def mix_lowpass_punch(buf: list[float], cutoff_alpha: float = 0.25) -> None:
    prev = 0.0
    for i in range(len(buf)):
        prev = prev + cutoff_alpha * (buf[i] - prev)
        buf[i] = prev


def gen_qingfeng(out_dir: Path) -> None:
    # swing.wav: crisp katana/sword whoosh
    b = make_buffer(0.16)
    mix_noise(b, 0.7, 101, attack=0.015, power=1.9, smooth=0.35)
    mix_sweep(b, 920, 260, 0.45, "tri", attack=0.01, power=2.2)
    write_wav(out_dir / "swing.wav", b)

    # light_hit.wav: sharp metallic sword nick
    b = make_buffer(0.13)
    mix_noise(b, 0.85, 102, attack=0.002, power=3.0, smooth=0.2)
    mix_sweep(b, 1400, 420, 0.55, "square", attack=0.002, power=2.6)
    mix_sweep(b, 320, 110, 0.45, "sine", attack=0.002, power=2.0)
    write_wav(out_dir / "light_hit.wav", b)

    # heavy_hit.wav: resonant blade cleave
    b = make_buffer(0.24)
    mix_noise(b, 0.9, 103, attack=0.002, power=2.2, smooth=0.3)
    mix_sweep(b, 1800, 290, 0.5, "saw", attack=0.003, power=2.4)
    mix_sweep(b, 260, 68, 0.85, "sine", attack=0.003, power=1.9)
    mix_sweep(b, 880, 660, 0.25, "sine", attack=0.01, power=1.5, dur_s=0.20)
    write_wav(out_dir / "heavy_hit.wav", b)

    # special.wav: ethereal crescent sword-qi chime + slash
    b = make_buffer(0.32)
    mix_noise(b, 0.55, 104, attack=0.01, power=2.0, smooth=0.35)
    mix_sweep(b, 520, 1480, 0.5, "sine", attack=0.006, power=1.6, dur_s=0.14)
    mix_sweep(b, 1320, 660, 0.45, "tri", attack=0.01, power=1.4, start_s=0.06)
    mix_sweep(b, 1980, 1520, 0.28, "sine", attack=0.02, power=1.2, start_s=0.04)
    write_wav(out_dir / "special.wav", b)

    # super.wav: cascading spirit swords burst
    b = make_buffer(0.55)
    mix_sweep(b, 220, 1240, 0.55, "saw", attack=0.02, power=1.4, dur_s=0.25)
    for idx, t in enumerate((0.08, 0.16, 0.24, 0.32, 0.40)):
        mix_noise(b, 0.65, 110 + idx, attack=0.002, power=3.2, smooth=0.15, start_s=t, dur_s=0.09)
        mix_sweep(b, 1200 + idx * 140, 520, 0.4, "tri", attack=0.002, power=2.2, start_s=t, dur_s=0.12)
    mix_sweep(b, 180, 55, 0.9, "sine", attack=0.005, power=1.6, start_s=0.30)
    write_wav(out_dir / "super.wav", b)


def gen_iron_striker(out_dir: Path) -> None:
    # swing.wav: heavy hydraulic fist whoosh
    b = make_buffer(0.20)
    mix_noise(b, 0.85, 201, attack=0.02, power=1.6, smooth=0.65)
    mix_sweep(b, 320, 85, 0.6, "saw", attack=0.015, power=1.8)
    mix_lowpass_punch(b, 0.30)
    write_wav(out_dir / "swing.wav", b)

    # light_hit.wav: solid armored jab crunch
    b = make_buffer(0.15)
    mix_sweep(b, 240, 62, 0.95, "sine", attack=0.002, power=2.2)
    mix_noise(b, 0.75, 202, attack=0.001, power=3.2, smooth=0.45)
    mix_sweep(b, 420, 140, 0.35, "square", attack=0.002, power=2.8, dur_s=0.06)
    write_wav(out_dir / "light_hit.wav", b)

    # heavy_hit.wav: thunderous cyber hammer impact
    b = make_buffer(0.32)
    mix_sweep(b, 210, 42, 1.0, "sine", attack=0.002, power=1.5)
    mix_sweep(b, 160, 48, 0.6, "square", attack=0.003, power=2.2, dur_s=0.15)
    mix_noise(b, 0.9, 203, attack=0.002, power=2.0, smooth=0.55)
    mix_sweep(b, 720, 210, 0.3, "saw", attack=0.005, power=2.6, dur_s=0.18)
    write_wav(out_dir / "heavy_hit.wav", b)

    # special.wav: plasma orb charge + thump
    b = make_buffer(0.36)
    mix_sweep(b, 140, 560, 0.55, "square", attack=0.015, power=1.6, dur_s=0.14)
    mix_sweep(b, 640, 110, 0.75, "saw", attack=0.004, power=1.8, start_s=0.08)
    mix_noise(b, 0.45, 204, attack=0.005, power=2.2, smooth=0.4, start_s=0.06)
    write_wav(out_dir / "special.wav", b)

    # super.wav: overdrive fusion blast
    b = make_buffer(0.62)
    mix_sweep(b, 95, 480, 0.65, "saw", attack=0.03, power=1.3, dur_s=0.22)
    mix_sweep(b, 220, 34, 1.0, "sine", attack=0.003, power=1.3, start_s=0.18)
    mix_sweep(b, 380, 55, 0.7, "square", attack=0.004, power=1.8, start_s=0.18, dur_s=0.35)
    mix_noise(b, 0.95, 205, attack=0.003, power=1.7, smooth=0.48, start_s=0.18)
    write_wav(out_dir / "super.wav", b)


def gen_stage_rift(out_dir: Path) -> None:
    # ambient_hum.wav: soft dimensional drone loop
    b = make_buffer(1.5)
    n = len(b)
    for i in range(n):
        t = i / SAMPLE_RATE
        # Smooth seamless frequencies (multiples of 1/1.5 Hz = 0.6667 Hz)
        s = (
            0.35 * math.sin(2.0 * math.pi * 56.0 * t)
            + 0.22 * math.sin(2.0 * math.pi * 84.0 * t + 0.4)
            + 0.12 * math.sin(2.0 * math.pi * 112.0 * t) * (0.6 + 0.4 * math.sin(2.0 * math.pi * (2.0 / 1.5) * t))
        )
        b[i] = s * 0.28
    write_wav(out_dir / "ambient_hum.wav", b)

    # hazard_warn.wav: crisp warning pulse
    b = make_buffer(0.32)
    mix_sweep(b, 780, 960, 0.45, "square", attack=0.008, power=1.5, start_s=0.0, dur_s=0.12)
    mix_sweep(b, 920, 1140, 0.45, "square", attack=0.008, power=1.5, start_s=0.16, dur_s=0.14)
    write_wav(out_dir / "hazard_warn.wav", b)

    # hazard_blast.wav: dimensional lightning strike
    b = make_buffer(0.45)
    mix_noise(b, 1.0, 301, attack=0.002, power=1.8, smooth=0.25)
    mix_sweep(b, 980, 58, 0.8, "saw", attack=0.002, power=2.0)
    mix_sweep(b, 180, 38, 0.9, "sine", attack=0.002, power=1.5)
    write_wav(out_dir / "hazard_blast.wav", b)

    # buff_pickup.wav: bright ascending crystal chime
    b = make_buffer(0.35)
    notes = (523.25, 659.25, 783.99, 1046.5)
    for i, freq in enumerate(notes):
        mix_sweep(b, freq, freq * 1.02, 0.45, "sine", attack=0.006, power=1.7, start_s=i * 0.055, dur_s=0.18)
    write_wav(out_dir / "buff_pickup.wav", b)

    # wall_bounce.wav: energetic barrier boing-slam
    b = make_buffer(0.28)
    mix_sweep(b, 380, 95, 0.85, "sine", attack=0.002, power=1.8)
    mix_sweep(b, 180, 520, 0.55, "tri", attack=0.005, power=2.2, dur_s=0.16)
    mix_noise(b, 0.55, 302, attack=0.002, power=2.8, smooth=0.4)
    write_wav(out_dir / "wall_bounce.wav", b)


def gen_global_fx(out_dir: Path) -> None:
    # guard.wav: crisp metallic parry/block clink
    b = make_buffer(0.14)
    mix_sweep(b, 980, 540, 0.6, "square", attack=0.002, power=3.2, dur_s=0.07)
    mix_sweep(b, 620, 340, 0.5, "tri", attack=0.002, power=2.5)
    mix_noise(b, 0.45, 401, attack=0.001, power=3.5, smooth=0.25)
    write_wav(out_dir / "guard.wav", b)

    # guard_break.wav: dramatic shield shatter + heavy low crack
    b = make_buffer(0.38)
    mix_sweep(b, 220, 48, 0.95, "sine", attack=0.002, power=1.5)
    mix_noise(b, 0.95, 409, attack=0.001, power=2.4, smooth=0.18, dur_s=0.24)
    for idx, f_pair in enumerate(((1650, 420), (1320, 310), (1980, 620))):
        mix_sweep(b, f_pair[0], f_pair[1], 0.42, "square", attack=0.002, power=2.8, start_s=idx * 0.032, dur_s=0.11)
    write_wav(out_dir / "guard_break.wav", b)

    # dash.wav: quick air burst
    b = make_buffer(0.14)
    mix_noise(b, 0.7, 402, attack=0.008, power=2.2, smooth=0.55)
    mix_sweep(b, 260, 120, 0.35, "sine", attack=0.005, power=2.2)
    write_wav(out_dir / "dash.wav", b)

    # jump.wav: light upward hop
    b = make_buffer(0.14)
    mix_sweep(b, 190, 440, 0.55, "tri", attack=0.005, power=2.0)
    write_wav(out_dir / "jump.wav", b)

    # ko.wav: dramatic heavy KO boom
    b = make_buffer(0.75)
    mix_sweep(b, 240, 32, 1.0, "sine", attack=0.003, power=1.25)
    mix_sweep(b, 160, 44, 0.6, "saw", attack=0.004, power=1.8, dur_s=0.45)
    mix_noise(b, 0.8, 403, attack=0.002, power=1.8, smooth=0.45)
    write_wav(out_dir / "ko.wav", b)

    # round_start.wav: punchy brassy gong-bell
    b = make_buffer(0.45)
    for freq, amp in ((330.0, 0.55), (495.0, 0.40), (660.0, 0.32)):
        mix_sweep(b, freq, freq * 0.99, amp, "tri", attack=0.006, power=1.6)
    mix_noise(b, 0.35, 404, attack=0.002, power=3.2, smooth=0.5)
    write_wav(out_dir / "round_start.wav", b)

    # super_freeze.wav: dramatic time-stop flash
    b = make_buffer(0.48)
    mix_sweep(b, 1200, 180, 0.55, "saw", attack=0.005, power=1.6, dur_s=0.22)
    mix_sweep(b, 180, 880, 0.5, "sine", attack=0.015, power=1.4, start_s=0.06)
    mix_sweep(b, 80, 42, 0.85, "sine", attack=0.003, power=1.5)
    write_wav(out_dir / "super_freeze.wav", b)

    # ui_move.wav
    b = make_buffer(0.06)
    mix_sweep(b, 560, 740, 0.45, "square", attack=0.002, power=2.5)
    write_wav(out_dir / "ui_move.wav", b)

    # ui_confirm.wav
    b = make_buffer(0.14)
    mix_sweep(b, 523.25, 523.25, 0.45, "tri", attack=0.004, power=2.0, dur_s=0.06)
    mix_sweep(b, 783.99, 800.0, 0.5, "tri", attack=0.004, power=1.8, start_s=0.05)
    write_wav(out_dir / "ui_confirm.wav", b)

    # ui_back.wav
    b = make_buffer(0.10)
    mix_sweep(b, 480, 290, 0.45, "tri", attack=0.004, power=2.2)
    write_wav(out_dir / "ui_back.wav", b)


def generate_fighter_sfx(out_dir: Path, style: str = "blade", seed_offset: int = 0) -> None:
    """Reusable style-based 5-file fighter SFX bank generator ('blade' | 'heavy' | 'energy')."""
    if style == "heavy":
        gen_iron_striker(out_dir)
    elif style == "energy":
        # swing.wav
        b = make_buffer(0.18)
        mix_noise(b, 0.55, 501 + seed_offset, attack=0.01, power=1.8, smooth=0.45)
        mix_sweep(b, 680, 220, 0.5, "sine", attack=0.008, power=2.0)
        write_wav(out_dir / "swing.wav", b)
        # light_hit.wav
        b = make_buffer(0.14)
        mix_sweep(b, 980, 260, 0.65, "tri", attack=0.002, power=2.6)
        mix_noise(b, 0.6, 502 + seed_offset, attack=0.002, power=3.0, smooth=0.25)
        write_wav(out_dir / "light_hit.wav", b)
        # heavy_hit.wav
        b = make_buffer(0.28)
        mix_sweep(b, 860, 120, 0.75, "saw", attack=0.003, power=2.1)
        mix_sweep(b, 240, 56, 0.85, "sine", attack=0.002, power=1.7)
        mix_noise(b, 0.75, 503 + seed_offset, attack=0.002, power=2.2, smooth=0.35)
        write_wav(out_dir / "heavy_hit.wav", b)
        # special.wav
        b = make_buffer(0.34)
        mix_sweep(b, 320, 1320, 0.55, "sine", attack=0.01, power=1.5, dur_s=0.16)
        mix_sweep(b, 1180, 420, 0.5, "tri", attack=0.006, power=1.7, start_s=0.08)
        mix_noise(b, 0.4, 504 + seed_offset, attack=0.008, power=2.3, smooth=0.4, start_s=0.06)
        write_wav(out_dir / "special.wav", b)
        # super.wav
        b = make_buffer(0.58)
        mix_sweep(b, 180, 1420, 0.65, "saw", attack=0.025, power=1.35, dur_s=0.25)
        mix_sweep(b, 340, 52, 0.95, "sine", attack=0.004, power=1.4, start_s=0.18)
        mix_noise(b, 0.85, 505 + seed_offset, attack=0.003, power=1.8, smooth=0.35, start_s=0.18)
        write_wav(out_dir / "super.wav", b)
    else:
        gen_qingfeng(out_dir)


def generate_stage_sfx(out_dir: Path, style: str = "rift") -> None:
    """Reusable style-based 5-file stage SFX bank generator ('rift' | 'industrial' | 'arcane')."""
    if style == "industrial":
        b = make_buffer(1.5)
        for i in range(len(b)):
            t = i / SAMPLE_RATE
            b[i] = (0.4 * math.sin(2.0 * math.pi * 48.0 * t) + 0.18 * math.sin(2.0 * math.pi * 96.0 * t)) * 0.25
        write_wav(out_dir / "ambient_hum.wav", b)
        b = make_buffer(0.32)
        mix_sweep(b, 520, 740, 0.5, "square", attack=0.005, power=1.5, dur_s=0.12)
        mix_sweep(b, 640, 880, 0.5, "square", attack=0.005, power=1.5, start_s=0.16, dur_s=0.14)
        write_wav(out_dir / "hazard_warn.wav", b)
        b = make_buffer(0.45)
        mix_noise(b, 0.95, 601, attack=0.002, power=1.7, smooth=0.5)
        mix_sweep(b, 260, 42, 0.95, "saw", attack=0.002, power=1.8)
        write_wav(out_dir / "hazard_blast.wav", b)
        b = make_buffer(0.32)
        for i, freq in enumerate((440.0, 554.37, 659.25)):
            mix_sweep(b, freq, freq * 1.01, 0.45, "tri", attack=0.006, power=1.7, start_s=i * 0.06, dur_s=0.18)
        write_wav(out_dir / "buff_pickup.wav", b)
        b = make_buffer(0.30)
        mix_sweep(b, 280, 72, 0.9, "square", attack=0.002, power=1.9)
        mix_noise(b, 0.65, 602, attack=0.002, power=2.6, smooth=0.4)
        write_wav(out_dir / "wall_bounce.wav", b)
    elif style == "arcane":
        b = make_buffer(1.5)
        for i in range(len(b)):
            t = i / SAMPLE_RATE
            b[i] = (0.3 * math.sin(2.0 * math.pi * 66.0 * t) + 0.2 * math.sin(2.0 * math.pi * 99.0 * t)) * 0.24
        write_wav(out_dir / "ambient_hum.wav", b)
        b = make_buffer(0.32)
        mix_sweep(b, 920, 1280, 0.42, "sine", attack=0.01, power=1.5, dur_s=0.14)
        mix_sweep(b, 1180, 1520, 0.42, "sine", attack=0.01, power=1.5, start_s=0.15, dur_s=0.15)
        write_wav(out_dir / "hazard_warn.wav", b)
        b = make_buffer(0.45)
        mix_noise(b, 0.9, 701, attack=0.002, power=1.8, smooth=0.28)
        mix_sweep(b, 1100, 90, 0.75, "tri", attack=0.002, power=1.9)
        write_wav(out_dir / "hazard_blast.wav", b)
        b = make_buffer(0.35)
        for i, freq in enumerate((587.33, 739.99, 880.0, 1174.66)):
            mix_sweep(b, freq, freq * 1.02, 0.42, "sine", attack=0.006, power=1.7, start_s=i * 0.055, dur_s=0.18)
        write_wav(out_dir / "buff_pickup.wav", b)
        b = make_buffer(0.28)
        mix_sweep(b, 440, 120, 0.8, "sine", attack=0.002, power=1.7)
        mix_sweep(b, 220, 660, 0.5, "tri", attack=0.004, power=2.1, dur_s=0.16)
        write_wav(out_dir / "wall_bounce.wav", b)
    else:
        gen_stage_rift(out_dir)


def gen_caiwei(out_dir: Path) -> None:
    # swing.wav: crisp silk sleeve snap + paper talisman flick
    b = make_buffer(0.16)
    mix_noise(b, 0.72, 501, attack=0.008, power=2.6, smooth=0.28)
    mix_sweep(b, 1180, 380, 0.42, "tri", attack=0.005, power=2.4)
    write_wav(out_dir / "swing.wav", b)

    # light_hit.wav: talisman spark pop + crisp bell ping
    b = make_buffer(0.15)
    mix_noise(b, 0.80, 502, attack=0.002, power=3.2, smooth=0.20)
    mix_sweep(b, 1560, 740, 0.50, "sine", attack=0.002, power=2.4)
    mix_sweep(b, 2093, 1860, 0.25, "sine", attack=0.002, power=1.8)
    write_wav(out_dir / "light_hit.wav", b)

    # heavy_hit.wav: booming palm seal + resonant brass chime
    b = make_buffer(0.28)
    mix_sweep(b, 280, 62, 0.90, "sine", attack=0.003, power=1.7)
    mix_noise(b, 0.78, 503, attack=0.002, power=2.2, smooth=0.40)
    mix_sweep(b, 880, 660, 0.35, "tri", attack=0.005, power=1.5, dur_s=0.24)
    write_wav(out_dir / "heavy_hit.wav", b)

    # special.wav: igniting spirit talisman & spirit bell resonance
    b = make_buffer(0.36)
    mix_noise(b, 0.55, 504, attack=0.012, power=2.0, smooth=0.35)
    mix_sweep(b, 1046.5, 1396.9, 0.45, "sine", attack=0.004, power=1.4, dur_s=0.22)
    mix_sweep(b, 1568.0, 1550.0, 0.35, "sine", attack=0.008, power=1.2, start_s=0.06, dur_s=0.28)
    write_wav(out_dir / "special.wav", b)

    # super.wav: celestial invocation chimes + thunderous cinnabar seal slam
    b = make_buffer(0.68)
    for idx, freq in enumerate((523.25, 659.25, 783.99, 1046.5)):
        mix_sweep(b, freq, freq * 1.01, 0.36, "sine", attack=0.006, power=1.6, start_s=idx * 0.055, dur_s=0.22)
    mix_sweep(b, 240, 38, 1.0, "sine", attack=0.003, power=1.35, start_s=0.26)
    mix_noise(b, 0.92, 505, attack=0.003, power=1.8, smooth=0.42, start_s=0.26)
    mix_sweep(b, 420, 88, 0.65, "saw", attack=0.004, power=2.0, start_s=0.26, dur_s=0.34)
    write_wav(out_dir / "super.wav", b)


def main() -> None:
    generate_fighter_sfx(ROOT / "content/fighters/qingfeng_swordsman/audio", "blade")
    generate_fighter_sfx(ROOT / "content/fighters/iron_striker/audio", "heavy")
    gen_caiwei(ROOT / "content/fighters/caiwei/audio")
    generate_stage_sfx(ROOT / "content/stages/rift_shrine/audio", "rift")
    gen_global_fx(ROOT / "data/fx_profiles/audio")
    print("Generated all SFX WAV files successfully.")


if __name__ == "__main__":
    main()
