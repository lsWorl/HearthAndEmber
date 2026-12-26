extends Node

# Global strongly-typed AudioManager implementing docs/AUDIO_SYSTEM_SPEC.md
# Registered as Autoload `AudioManager` from res://autoloads/AudioManager.gd.

signal bgm_changed(previous_id: StringName, current_id: StringName)
signal sfx_started(voice_id: int, cue_id: StringName)
signal sfx_finished(voice_id: int, cue_id: StringName, reason_id: StringName)
signal audio_asset_unavailable(cue_id: StringName, reason_id: StringName)

const MANIFEST_PATH: String = "res://data/audio_manifest.json"
const TOTAL_VOICE_SLOTS: int = 24
const CINEMATIC_SLOT_START: int = 0
const CINEMATIC_SLOT_COUNT: int = 2
const AMBIENCE_SLOT_START: int = 2
const AMBIENCE_SLOT_COUNT: int = 2
const SFX_SLOT_START: int = 4
const SFX_SLOT_COUNT: int = 20
const MIN_LINEAR_GAIN: float = 0.0001
const AMBIENCE_SCENE_FADE_SEC: float = 0.12

const DEFAULT_BUS_BASE_DB: Dictionary = {
	&"Master": -3.0,
	&"music": -5.0,
	&"sfx": -4.0,
	&"ui": -3.0,
	&"cinematic": -3.0,
	&"ambience": -4.0,
}

