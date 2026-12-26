import json
import math
import random
import struct
import wave
import zlib
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = PROJECT_ROOT / "data" / "audio_manifest.json"


def envelope_at(time_ms: float, envelope: dict[str, float]) -> float:
    attack = envelope["attack_ms"]
    decay = envelope["decay_ms"]
    sustain = envelope["sustain_ms"]
    sustain_level = envelope["sustain_level"]
    release = envelope["release_ms"]
    if time_ms < attack:
        return time_ms / attack if attack > 0 else 1.0
    time_ms -= attack
    if time_ms < decay:
        return 1.0 + (sustain_level - 1.0) * time_ms / decay if decay > 0 else sustain_level
    time_ms -= decay
    if time_ms < sustain:
        return sustain_level
    time_ms -= sustain
    if time_ms < release:
        return sustain_level * (1.0 - time_ms / release) if release > 0 else 0.0
    return 0.0


def mix_layer(samples: list[float], layer: dict, rate: int, seed: int) -> None:
    envelope = layer["adsr"]
    duration_ms = sum(envelope[key] for key in ("attack_ms", "decay_ms", "sustain_ms", "release_ms"))
    start = round(layer["start_ms"] * rate / 1000)
    count = min(len(samples) - start, round(duration_ms * rate / 1000))
    phase = 0.0
    filtered_noise = 0.0
    noise = random.Random(seed)
    for index in range(count):
        progress = index / max(1, count - 1)
        frequency = layer["start_hz"] + (layer["end_hz"] - layer["start_hz"]) * progress
        waveform = layer["waveform"]
        if waveform == "sine":
            value = math.sin(math.tau * phase)
        elif waveform == "triangle":
            value = 1.0 - 4.0 * abs(phase - 0.5)
        elif waveform == "pulse":
            width = layer["pulse_width"]
            value = 2.0 * ((1.0 if phase < width else 0.0) - width)
        elif waveform == "noise_white":
            coefficient = 1.0 - math.exp(-math.tau * min(frequency, rate * 0.45) / rate)
            filtered_noise += coefficient * (noise.uniform(-1.0, 1.0) - filtered_noise)
            value = filtered_noise
        else:
            raise ValueError(f"Unknown waveform {waveform}")
        phase = (phase + frequency / rate) % 1.0
        samples[start + index] += value * layer["gain"] * envelope_at(index * 1000.0 / rate, envelope)


def blend_loop(samples: list[float], crossfade_samples: int) -> list[float]:
    middle = samples[crossfade_samples:-crossfade_samples]
    edge = []
    for index in range(crossfade_samples):
        progress = index / max(1, crossfade_samples - 1)
        outgoing = samples[len(samples) - crossfade_samples + index]
        incoming = samples[index + 1]
        edge.append(outgoing + (incoming - outgoing) * progress)
    return middle + edge


def write_sfx(entry: dict, defaults: dict) -> dict[str, object]:
    audio_id = entry["audio_id"]
    synth = entry["synth"]
    rate = defaults["sample_rate_hz"]
    control_rate = defaults["control_rate_hz"]
    if rate % control_rate or defaults["channels"] != 1 or defaults["bits_per_sample"] != 16:
        raise ValueError("Expected mono PCM16 and an integral hold ratio")
    samples = [0.0] * round(synth["duration_ms"] * control_rate / 1000)
    seed = defaults["phase_seed"] + zlib.crc32(audio_id.encode("utf-8"))
    for index, layer in enumerate(synth["layers"]):
        mix_layer(samples, layer, control_rate, seed + index)
    if entry["loop"]:
        fade_samples = round(synth["loop_crossfade_ms"] * control_rate / 1000)
        if not 0 < 2 * fade_samples < len(samples):
            raise ValueError(f"Invalid loop crossfade for {audio_id}")
        samples = blend_loop(samples, fade_samples)
    dc_offset = sum(samples) / len(samples)
    samples = [sample - dc_offset for sample in samples]
    peak = max(abs(sample) for sample in samples)
    if peak <= 0.0:
        raise ValueError(f"Silent synthesis for {audio_id}")
    scale = 32767.0 * 10.0 ** (synth["peak_dbfs"] / 20.0) / peak
    hold = rate // control_rate
    frame_count = len(samples) * hold
    pcm = bytearray(frame_count * 2)
    max_q = 0
    for index, sample in enumerate(samples):
        quantized = max(-32768, min(32767, round(sample * scale)))
        if abs(quantized) > max_q:
            max_q = abs(quantized)
        packed = struct.pack("<h", quantized)
        offset = index * hold * 2
        pcm[offset : offset + hold * 2] = packed * hold
    path = PROJECT_ROOT / entry["asset_path"]
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(rate)
        output.writeframes(pcm)
    measured_dbfs = 20.0 * math.log10(max(1, max_q) / 32767.0)
    return {
        "audio_id": audio_id,
        "path": str(path.relative_to(PROJECT_ROOT)),
        "rate": rate,
        "frames": frame_count,
        "duration_ms": round(frame_count * 1000.0 / rate, 2),
        "target_dbfs": synth["peak_dbfs"],
        "measured_dbfs": round(measured_dbfs, 3),
        "loop": entry["loop"],
    }


def main() -> None:
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    for entry in manifest["sfx"]:
        info = write_sfx(entry, manifest["sfx_synth_defaults"])
        err = abs(float(info["measured_dbfs"]) - float(info["target_dbfs"]))
        assert err <= 0.1, f"Peak dBFS error too high for {info['audio_id']}: {err}"
        print(
            f"[OK] {info['audio_id']:24s} | {info['rate']}Hz mono PCM16 | "
            f"{info['duration_ms']:7.2f}ms | peak={info['measured_dbfs']:6.2f} dBFS "
            f"(target {info['target_dbfs']} dBFS) | loop={info['loop']}"
        )


if __name__ == "__main__":
    main()
