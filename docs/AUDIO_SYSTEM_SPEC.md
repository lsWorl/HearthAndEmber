# 《炉火与余烬》音频系统规格

## 1. 文件和总线

- 全局单例 `AudioManager` 注册 `res://autoloads/AudioManager.gd`，顺序在 `GameState` 和 `LoopManager` 之后。继承 `Node`。根场景负责订阅游戏阶段和地图就绪，将 `scene_epoch` 与 cue 调用传给单例。其余负责演出的节点用请求接口播放，不直接寻址内部播放器。
- 数据文件为 [audio_manifest.json](../data/audio_manifest.json)，`schema_version = 1`。资源路径存储为相对项目根的路径，运行时加 `res://`。每个项目 ID 唯一。配置在单例 `_ready()` 读一次，JSON 原始输入先校验，再转换为类型化定义。首次请求资源时预载入单例缓存，也可在标题界面调用预热。主线程播放路径不读 JSON。
- 音频总线布局使用 `res://default_bus_layout.tres`。Godot 根总线保留 `Master`（−3 dB）。建下列子总线，全部送入 `Master`。总线增益与条目增益相加。验收使用全部总线默认值。

| `bus_id` | 初始增益 | 用途 |
| --- | --- | --- |
| `music` | −5 dB | 两个 BGM 播放器 |
| `sfx` | −4 dB | 打铁、挥剑、命中、闪避、门铃 |
| `ui` | −3 dB | 打字机 |
| `cinematic` | −3 dB | 死亡镜头心跳、打铁回声 |
| `ambience` | −4 dB | 雨与炉火循环 |

## 2. 单例类型契约

内部 GDScript 类型包括 `ManifestEntry`、`PlaybackVoice`、`BgmLane`，均为类型化 `RefCounted` 数据类。注册名和脚本路径按上文，业务方法、字段、信号、cue ID 均用 `snake_case`。Godot 4.3 兼容要求使用简单 `Dictionary` 作为 JSON 边界，内部使用 `Array[ManifestEntry]` 和独立数据类，避免依赖后续版本才提供的类型化字典。

| 类别 | 接口 |
| --- | --- |
| 只读属性 | `current_bgm_id: StringName`、`scene_epoch: int`、`playback_paused: bool`、`active_voice_count: int` |
| 信号 | `bgm_changed(previous_id: StringName, current_id: StringName)` |
| 信号 | `sfx_started(voice_id: int, cue_id: StringName)`、`sfx_finished(voice_id: int, cue_id: StringName, reason_id: StringName)` |
| 信号 | `audio_asset_unavailable(cue_id: StringName, reason_id: StringName)` |
| 方法 | `preload_cues(cue_ids: Array[StringName]) -> Array[StringName]`，返回失败 ID |
| 方法 | `set_scene_epoch(value: int) -> void`，接受严格递增值并释放过期地图声部 |
| 方法 | `play_bgm(cue_id: StringName, fade_sec: float = 0.70) -> bool` |
| 方法 | `stop_bgm(fade_sec: float = 0.35) -> void` |
| 方法 | `play_sfx(cue_id: StringName, gain_db: float = 0.0, owner_scene_epoch: int = 0) -> int` |
| 方法 | `start_ambience(cue_id: StringName, owner_scene_epoch: int, fade_sec: float = 0.25) -> int` |
| 方法 | `stop_voice(voice_id: int, fade_sec: float = 0.0) -> bool` |
| 方法 | `set_bus_offset_db(bus_id: StringName, offset_db: float, duration_sec: float = 0.10) -> bool` |
| 方法 | `set_playback_paused(value: bool) -> void` |

- 非有限数值视为无效调用。有效淡变时间夹紧为 0–5 秒，`gain_db` 夹紧为 −36–6 dB，`offset_db` 夹紧为 −80–0 dB 并相对初始总线增益。`voice_id` 从 1 单调递增，失败为 0。ID 仅在本次运行有效，重复停止已释放的 ID 返回 `false`。
- `play_sfx` 只接收单次条目。`start_ambience` 只接收循环条目，按 `(cue_id, owner_scene_epoch)` 幂等，需正数且是当前代次。单次 `owner_scene_epoch = 0` 表示全局声音，正数必须等于当前代次。听感冷却使用有效音频时间；暂停时新请求返回 `0`，暂停前请求正常恢复。来自暂停控制页的声音由独立 UI 路径处理，本 MVP 无此 cue。
- 终止原因 `completed`、`stopped`、`stolen`、`scene_changed`。资源失败原因 `unknown_cue`、`invalid_manifest`、`missing_asset`、`invalid_asset_type`，同 ID 与原因日志只记一次。读不到资源时返回失败，之前正在播放的 BGM 可以继续，场景无需等待音频。