# Fallback alias table covering all 46 story_beats_v2.json cue_ids + legacy short names
# Format: alias_id -> {"target": StringName, "gain_db": float, "pitch_mult": float}
const CUE_ALIAS_MAP: Dictionary = {
	# BGM map/alias helpers
	&"shop": {"target": &"bgm_shop_warm", "gain_db": 0.0, "pitch_mult": 1.0},
	&"hearth_shop": {"target": &"bgm_shop_warm", "gain_db": 0.0, "pitch_mult": 1.0},
	&"town": {"target": &"bgm_shop_warm", "gain_db": 0.0, "pitch_mult": 1.0},
	&"town_street": {"target": &"bgm_shop_warm", "gain_db": 0.0, "pitch_mult": 1.0},
	&"town_street_rain": {"target": &"bgm_rainy_reunion", "gain_db": 0.0, "pitch_mult": 1.0},
	&"forest": {"target": &"bgm_forest_mist", "gain_db": 0.0, "pitch_mult": 1.0},
	&"graywood": {"target": &"bgm_forest_mist", "gain_db": 0.0, "pitch_mult": 1.0},
	&"misty_forest": {"target": &"bgm_forest_mist", "gain_db": 0.0, "pitch_mult": 1.0},
	# Legacy short SFX names
	&"ui_click": {"target": &"sfx_type_female", "gain_db": 4.0, "pitch_mult": 1.12},
	&"typewriter_tick": {"target": &"sfx_type_female", "gain_db": 0.0, "pitch_mult": 1.0},
	&"forge_clang": {"target": &"sfx_forge_perfect", "gain_db": 0.0, "pitch_mult": 1.0},
	&"forge_thud": {"target": &"sfx_forge_miss", "gain_db": 0.0, "pitch_mult": 1.0},
	&"sword_swing": {"target": &"sfx_sword_swing", "gain_db": 0.0, "pitch_mult": 1.0},
	&"hit_impact": {"target": &"sfx_sword_hit", "gain_db": 0.0, "pitch_mult": 1.0},
	&"footstep": {"target": &"sfx_forge_miss", "gain_db": -9.0, "pitch_mult": 0.72},
	&"time_rewind": {"target": &"sfx_rewind_heartbeat", "gain_db": 0.0, "pitch_mult": 1.0},
	# All 46 story_beats_v2.json & forest_events.json cue_ids
	&"beast_heavy_step": {"target": &"sfx_rewind_heartbeat", "gain_db": -2.0, "pitch_mult": 0.85},
	&"beast_impact": {"target": &"sfx_sword_hit", "gain_db": 3.0, "pitch_mult": 0.68},
	&"boots_on_stone": {"target": &"sfx_forge_miss", "gain_db": -7.0, "pitch_mult": 0.78},
	&"cloth_grip_rustle": {"target": &"sfx_noah_dodge", "gain_db": -4.0, "pitch_mult": 1.18},
	&"cloth_on_counter": {"target": &"sfx_noah_dodge", "gain_db": -6.0, "pitch_mult": 0.92},
	&"coins_on_wood": {"target": &"sfx_door_chime", "gain_db": -2.0, "pitch_mult": 1.24},
	&"cup_on_wood": {"target": &"sfx_forge_miss", "gain_db": -5.0, "pitch_mult": 1.15},
	&"dawn_room_tone": {"target": &"sfx_hearth_loop", "gain_db": -8.0, "pitch_mult": 1.0},
	&"door_chime": {"target": &"sfx_door_chime", "gain_db": 0.0, "pitch_mult": 1.0},
	&"erin_off_key_hum": {"target": &"sfx_type_female", "gain_db": -3.0, "pitch_mult": 0.82},
	&"first_eave_drip": {"target": &"sfx_type_female", "gain_db": -4.0, "pitch_mult": 1.32},
	&"forest_ambience_dips": {"target": &"sfx_noah_dodge", "gain_db": -10.0, "pitch_mult": 0.62},
	&"forest_sound_cuts": {"target": &"sfx_rewind_heartbeat", "gain_db": -4.0, "pitch_mult": 1.0},
	&"forest_wind": {"target": &"sfx_noah_dodge", "gain_db": -5.0, "pitch_mult": 0.65},
	&"forest_wind_recedes": {"target": &"sfx_noah_dodge", "gain_db": -8.0, "pitch_mult": 0.58},
	&"gloves_on_wood": {"target": &"sfx_forge_miss", "gain_db": -5.0, "pitch_mult": 0.86},
	&"hearth_crackle": {"target": &"sfx_hearth_loop", "gain_db": 0.0, "pitch_mult": 1.0},
	&"hearth_crackle_near": {"target": &"sfx_hearth_loop", "gain_db": 3.0, "pitch_mult": 1.0},
	&"hearth_crackle_tail": {"target": &"sfx_hearth_loop", "gain_db": -4.0, "pitch_mult": 1.0},
	&"hearth_muffles": {"target": &"sfx_hearth_loop", "gain_db": -8.0, "pitch_mult": 1.0},
	&"herb_pull": {"target": &"sfx_noah_dodge", "gain_db": -3.0, "pitch_mult": 1.28},
	&"leaf_to_stone_steps": {"target": &"sfx_forge_miss", "gain_db": -6.0, "pitch_mult": 0.90},
	&"morning_hammer_rhythm": {"target": &"sfx_rewind_hammer_echo", "gain_db": -2.0, "pitch_mult": 1.0},
	&"newspaper_fold": {"target": &"sfx_noah_dodge", "gain_db": -4.0, "pitch_mult": 1.24},
	&"ore_chip": {"target": &"sfx_forge_perfect", "gain_db": -4.0, "pitch_mult": 1.18},
	&"paper_rustle": {"target": &"sfx_noah_dodge", "gain_db": -5.0, "pitch_mult": 1.30},
	&"puddle_steps": {"target": &"sfx_noah_dodge", "gain_db": -3.0, "pitch_mult": 0.84},
	&"rain_muffles": {"target": &"sfx_rain_loop", "gain_db": -7.0, "pitch_mult": 1.0},
	&"rain_on_blade": {"target": &"sfx_door_chime", "gain_db": -7.0, "pitch_mult": 1.38},
	&"rain_on_glass_fades": {"target": &"sfx_rain_loop", "gain_db": -9.0, "pitch_mult": 1.0},
	&"rain_on_shutter": {"target": &"sfx_rain_loop", "gain_db": -3.0, "pitch_mult": 1.0},
	&"rain_street": {"target": &"sfx_rain_loop", "gain_db": 0.0, "pitch_mult": 1.0},
	&"reverse_ambience": {"target": &"sfx_rewind_heartbeat", "gain_db": -3.0, "pitch_mult": 0.92},
	&"reverse_leaf_rustle": {"target": &"sfx_noah_dodge", "gain_db": -2.0, "pitch_mult": 1.35},
	&"short_blade_swish": {"target": &"sfx_sword_swing", "gain_db": -2.0, "pitch_mult": 1.08},
	&"shutter_slide": {"target": &"sfx_forge_miss", "gain_db": -4.0, "pitch_mult": 0.76},
	&"stone_to_leaf_steps": {"target": &"sfx_noah_dodge", "gain_db": -6.0, "pitch_mult": 0.78},
	&"sword_leans_on_bench": {"target": &"sfx_forge_miss", "gain_db": -5.0, "pitch_mult": 1.06},
	&"sword_on_counter": {"target": &"sfx_forge_perfect", "gain_db": -8.0, "pitch_mult": 0.82},
	&"tea_pour": {"target": &"sfx_rain_loop", "gain_db": -5.0, "pitch_mult": 1.12},
	&"tea_steam_room_tone": {"target": &"sfx_hearth_loop", "gain_db": -6.0, "pitch_mult": 1.0},
	&"towel_unfold": {"target": &"sfx_noah_dodge", "gain_db": -6.0, "pitch_mult": 1.12},
	&"town_dusk_room_tone": {"target": &"sfx_hearth_loop", "gain_db": -10.0, "pitch_mult": 1.0},
	&"wet_boots_on_mat": {"target": &"sfx_forge_miss", "gain_db": -6.0, "pitch_mult": 0.70},
	&"wet_cloth_unwrap": {"target": &"sfx_noah_dodge", "gain_db": -4.0, "pitch_mult": 0.95},
	&"wood_latch": {"target": &"sfx_forge_miss", "gain_db": -2.0, "pitch_mult": 0.92},
}


class ManifestEntry extends RefCounted:
	var audio_id: StringName = &""
	var is_bgm: bool = false
	var asset_path: String = ""
	var bus_id: StringName = &"sfx"
	var volume_db: float = 0.0
	var pitch_min: float = 1.0
	var pitch_max: float = 1.0
	var priority: int = 50
	var max_instances: int = 2
	var repeat_guard_ms: int = 0
	var loop: bool = false
	var loop_start_sec: float = 0.0


class PlaybackVoice extends RefCounted:
	var slot_index: int = -1
	var group_id: StringName = &"sfx"
	var player: AudioStreamPlayer = null
	var slot_generation: int = 0
	var voice_id: int = 0
	var cue_id: StringName = &""
	var owner_scene_epoch: int = 0
	var priority: int = 0
	var started_at_sec: float = 0.0
	var base_volume_db: float = 0.0
	var is_looping: bool = false
	var is_active: bool = false
	var fading_out: bool = false
	var fade_elapsed_sec: float = 0.0
	var fade_duration_sec: float = 0.0
	var fade_start_gain: float = 1.0
	var fade_end_gain: float = 1.0
	var finish_reason_on_fade: StringName = &"stopped"


