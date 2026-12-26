#!/usr/bin/env python3
"""
Hearth & Ember — 16-bit Retro Pixel SFX Synthesizer
===================================================
Generates clean, crisp 16-bit PCM WAV sound effects (44.1kHz mono) into
`assets/audio/sfx/` using pure NumPy + standard library `wave` (zero external deps).

Generated SFX:
  - ui_click.wav       : Crisp 16-bit menu / button click
  - typewriter_tick.wav: Soft retro dialogue text blip
  - forge_clang.wav    : Bright metallic anvil ring (precision strike)
  - forge_thud.wav     : Muted heavy iron thud (off-target strike)
  - sword_swing.wav    : Crisp blade whoosh + steel glint
  - hit_impact.wav     : Punchy 16-bit melee impact
  - footstep.wav       : Soft wooden/stone floor step
  - time_rewind.wav    : Atmospheric low-frequency reverse sweep (time rewind)
"""

from __future__ import annotations

import pathlib
import wave
import numpy as np

SAMPLE_RATE = 44100
OUT_DIR = pathlib.Path(__file__).resolve().parent.parent / "assets" / "audio" / "sfx"


def save_wav(path: pathlib.Path, samples: np.ndarray, peak: float = 0.82) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    x = np.asarray(samples, dtype=np.float64)
    max_abs = float(np.max(np.abs(x))) if x.size > 0 else 1.0
    if max_abs > 1e-6:
        x = (x / max_abs) * peak
    # Subtle 12-bit quantization sheen for authentic warm 16-bit SNES/GBA character without harsh aliasing
    x = np.clip(x, -1.0, 1.0)
    pcm = (x * 32767.0).astype("<i2")
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm.tobytes())


def t_vec(duration_sec: float) -> np.ndarray:
    n = max(1, int(round(duration_sec * SAMPLE_RATE)))
    return np.linspace(0.0, duration_sec, n, endpoint=False)


def lowpass_simple(x: np.ndarray, cutoff_hz: float) -> np.ndarray:
    rc = 1.0 / (2.0 * np.pi * max(20.0, cutoff_hz))
    dt = 1.0 / SAMPLE_RATE
    alpha = dt / (rc + dt)
    out = np.empty_like(x)
    prev = 0.0
    for i in range(len(x)):
        prev = prev + alpha * (x[i] - prev)
        out[i] = prev
    return out


def gen_ui_click() -> np.ndarray:
    t = t_vec(0.055)
    freq = np.where(t < 0.022, 980.0, 1420.0)
    phase = 2.0 * np.pi * np.cumsum(freq) / SAMPLE_RATE
    # Warm triangle + tiny square harmonic
    tri = (2.0 / np.pi) * np.arcsin(np.sin(phase))
    sq = np.sign(np.sin(phase)) * 0.22
    env = np.exp(-t * 62.0) * np.minimum(1.0, t / 0.002)
    return (tri * 0.78 + sq) * env


def gen_typewriter_tick() -> np.ndarray:
    t = t_vec(0.032)
    rng = np.random.default_rng(101)
    freq = 640.0 + 180.0 * np.exp(-t * 90.0)
    phase = 2.0 * np.pi * np.cumsum(freq) / SAMPLE_RATE
    body = np.sin(phase) * 0.65 + np.sign(np.sin(phase * 2.0)) * 0.12
    click = lowpass_simple(rng.uniform(-1.0, 1.0, len(t)), 2200.0) * 0.35
    env = np.exp(-t * 115.0) * np.minimum(1.0, t / 0.0015)
    return (body + click) * env


def gen_forge_clang() -> np.ndarray:
    # Authentic crisp blacksmith anvil ring: metallic inharmonic partials + bright hammer strike
    t = t_vec(0.52)
    rng = np.random.default_rng(202)
    partials = [
        (1180.0, 1.00, 6.2),
        (1795.0, 0.72, 7.8),
        (2640.0, 0.56, 9.4),
        (3510.0, 0.38, 12.0),
        (4820.0, 0.24, 16.0),
        (590.0, 0.35, 11.0),
    ]
    ring = np.zeros_like(t)
    for f, amp, decay in partials:
        ring += amp * np.sin(2.0 * np.pi * f * t) * np.exp(-t * decay)
    # Sharp steel-on-steel transient burst
    transient = rng.uniform(-1.0, 1.0, len(t)) * np.exp(-t * 135.0)
    transient = lowpass_simple(transient, 6500.0) * 0.9
    attack = np.minimum(1.0, t / 0.0012)
    return (ring + transient) * attack


def gen_forge_thud() -> np.ndarray:
    # Dull off-target iron hit: low damped body + short gritty burst
    t = t_vec(0.22)
    rng = np.random.default_rng(303)
    f = 165.0 * np.exp(-t * 11.0) + 58.0
    phase = 2.0 * np.pi * np.cumsum(f) / SAMPLE_RATE
    body = np.sin(phase) * np.exp(-t * 20.0)
    dull_iron = np.sin(2.0 * np.pi * 410.0 * t) * np.exp(-t * 36.0) * 0.35
    grit = lowpass_simple(rng.uniform(-1.0, 1.0, len(t)), 950.0) * np.exp(-t * 35.0) * 0.65
    return (body + dull_iron + grit) * np.minimum(1.0, t / 0.002)