## 3. BGM 双播放器及淡变

创建两个 `AudioStreamPlayer`，均在 `music` 总线，`max_polyphony = 1`。在自己的有效音频时钟推进转场，两个音量使用线性增益做等功率交叉淡变。

```text
p = clamp(elapsed_sec / fade_sec, 0, 1)
gain_out = initial_gain_out * cos(p * PI / 2)
gain_in  = final_gain_in * sin(p * PI / 2)
volume_db = 20 * log10(max(gain, 0.0001))
```

- 空闲时加载新流，开始播放前设置静音音量。开始时把 `current_bgm_id` 更新为正进入的曲目并发 `bgm_changed`。完成后停止并清空旧通道。`fade_sec = 0` 当帧切换。重复请求当前目标直接成功，无新信号、无重播。`stop_bgm` 同时淡出两个现用通道，完成后置空并发信号一次。
- 正在交叉淡变时保留最新的一条待播放请求。现有转场结束即消费它。相同目标取消异曲待播。`stop_bgm` 清待播并从两通道当前增益开始淡出。停止期间收到的新请求同样只保留最新一条，并在停止完成后启动。入队时先校验曲目和资源，避免无效请求挤占有效请求。
- `AudioStreamOggVorbis` 复制实例后设 `loop` 和 `loop_offset`。文件尾按交付拍数裁切，开始点用清单 `loop_start_sec`，采样内插保持接缝连续。四首 BGM 条目给出原创制作参数，验收按清单路径交付循环 `.ogg`。循环时长为 `loop_bars * 4 * 60 / bpm`，写入误差至多一个采样。音量以制作端目标 LUFS 校准，播放目标增益 `final_gain_in = 1.0`。
- 标题显示用 `bgm_title`，店铺确认用 `bgm_shop_warm`，森林确认用 `bgm_forest_mist`，雨夜街道或初遇插画用 `bgm_rainy_reunion`。晴天街道沿用店铺曲目。正常换图使用 700 ms，重复地图确认无重播。首次死亡按表现规格压低 `music` 和 `ambience`，用 `cinematic` 播心跳、锤声，清晨确认时恢复偏移并入店铺曲。
- 正常 BGM 以地图与演出状态路由。倒流 1.1 秒时执行 `stop_bgm(0.3)`，清晨的新请求可在结束后入场。初遇 CG 进门时对雨声句柄作 120 ms 淡出，铺内炉火循环由新地图拥有。

## 4. SFX 对象池

- `_ready()` 创建 24 个 `AudioStreamPlayer`，其中 2 个留给 `cinematic` 的两个故事声部，2 个留给 `ambience` 循环，其余 20 个复用作 `sfx` 和 `ui`。每个节点 `max_polyphony = 1`。将播放器、播放代次、`voice_id`、`cue_id`、拥有地图、优先级、开始时钟、基础音量一并放入 `PlaybackVoice`。
- 先按 ID 校验、地图代次、`repeat_guard_ms` 和 `max_instances` 筛选。存在空闲时取最小池索引。池满时只在同组、优先级严格较低者中抢占，先取最低优先级，再取最早启动，最后取最小池索引。池满无可抢占对象时返回 0。所有失败和被拒请求不更新最后发声时钟。
- 每次成功调用采样 `pitch_scale = rng.randf_range(entry.pitch_min, entry.pitch_max)`，音量 `entry.volume_db + gain_db`。音高范围只影响实际播放，不影响谱面、阶段或动作判定。音频 RNG 使用独立实例，可注入测试种子，不能消耗游戏 RNG。`start_ambience` 使用 `pitch_scale = 1.0`。
- 安装 `finished` 回调时绑定 `voice_id` 和槽位代次，槽位复用前断开旧回调，过期回调无副作用。主动停止、抢占和换图显式结算终态并发 `sfx_finished`。新图使旧地图的普通音效立即释放。旧环境 voice 从当前增益淡出 120 ms 后回池，必要时先释放该分组中已失效的 voice，为新环境腾出槽位。
- 单例采用 `PROCESS_MODE_ALWAYS` 接收暂停通知，通过 `stream_paused` 暂停实际流。暂停时冻结音频播放、淡变和重复间隔。窗口重新聚焦且游戏菜单已解除暂停时恢复。抢占、手动停止和场景销毁的结算在暂停期间仍可运行。