class BgmLane extends RefCounted:
	var player: AudioStreamPlayer = null
	var cue_id: StringName = &""
	var current_gain: float = 0.0
	var initial_gain: float = 0.0
	var target_gain: float = 0.0


class BusFade extends RefCounted:
	var bus_id: StringName = &""
	var start_offset_db: float = 0.0
	var target_offset_db: float = 0.0
	var elapsed_sec: float = 0.0
	var duration_sec: float = 0.0


var _entries: Array[ManifestEntry] = []
var _entry_by_id: Dictionary = {}
var _stream_cache: Dictionary = {}
var _unavailable_logged: Dictionary = {}
var _last_play_clock_sec: Dictionary = {}

var _bgm_lanes: Array[BgmLane] = []
var _active_bgm_lane_index: int = 0
var _bgm_fading: bool = false
var _bgm_stopping: bool = false
var _bgm_fade_elapsed_sec: float = 0.0
var _bgm_fade_duration_sec: float = 0.0
var _pending_bgm_id: StringName = &""
var _pending_bgm_fade_sec: float = 0.70

var _voices: Array[PlaybackVoice] = []
var _bus_offsets_db: Dictionary = {}
var _user_volume_percent: Dictionary = {
	&"master": 100.0,
	&"bgm": 100.0,
	&"sfx": 100.0,
}
var _bus_fades: Array[BusFade] = []

var _current_bgm_id: StringName = &""
var _scene_epoch: int = 0
var _playback_paused: bool = false
var _next_voice_id: int = 1
var _audio_clock_sec: float = 0.0
var _rng := RandomNumberGenerator.new()

# Read-only properties per AUDIO_SYSTEM_SPEC §2
var current_bgm_id: StringName:
	get: return _current_bgm_id

var scene_epoch: int:
	get: return _scene_epoch

var playback_paused: bool:
	get: return _playback_paused

var active_voice_count: int:
	get:
		var count: int = 0
		for v: PlaybackVoice in _voices:
			if v.is_active:
				count += 1
		return count


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_init_bus_offsets()
	_load_manifest()
	_init_bgm_lanes()
	_init_voice_pool()


func _process(delta: float) -> void:
	if _playback_paused:
		return
	if is_nan(delta) or is_inf(delta) or delta <= 0.0:
		return
	_audio_clock_sec += delta
	_step_bgm_fade(delta)
	_step_voice_fades(delta)
	_step_bus_fades(delta)


func set_rng_seed(seed_value: int) -> void:
	_rng.seed = seed_value


func get_sfx_pool_size() -> int:
	return _voices.size()


func get_cue_alias_map() -> Dictionary:
	return CUE_ALIAS_MAP.duplicate(true)


func resolve_cue_alias(cue_id: StringName) -> Dictionary:
	if _entry_by_id.has(cue_id):
		return {"target": cue_id, "gain_db": 0.0, "pitch_mult": 1.0, "aliased": false}
	if CUE_ALIAS_MAP.has(cue_id):
		var raw: Dictionary = CUE_ALIAS_MAP[cue_id] as Dictionary
		return {
			"target": raw["target"] as StringName,
			"gain_db": float(raw.get("gain_db", 0.0)),
			"pitch_mult": float(raw.get("pitch_mult", 1.0)),
			"aliased": true,
		}
	return {}


func has_cue_or_alias(cue_id: StringName) -> bool:
	var resolved: Dictionary = resolve_cue_alias(cue_id)
	if resolved.is_empty():
		return false
	return _entry_by_id.has(resolved["target"])


func preload_cues(cue_ids: Array[StringName]) -> Array[StringName]:
	var failed: Array[StringName] = []
	for cue_id: StringName in cue_ids:
		var resolved: Dictionary = resolve_cue_alias(cue_id)
		if resolved.is_empty():
			_report_unavailable(cue_id, &"unknown_cue")
			failed.append(cue_id)
			continue
		var target_id: StringName = resolved["target"] as StringName
		var entry: ManifestEntry = _entry_by_id.get(target_id, null) as ManifestEntry
		if entry == null:
			_report_unavailable(cue_id, &"unknown_cue")
			failed.append(cue_id)
			continue
		if _load_entry_stream(entry) == null:
			failed.append(cue_id)
	return failed


func set_scene_epoch(value: int) -> void:
	if value <= _scene_epoch:
		return
	_scene_epoch = value
	for voice: PlaybackVoice in _voices:
		if not voice.is_active:
			continue
		if voice.owner_scene_epoch <= 0 or voice.owner_scene_epoch == _scene_epoch:
			continue
		if voice.group_id == &"ambience":
			if not voice.fading_out:
				_begin_voice_fade(voice, voice.fade_end_gain if voice.fade_duration_sec > 0.0 else 1.0, 0.0, AMBIENCE_SCENE_FADE_SEC, true, &"scene_changed")
		else:
			_release_voice(voice, &"scene_changed")


func play_bgm(cue_id: StringName, fade_sec: float = 0.70) -> bool:
	if not _is_finite_float(fade_sec):
		return false
	var resolved: Dictionary = resolve_cue_alias(cue_id)
	if resolved.is_empty():
		_report_unavailable(cue_id, &"unknown_cue")
		return false
	var target_id: StringName = resolved["target"] as StringName
	var entry: ManifestEntry = _entry_by_id.get(target_id, null) as ManifestEntry
	if entry == null or not entry.is_bgm:
		_report_unavailable(cue_id, &"unknown_cue")
		return false
	var stream: AudioStream = _load_entry_stream(entry)
	if stream == null:
		return false

	var clamped_fade: float = clampf(fade_sec, 0.0, 5.0)
	if target_id == _current_bgm_id and not _bgm_stopping:
		_pending_bgm_id = &""
		return true

	if _bgm_fading or _bgm_stopping:
		_pending_bgm_id = target_id
		_pending_bgm_fade_sec = clamped_fade
		return true

	_start_bgm_transition(entry, stream, clamped_fade)
	return true