def gen_sword_swing() -> np.ndarray:
    # Crisp sweeping air whoosh + faint steel whistle
    t = t_vec(0.18)
    rng = np.random.default_rng(404)
    noise = rng.uniform(-1.0, 1.0, len(t))
    # Band-shaped whoosh via difference of two lowpasses
    hi = lowpass_simple(noise, 3400.0)
    lo = lowpass_simple(noise, 680.0)
    whoosh = (hi - lo) * np.sin(np.pi * np.clip(t / 0.16, 0.0, 1.0)) ** 1.4
    # Subtle metallic pitch glide
    f = 1350.0 * np.exp(-t * 14.0) + 320.0
    phase = 2.0 * np.pi * np.cumsum(f) / SAMPLE_RATE
    glint = np.sin(phase) * 0.22 * np.exp(-t * 22.0)
    return whoosh * 0.9 + glint


def gen_hit_impact() -> np.ndarray:
    # Punchy retro hit: downward sub-thump + crunchy square/noise snap
    t = t_vec(0.19)
    rng = np.random.default_rng(505)
    f = 240.0 * np.exp(-t * 24.0) + 52.0
    phase = 2.0 * np.pi * np.cumsum(f) / SAMPLE_RATE
    punch = np.tanh(np.sin(phase) * 1.8) * np.exp(-t * 19.0)
    snap = lowpass_simple(rng.uniform(-1.0, 1.0, len(t)), 2800.0) * np.exp(-t * 48.0) * 0.85
    sq = np.sign(np.sin(2.0 * np.pi * 130.0 * t)) * np.exp(-t * 34.0) * 0.30
    return (punch + snap + sq) * np.minimum(1.0, t / 0.001)


def gen_footstep() -> np.ndarray:
    # Soft warm wood/stone tap (subtle enough not to fatigue during walking)
    t = t_vec(0.075)
    rng = np.random.default_rng(606)
    noise = lowpass_simple(rng.uniform(-1.0, 1.0, len(t)), 620.0)
    thump = np.sin(2.0 * np.pi * (125.0 - 45.0 * (t / 0.075)) * t) * 0.55
    env = np.exp(-t * 58.0) * np.minimum(1.0, t / 0.003)
    return (noise * 0.75 + thump) * env


def gen_time_rewind() -> np.ndarray:
    # 1.50s eerie low-frequency reverse swell + subtle harmonic tape-rewind shimmer
    dur = 1.50
    t = t_vec(dur)
    rng = np.random.default_rng(707)
    u = t / dur  # 0 -> 1

    # Reverse envelope: builds steadily, peaks near 1.38s, cuts cleanly at 1.50s
    rev_env = (u ** 1.8) * np.where(u > 0.92, np.maximum(0.0, (1.0 - u) / 0.08), 1.0)

    # Sub-bass rising pitch glide (48Hz -> 132Hz) with slight warble
    wobble = 1.0 + 0.03 * np.sin(2.0 * np.pi * 7.5 * t)
    sub_f = (48.0 + 84.0 * (u ** 1.6)) * wobble
    sub_phase = 2.0 * np.pi * np.cumsum(sub_f) / SAMPLE_RATE
    sub = np.sin(sub_phase) * 0.85 + 0.35 * np.sin(sub_phase * 1.5)

    # Reverse metallic shimmer echoes (subtle ghostly chimes reversing inward)
    shimmer = np.zeros_like(t)
    for pulse_t, freq in [(0.42, 440.0), (0.78, 523.25), (1.08, 659.25), (1.30, 880.0)]:
        dt = pulse_t - t
        mask = (dt >= 0.0) & (dt <= 0.35)
        shimmer += np.where(mask, np.sin(2.0 * np.pi * freq * t) * np.exp(-np.maximum(0.0, dt) * 11.0), 0.0) * 0.16

    # Filtered reverse breath noise
    breath = lowpass_simple(rng.uniform(-1.0, 1.0, len(t)), 520.0) * 0.32
    return (sub + shimmer + breath) * rev_env


def main() -> int:
    jobs = [
        ("ui_click.wav", gen_ui_click, 0.70),
        ("typewriter_tick.wav", gen_typewriter_tick, 0.45),
        ("forge_clang.wav", gen_forge_clang, 0.88),
        ("forge_thud.wav", gen_forge_thud, 0.82),
        ("sword_swing.wav", gen_sword_swing, 0.78),
        ("hit_impact.wav", gen_hit_impact, 0.88),
        ("footstep.wav", gen_footstep, 0.48),
        ("time_rewind.wav", gen_time_rewind, 0.86),
    ]
    for fname, fn, peak in jobs:
        samples = fn()
        out_path = OUT_DIR / fname
        save_wav(out_path, samples, peak=peak)
        dur = len(samples) / SAMPLE_RATE
        print(f"[SFX] {out_path.name:22s} | {dur:.3f}s | {out_path.stat().st_size:7d} bytes")
    print(f"[DONE] Generated {len(jobs)} retro 16-bit SFX in {OUT_DIR}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