## 5. Cue 绑定

| ID | 播放点 |
| --- | --- |
| `sfx_forge_perfect` | 新判定窗命中提交，配 2 px 震动和金色火星 |
| `sfx_forge_miss` | 合法的窗外敲击 |
| `sfx_type_female`、`sfx_type_male` | 打字机每两个可发声字符，间隔至少 62 ms。女性基础脉冲 680→505 Hz，男性 410→296 Hz |
| `sfx_sword_swing` | 输入发起有效普攻，命中与否均可播放 |
| `sfx_sword_hit` | `hit_basic` 成功提交的第一帧 |
| `sfx_noah_dodge` | 闪避进入有效窗口 |
| `sfx_rewind_heartbeat` | `noah_awakening` 0.0 秒 |
| `sfx_rewind_hammer_echo` | `noah_awakening` 0.3 秒。素材第 0.2 秒含第二次敲击 |
| `sfx_door_chime` | `door_chime`，初遇雨夜推门等带铃动作 |
| `sfx_rain_loop` | 雨夜街道环境占用。进店淡出，保留近处炉火 |
| `sfx_hearth_loop` | 店铺就绪后的炉火，`hearth_crackle` 与 `hearth_crackle_tail` 改现有环境音量或停止 |

旧演出中的 `morning_hammer_rhythm` 在倒流段映射到 `sfx_rewind_hammer_echo`，按照 `scene_epoch` 和时间点去重。其他普通场景的锤声可用 `sfx_forge_perfect` 以 −10 dB 作单次安静敲击。结构化的 12 个 cue 之外，其余故事表音效标识继续作为可选音轨绑定点。

## 6. Python 16-bit 波形合成

下面的标准库脚本存为 `tools/generate_sfx.py`。从项目根运行 `python tools/generate_sfx.py`，全量生成 12 个 `.wav`。脚本按清单的层叠时间、起止频率和 ADSR 计算波形。`noise_white` 为确定性伪随机噪声，频率字段定义一阶低通截止频率，其他波形定义基频。默认 22,050 Hz 单声道 PCM16，控制更新频率 11,025 Hz，通过两采样阶梯保留复古颗粒。

```python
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
        return time_ms / attack
    time_ms -= attack
    if time_ms < decay:
        return 1.0 + (sustain_level - 1.0) * time_ms / decay
    time_ms -= decay
    if time_ms < sustain:
        return sustain_level
    time_ms -= sustain
    if time_ms < release:
        return sustain_level * (1.0 - time_ms / release)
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


def write_sfx(entry: dict, defaults: dict) -> None:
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
    for index, sample in enumerate(samples):
        quantized = max(-32768, min(32767, round(sample * scale)))
        packed = struct.pack("<h", quantized)
        offset = index * hold * 2
        pcm[offset:offset + hold * 2] = packed * hold
    path = PROJECT_ROOT / entry["asset_path"]
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(rate)
        output.writeframes(pcm)


def main() -> None:
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    for entry in manifest["sfx"]:
        write_sfx(entry, manifest["sfx_synth_defaults"])


if __name__ == "__main__":
    main()
```

环境声输出长度等于 `duration_ms - loop_crossfade_ms`，误差在一个控制采样以内。Godot 导入保持 `AudioStreamWAV.FORMAT_16_BITS` 和单声道，循环条目设 `loop_mode = AudioStreamWAV.LOOP_FORWARD`、`loop_begin = 0`、`loop_end = stream.data.size() / 2`（采样帧索引上界，GDScript 用整数转换）。非循环条目设 `LOOP_DISABLED`。启动时由管理器对加载资源做深复制再配置循环标志。

## 7. 验收

- 生成十二个文件，逐头验证 PCM16、22,050 Hz 与单声道，峰值误差 ≤0.1 dB，雨和炉火循环接缝无点击。重复运行输出字节相同。
- 两个 BGM 交叉淡变点在 0.0、0.35 和 0.70 秒取样，0.35 秒两端等权约 −3.01 dB。快速切换三次只播放最后一个等待请求。同一曲目重复请求不会从头开始。
- 暂停 2 秒后声音、重复间隔和淡变在原进度恢复。24 槽上限、最大并发和抢占优先级可重复。快速换图时旧雨声退出，过期回调不能释放新的 voice。
- 缺失任意一首 BGM 时流程继续并发一次资源信号。将占位 SFX 导入后，按主线逐项验收打铁、打字、挥剑、命中、闪避、心跳、锤响、门铃和两套环境声。