func stop_bgm(fade_sec: float = 0.35) -> void:
	if not _is_finite_float(fade_sec):
		return
	_pending_bgm_id = &""
	var clamped_fade: float = clampf(fade_sec, 0.0, 5.0)
	if _current_bgm_id == &"" and not _bgm_fading and not _bgm_stopping:
		return

	if clamped_fade <= 0.0001:
		var prev: StringName = _current_bgm_id
		for lane: BgmLane in _bgm_lanes:
			lane.player.stop()
			lane.player.stream = null
			lane.cue_id = &""
			lane.current_gain = 0.0
			lane.initial_gain = 0.0
			lane.target_gain = 0.0
		_bgm_fading = false
		_bgm_stopping = false
		_current_bgm_id = &""
		if prev != &"":
			bgm_changed.emit(prev, &"")
		return

	_bgm_stopping = true
	_bgm_fading = true
	_bgm_fade_elapsed_sec = 0.0
	_bgm_fade_duration_sec = clamped_fade
	for lane: BgmLane in _bgm_lanes:
		lane.initial_gain = lane.current_gain
		lane.target_gain = 0.0


func play_sfx(cue_id: StringName, gain_db: float = 0.0, owner_scene_epoch: int = 0) -> int:
	if _playback_paused:
		return 0
	if not _is_finite_float(gain_db):
		return 0
	if owner_scene_epoch < 0:
		return 0
	if owner_scene_epoch > 0 and owner_scene_epoch != _scene_epoch:
		return 0

	var resolved: Dictionary = resolve_cue_alias(cue_id)
	if resolved.is_empty():
		_report_unavailable(cue_id, &"unknown_cue")
		return 0
	var target_id: StringName = resolved["target"] as StringName
	var alias_gain_db: float = float(resolved["gain_db"])
	var alias_pitch_mult: float = float(resolved["pitch_mult"])

	var entry: ManifestEntry = _entry_by_id.get(target_id, null) as ManifestEntry
	if entry == null or entry.is_bgm:
		_report_unavailable(cue_id, &"unknown_cue")
		return 0

	# If a story cue_id aliases onto a looping ambience entry (e.g. hearth_crackle -> sfx_hearth_loop),
	# allow one-shot or ambience routing cleanly without rejecting valid aliased story cues!
	if entry.loop and not bool(resolved["aliased"]):
		return 0
	if entry.loop and bool(resolved["aliased"]):
		var amb_epoch: int = owner_scene_epoch if owner_scene_epoch > 0 else maxi(1, _scene_epoch)
		if _scene_epoch == 0:
			_scene_epoch = amb_epoch
		return start_ambience(target_id, amb_epoch, 0.20)

	# Repeat guard check using effective audio clock
	if entry.repeat_guard_ms > 0 and _last_play_clock_sec.has(cue_id):
		var elapsed_ms: float = (_audio_clock_sec - float(_last_play_clock_sec[cue_id])) * 1000.0
		if elapsed_ms < float(entry.repeat_guard_ms):
			return 0

	# Max instances check for this cue
	var running_same: int = 0
	for v: PlaybackVoice in _voices:
		if v.is_active and v.cue_id == cue_id:
			running_same += 1
	if running_same >= entry.max_instances:
		return 0

	var stream: AudioStream = _load_entry_stream(entry)
	if stream == null:
		return 0

	var group_id: StringName = &"cinematic" if entry.bus_id == &"cinematic" else &"sfx"
	var slot: PlaybackVoice = _allocate_voice_slot(group_id, entry.priority)
	if slot == null:
		return 0

	var clamped_gain: float = clampf(gain_db + alias_gain_db, -36.0, 6.0)
	var sampled_pitch: float = _rng.randf_range(entry.pitch_min, entry.pitch_max) * alias_pitch_mult
	sampled_pitch = clampf(sampled_pitch, 0.25, 3.0)

	var voice_id: int = _next_voice_id
	_next_voice_id += 1

	_disconnect_voice_finished(slot)
	slot.slot_generation += 1
	slot.voice_id = voice_id
	slot.cue_id = cue_id
	slot.owner_scene_epoch = owner_scene_epoch
	slot.priority = entry.priority
	slot.started_at_sec = _audio_clock_sec
	slot.base_volume_db = entry.volume_db + clamped_gain
	slot.is_looping = false
	slot.is_active = true
	slot.fading_out = false
	slot.fade_duration_sec = 0.0
	slot.fade_elapsed_sec = 0.0

	slot.player.bus = _safe_bus_name(entry.bus_id)
	slot.player.stream = stream
	slot.player.pitch_scale = sampled_pitch
	slot.player.volume_db = slot.base_volume_db
	slot.player.stream_paused = false
	var gen: int = slot.slot_generation
	slot.player.finished.connect(_on_voice_stream_finished.bind(slot.slot_index, voice_id, gen))
	slot.player.play()

	_last_play_clock_sec[cue_id] = _audio_clock_sec
	sfx_started.emit(voice_id, cue_id)
	return voice_id


func start_ambience(cue_id: StringName, owner_scene_epoch: int, fade_sec: float = 0.25) -> int:
	if _playback_paused:
		return 0
	if not _is_finite_float(fade_sec):
		return 0
	if owner_scene_epoch <= 0 or owner_scene_epoch != _scene_epoch:
		return 0

	var resolved: Dictionary = resolve_cue_alias(cue_id)
	if resolved.is_empty():
		_report_unavailable(cue_id, &"unknown_cue")
		return 0
	var target_id: StringName = resolved["target"] as StringName
	var alias_gain_db: float = float(resolved["gain_db"])
	var entry: ManifestEntry = _entry_by_id.get(target_id, null) as ManifestEntry
	if entry == null or entry.is_bgm or not entry.loop:
		_report_unavailable(cue_id, &"unknown_cue")
		return 0

	# Idempotent per (cue_id, owner_scene_epoch)
	for v: PlaybackVoice in _voices:
		if v.is_active and v.group_id == &"ambience" and v.cue_id == target_id and v.owner_scene_epoch == owner_scene_epoch and not v.fading_out:
			return v.voice_id

	var stream: AudioStream = _load_entry_stream(entry)
	if stream == null:
		return 0

	# Free stale/fading ambience voices first if pool is full
	var slot: PlaybackVoice = _allocate_ambience_slot(entry.priority)
	if slot == null:
		return 0

	var clamped_fade: float = clampf(fade_sec, 0.0, 5.0)
	var voice_id: int = _next_voice_id
	_next_voice_id += 1

	_disconnect_voice_finished(slot)
	slot.slot_generation += 1
	slot.voice_id = voice_id
	slot.cue_id = target_id
	slot.owner_scene_epoch = owner_scene_epoch
	slot.priority = entry.priority
	slot.started_at_sec = _audio_clock_sec
	slot.base_volume_db = entry.volume_db + clampf(alias_gain_db, -36.0, 6.0)
	slot.is_looping = true
	slot.is_active = true
	slot.fading_out = false

	slot.player.bus = _safe_bus_name(entry.bus_id)
	slot.player.stream = stream
	slot.player.pitch_scale = 1.0
	slot.player.stream_paused = false
	if clamped_fade > 0.0001:
		slot.player.volume_db = slot.base_volume_db + _linear_to_db(MIN_LINEAR_GAIN)
		_begin_voice_fade(slot, MIN_LINEAR_GAIN, 1.0, clamped_fade, false, &"")
	else:
		slot.fade_duration_sec = 0.0
		slot.player.volume_db = slot.base_volume_db
	slot.player.play()

	sfx_started.emit(voice_id, target_id)
	return voice_id


func stop_voice(voice_id: int, fade_sec: float = 0.0) -> bool:
	if voice_id <= 0 or not _is_finite_float(fade_sec):
		return false
	var clamped_fade: float = clampf(fade_sec, 0.0, 5.0)
	for voice: PlaybackVoice in _voices:
		if voice.is_active and voice.voice_id == voice_id:
			if clamped_fade <= 0.0001:
				_release_voice(voice, &"stopped")
			else:
				var curr_gain: float = _db_to_linear(voice.player.volume_db - voice.base_volume_db)
				_begin_voice_fade(voice, curr_gain, 0.0, clamped_fade, true, &"stopped")
			return true
	return false


func set_bus_offset_db(bus_id: StringName, offset_db: float, duration_sec: float = 0.10) -> bool:
	if not _is_finite_float(offset_db) or not _is_finite_float(duration_sec):
		return false
	var bus_idx: int = AudioServer.get_bus_index(bus_id)
	if bus_idx < 0:
		return false
	var clamped_offset: float = clampf(offset_db, -80.0, 0.0)
	var clamped_dur: float = clampf(duration_sec, 0.0, 5.0)

	# Remove any existing fade on this bus
	for i: int in range(_bus_fades.size() - 1, -1, -1):
		if _bus_fades[i].bus_id == bus_id:
			_bus_fades.remove_at(i)

	if clamped_dur <= 0.0001:
		_apply_bus_offset_now(bus_id, clamped_offset)
		return true

	var fade := BusFade.new()
	fade.bus_id = bus_id
	fade.start_offset_db = float(_bus_offsets_db.get(bus_id, 0.0))
	fade.target_offset_db = clamped_offset
	fade.elapsed_sec = 0.0
	fade.duration_sec = clamped_dur
	_bus_fades.append(fade)
	return true


func set_user_volume_percent(channel: StringName, percent: float) -> void:
	if not _is_finite_float(percent):
		return
	var clamped: float = clampf(percent, 0.0, 100.0)
	_user_volume_percent[channel] = clamped
	match channel:
		&"master":
			_apply_bus_offset_now(&"Master", float(_bus_offsets_db.get(&"Master", 0.0)))
		&"bgm":
			_apply_bus_offset_now(&"music", float(_bus_offsets_db.get(&"music", 0.0)))
		&"sfx":
			for b: StringName in [&"sfx", &"ui", &"ambience", &"cinematic"]:
				_apply_bus_offset_now(b, float(_bus_offsets_db.get(b, 0.0)))


func get_user_volume_percent(channel: StringName) -> float:
	return float(_user_volume_percent.get(channel, 100.0))


func get_max_voice_finished_connections() -> int:
	var max_conns: int = 0
	for voice: PlaybackVoice in _voices:
		if voice.player != null:
			var count: int = voice.player.finished.get_connections().size()
			if count > max_conns:
				max_conns = count
	return max_conns


func set_playback_paused(value: bool) -> void:
	if _playback_paused == value:
		return
	_playback_paused = value
	for lane: BgmLane in _bgm_lanes:
		if lane.player.stream != null:
			lane.player.stream_paused = value
	for voice: PlaybackVoice in _voices:
		if voice.is_active and voice.player.stream != null:
			voice.player.stream_paused = value


# --- Internal BGM equal-power crossfade ---

func _start_bgm_transition(entry: ManifestEntry, stream: AudioStream, fade_sec: float) -> void:
	var prev_id: StringName = _current_bgm_id
	var out_lane: BgmLane = _bgm_lanes[_active_bgm_lane_index]
	var next_idx: int = 1 - _active_bgm_lane_index
	var in_lane: BgmLane = _bgm_lanes[next_idx]
	_active_bgm_lane_index = next_idx
	_current_bgm_id = entry.audio_id
	_bgm_stopping = false

	in_lane.cue_id = entry.audio_id
	in_lane.player.stream = stream
	in_lane.player.stream_paused = _playback_paused

	if fade_sec <= 0.0001:
		out_lane.player.stop()
		out_lane.player.stream = null
		out_lane.cue_id = &""
		out_lane.current_gain = 0.0
		in_lane.current_gain = 1.0
		in_lane.player.volume_db = 0.0
		in_lane.player.play()
		_bgm_fading = false
		bgm_changed.emit(prev_id, _current_bgm_id)
		return

	in_lane.current_gain = 0.0
	in_lane.initial_gain = 0.0
	in_lane.target_gain = 1.0
	in_lane.player.volume_db = _linear_to_db(MIN_LINEAR_GAIN)
	in_lane.player.play()

	out_lane.initial_gain = out_lane.current_gain if out_lane.player.playing else 0.0
	out_lane.target_gain = 0.0

	_bgm_fading = true
	_bgm_fade_elapsed_sec = 0.0
	_bgm_fade_duration_sec = fade_sec
	bgm_changed.emit(prev_id, _current_bgm_id)


func _step_bgm_fade(delta: float) -> void:
	if not _bgm_fading:
		return
	_bgm_fade_elapsed_sec += delta
	var p: float = clampf(_bgm_fade_elapsed_sec / maxf(0.0001, _bgm_fade_duration_sec), 0.0, 1.0)
	var cos_val: float = cos(p * PI * 0.5)
	var sin_val: float = sin(p * PI * 0.5)

	if _bgm_stopping:
		for lane: BgmLane in _bgm_lanes:
			if lane.player.playing:
				lane.current_gain = lane.initial_gain * cos_val
				lane.player.volume_db = _linear_to_db(lane.current_gain)
		if p >= 1.0:
			var prev: StringName = _current_bgm_id
			for lane: BgmLane in _bgm_lanes:
				lane.player.stop()
				lane.player.stream = null
				lane.cue_id = &""
				lane.current_gain = 0.0
			_bgm_fading = false
			_bgm_stopping = false
			_current_bgm_id = &""
			if prev != &"":
				bgm_changed.emit(prev, &"")
			_consume_pending_bgm()
		return

	var in_lane: BgmLane = _bgm_lanes[_active_bgm_lane_index]
	var out_lane: BgmLane = _bgm_lanes[1 - _active_bgm_lane_index]
	in_lane.current_gain = in_lane.target_gain * sin_val
	in_lane.player.volume_db = _linear_to_db(in_lane.current_gain)
	if out_lane.player.playing:
		out_lane.current_gain = out_lane.initial_gain * cos_val
		out_lane.player.volume_db = _linear_to_db(out_lane.current_gain)

	if p >= 1.0:
		if out_lane.player.playing:
			out_lane.player.stop()
			out_lane.player.stream = null
			out_lane.cue_id = &""
			out_lane.current_gain = 0.0
		in_lane.current_gain = 1.0
		in_lane.player.volume_db = 0.0
		_bgm_fading = false
		_consume_pending_bgm()


func _consume_pending_bgm() -> void:
	if _pending_bgm_id == &"":
		return
	var next_id: StringName = _pending_bgm_id
	var next_fade: float = _pending_bgm_fade_sec
	_pending_bgm_id = &""
	play_bgm(next_id, next_fade)


# --- Internal Voice Pool & Fades ---

func _allocate_voice_slot(group_id: StringName, req_priority: int) -> PlaybackVoice:
	var start_idx: int = CINEMATIC_SLOT_START if group_id == &"cinematic" else SFX_SLOT_START
	var count: int = CINEMATIC_SLOT_COUNT if group_id == &"cinematic" else SFX_SLOT_COUNT

	# 1. Free slot with lowest pool index
	for i: int in range(start_idx, start_idx + count):
		if not _voices[i].is_active:
			return _voices[i]

	# 2. Steal strictly lower priority within same group (lowest priority -> oldest -> lowest index)
	var victim: PlaybackVoice = null
	for i: int in range(start_idx, start_idx + count):
		var cand: PlaybackVoice = _voices[i]
		if cand.priority >= req_priority:
			continue
		if victim == null:
			victim = cand
		elif cand.priority < victim.priority:
			victim = cand
		elif cand.priority == victim.priority and cand.started_at_sec < victim.started_at_sec:
			victim = cand
	if victim != null:
		_release_voice(victim, &"stolen")
		return victim
	return null


func _allocate_ambience_slot(req_priority: int) -> PlaybackVoice:
	for i: int in range(AMBIENCE_SLOT_START, AMBIENCE_SLOT_START + AMBIENCE_SLOT_COUNT):
		if not _voices[i].is_active:
			return _voices[i]
	# Prefer releasing stale/fading ambience slots first
	for i: int in range(AMBIENCE_SLOT_START, AMBIENCE_SLOT_START + AMBIENCE_SLOT_COUNT):
		var v: PlaybackVoice = _voices[i]
		if v.fading_out or v.owner_scene_epoch != _scene_epoch:
			_release_voice(v, &"scene_changed")
			return v
	# Otherwise strictly lower priority steal
	var victim: PlaybackVoice = null
	for i: int in range(AMBIENCE_SLOT_START, AMBIENCE_SLOT_START + AMBIENCE_SLOT_COUNT):
		var cand: PlaybackVoice = _voices[i]
		if cand.priority < req_priority and (victim == null or cand.started_at_sec < victim.started_at_sec):
			victim = cand
	if victim != null:
		_release_voice(victim, &"stolen")
		return victim
	return null


func _begin_voice_fade(voice: PlaybackVoice, start_gain: float, end_gain: float, duration_sec: float, is_out: bool, reason: StringName) -> void:
	voice.fade_start_gain = start_gain
	voice.fade_end_gain = end_gain
	voice.fade_elapsed_sec = 0.0
	voice.fade_duration_sec = duration_sec
	voice.fading_out = is_out
	voice.finish_reason_on_fade = reason


func _step_voice_fades(delta: float) -> void:
	for voice: PlaybackVoice in _voices:
		if not voice.is_active or voice.fade_duration_sec <= 0.0:
			continue
		voice.fade_elapsed_sec += delta
		var p: float = clampf(voice.fade_elapsed_sec / voice.fade_duration_sec, 0.0, 1.0)
		var gain: float = lerpf(voice.fade_start_gain, voice.fade_end_gain, p)
		voice.player.volume_db = voice.base_volume_db + _linear_to_db(gain)
		if p >= 1.0:
			voice.fade_duration_sec = 0.0
			if voice.fading_out:
				_release_voice(voice, voice.finish_reason_on_fade)


func _on_voice_stream_finished(slot_index: int, bound_voice_id: int, bound_gen: int) -> void:
	if slot_index < 0 or slot_index >= _voices.size():
		return
	var voice: PlaybackVoice = _voices[slot_index]
	if not voice.is_active or voice.voice_id != bound_voice_id or voice.slot_generation != bound_gen:
		return
	_release_voice(voice, &"completed")


func _release_voice(voice: PlaybackVoice, reason_id: StringName) -> void:
	if not voice.is_active:
		return
	var released_id: int = voice.voice_id
	var released_cue: StringName = voice.cue_id
	_disconnect_voice_finished(voice)
	voice.slot_generation += 1
	voice.is_active = false
	voice.fading_out = false
	voice.fade_duration_sec = 0.0
	voice.voice_id = 0
	voice.cue_id = &""
	voice.owner_scene_epoch = 0
	voice.player.stop()
	voice.player.stream = null
	sfx_finished.emit(released_id, released_cue, reason_id)


func _disconnect_voice_finished(voice: PlaybackVoice) -> void:
	var conns: Array = voice.player.finished.get_connections()
	for conn_var: Variant in conns:
		if not (conn_var is Dictionary):
			continue
		var conn: Dictionary = conn_var as Dictionary
		var cb_var: Variant = conn.get("callable")
		if cb_var is Callable:
			var cb: Callable = cb_var as Callable
			if voice.player.finished.is_connected(cb):
				voice.player.finished.disconnect(cb)


# --- Bus Offset Fades ---

func _init_bus_offsets() -> void:
	for bus_key: Variant in DEFAULT_BUS_BASE_DB.keys():
		var bus_name: StringName = bus_key as StringName
		_bus_offsets_db[bus_name] = 0.0
		var idx: int = AudioServer.get_bus_index(bus_name)
		if idx >= 0:
			AudioServer.set_bus_volume_db(idx, float(DEFAULT_BUS_BASE_DB[bus_name]))


func _apply_bus_offset_now(bus_id: StringName, offset_db: float) -> void:
	_bus_offsets_db[bus_id] = offset_db
	var idx: int = AudioServer.get_bus_index(bus_id)
	if idx >= 0:
		var base_db: float = float(DEFAULT_BUS_BASE_DB.get(bus_id, 0.0))
		var ch: StringName = &"master" if bus_id == &"Master" else (&"bgm" if bus_id == &"music" else &"sfx")
		var pct: float = float(_user_volume_percent.get(ch, 100.0))
		var linear: float = clampf(pct / 100.0, 0.0, 1.0)
		AudioServer.set_bus_mute(idx, linear <= 0.001)
		var user_db: float = -80.0 if linear <= 0.001 else _linear_to_db(linear)
		AudioServer.set_bus_volume_db(idx, clampf(base_db + offset_db + user_db, -80.0, 6.0))


func _step_bus_fades(delta: float) -> void:
	for i: int in range(_bus_fades.size() - 1, -1, -1):
		var fade: BusFade = _bus_fades[i]
		fade.elapsed_sec += delta
		var p: float = clampf(fade.elapsed_sec / maxf(0.0001, fade.duration_sec), 0.0, 1.0)
		_apply_bus_offset_now(fade.bus_id, lerpf(fade.start_offset_db, fade.target_offset_db, p))
		if p >= 1.0:
			_bus_fades.remove_at(i)


# --- Manifest & Pool Initialization ---

func _load_manifest() -> void:
	_entries.clear()
	_entry_by_id.clear()
	if not FileAccess.file_exists(MANIFEST_PATH):
		_report_unavailable(&"audio_manifest", &"invalid_manifest")
		return
	var file: FileAccess = FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if file == null:
		_report_unavailable(&"audio_manifest", &"invalid_manifest")
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		_report_unavailable(&"audio_manifest", &"invalid_manifest")
		return
	var doc: Dictionary = parsed as Dictionary
	if int(doc.get("schema_version", -1)) != 1:
		_report_unavailable(&"audio_manifest", &"invalid_manifest")
		return

	var bgm_list: Variant = doc.get("bgm", [])
	if bgm_list is Array:
		for item_var: Variant in (bgm_list as Array):
			if item_var is Dictionary:
				var item: Dictionary = item_var as Dictionary
				var entry := ManifestEntry.new()
				entry.audio_id = StringName(str(item.get("audio_id", "")))
				entry.is_bgm = true
				entry.asset_path = "res://%s" % str(item.get("asset_path", ""))
				entry.bus_id = StringName(str(item.get("bus_id", "music")))
				entry.loop = bool(item.get("loop", true))
				entry.loop_start_sec = float(item.get("loop_start_sec", 0.0))
				if entry.audio_id != &"" and not _entry_by_id.has(entry.audio_id):
					_entries.append(entry)
					_entry_by_id[entry.audio_id] = entry

	var sfx_list: Variant = doc.get("sfx", [])
	if sfx_list is Array:
		for item_var: Variant in (sfx_list as Array):
			if item_var is Dictionary:
				var item: Dictionary = item_var as Dictionary
				var entry := ManifestEntry.new()
				entry.audio_id = StringName(str(item.get("audio_id", "")))
				entry.is_bgm = false
				entry.asset_path = "res://%s" % str(item.get("asset_path", ""))
				entry.bus_id = StringName(str(item.get("bus_id", "sfx")))
				entry.volume_db = float(item.get("volume_db", 0.0))
				entry.pitch_min = float(item.get("pitch_min", 1.0))
				entry.pitch_max = float(item.get("pitch_max", 1.0))
				entry.priority = int(item.get("priority", 50))
				entry.max_instances = maxi(1, int(item.get("max_instances", 2)))
				entry.repeat_guard_ms = maxi(0, int(item.get("repeat_guard_ms", 0)))
				entry.loop = bool(item.get("loop", false))
				if entry.audio_id != &"" and not _entry_by_id.has(entry.audio_id):
					_entries.append(entry)
					_entry_by_id[entry.audio_id] = entry


func _init_bgm_lanes() -> void:
	_bgm_lanes.clear()
	for i: int in range(2):
		var lane := BgmLane.new()
		var player := AudioStreamPlayer.new()
		player.name = "BgmLane_%d" % i
		player.bus = _safe_bus_name(&"music")
		player.max_polyphony = 1
		player.volume_db = _linear_to_db(MIN_LINEAR_GAIN)
		add_child(player)
		lane.player = player
		_bgm_lanes.append(lane)


func _init_voice_pool() -> void:
	_voices.clear()
	for i: int in range(TOTAL_VOICE_SLOTS):
		var voice := PlaybackVoice.new()
		voice.slot_index = i
		if i < AMBIENCE_SLOT_START:
			voice.group_id = &"cinematic"
		elif i < SFX_SLOT_START:
			voice.group_id = &"ambience"
		else:
			voice.group_id = &"sfx"

		var player := AudioStreamPlayer.new()
		player.name = "VoiceSlot_%02d" % i
		player.max_polyphony = 1
		player.bus = _safe_bus_name(voice.group_id)
		add_child(player)
		voice.player = player
		_voices.append(voice)


func _load_entry_stream(entry: ManifestEntry) -> AudioStream:
	if _stream_cache.has(entry.audio_id):
		return _stream_cache[entry.audio_id] as AudioStream
	if not ResourceLoader.exists(entry.asset_path):
		_report_unavailable(entry.audio_id, &"missing_asset")
		return null
	var res: Resource = load(entry.asset_path)
	if not (res is AudioStream):
		_report_unavailable(entry.audio_id, &"invalid_asset_type")
		return null

	var stream: AudioStream = (res as AudioStream).duplicate() as AudioStream
	if stream == null:
		stream = res as AudioStream

	if stream is AudioStreamOggVorbis:
		var ogg: AudioStreamOggVorbis = stream as AudioStreamOggVorbis
		ogg.loop = entry.loop
		ogg.loop_offset = entry.loop_start_sec
	elif stream is AudioStreamMP3:
		var mp3: AudioStreamMP3 = stream as AudioStreamMP3
		mp3.loop = entry.loop
		mp3.loop_offset = entry.loop_start_sec
	elif stream is AudioStreamWAV:
		var wav: AudioStreamWAV = stream as AudioStreamWAV
		if entry.loop:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			@warning_ignore("integer_division")
			wav.loop_end = int(wav.data.size() / 2)
		else:
			wav.loop_mode = AudioStreamWAV.LOOP_DISABLED

	_stream_cache[entry.audio_id] = stream
	return stream


func _report_unavailable(cue_id: StringName, reason_id: StringName) -> void:
	var key: String = "%s|%s" % [String(cue_id), String(reason_id)]
	if _unavailable_logged.has(key):
		return
	_unavailable_logged[key] = true
	push_warning("AudioManager unavailable cue='%s' reason='%s'" % [String(cue_id), String(reason_id)])
	audio_asset_unavailable.emit(cue_id, reason_id)


func _safe_bus_name(bus_id: StringName) -> StringName:
	return bus_id if AudioServer.get_bus_index(bus_id) >= 0 else &"Master"


func _is_finite_float(v: float) -> bool:
	return not is_nan(v) and not is_inf(v)


func _linear_to_db(gain: float) -> float:
	var g: float = maxf(gain, MIN_LINEAR_GAIN)
	return 20.0 * (log(g) / log(10.0))


func _db_to_linear(db: float) -> float:
	return pow(10.0, db / 20.0)
