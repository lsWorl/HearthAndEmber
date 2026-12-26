class_name PlaytestLogger
extends Node

## 在 start_new_game() 前添加此节点。阶段、锻造会话、承伤、死亡和 AI 无需额外信号。
## 根场景：add_child(preload("res://scripts/telemetry/PlaytestLogger.gd").new())
## 锻造派发后：get_tree().call_group("playtest_logger", "record_forge_strike", elapsed_before, hits_before, hits_after, accepted)
## 攻击／闪避启动处：get_tree().call_group("playtest_logger", "record_combat_action", &"swing")  # 闪避用 &"dodge"
## 物件调查通过守卫后：get_tree().call_group("playtest_logger", "record_inspect", canonical_inspectable_id)

const DIR := "user://playtest_logs"
const STORY := "res://data/story_beats_v2.json"
const WEAPONS := "res://data/weapons.json"
const FORGE_PRECISION_SEC := 0.08
const INSPECT_STAGE_IDS := ["erin_forge", "erin_sell", "erin_close", "noah_martha", "noah_hearth"]

@export var enabled: bool = true
@export_dir var output_directory: String = DIR

var _file: FileAccess
var _session_id: String = ""
var _event_sequence: int = 0
var _start_usec: int = 0
var _last_usec: int = 0
var _active_sec: float = 0.0
var _focused: bool = true
var _finished: bool = false
var _stage: String = ""
var _beat: String = ""
var _beat_index: Dictionary = {}
var _planning_sec: float = -1.0
var _stage_loop: int = 1
var _stage_active: float = 0.0
var _stage_wall: float = 0.0
var _completion_seen: bool = false
var _last_hp: int = -1
var _inspect_ids: Dictionary = {}
var _exposure_keys: Dictionary = {}
var _forge_start: float = -1.0
var _forge_mode: String = ""
var _forge_loop: int = 1
var _forge_counts: Dictionary = {}
var _forge_centers: Array[float] = [1.0, 2.2, 3.4]
var _forge_half_window: float = 0.25
var _pending_ai: Dictionary = {}


func _ready() -> void:
	if not enabled:
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_tables()
	var error: Error = DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_directory))
	if error != OK and error != ERR_ALREADY_EXISTS:
		push_warning("Playtest logger could not create its output directory.")
		set_process(false)
		return
	var timestamp: String = Time.get_datetime_string_from_system(true).replace(":", "-")
	_session_id = "%s_%s" % [timestamp, Crypto.new().generate_random_bytes(8).hex_encode()]
	_file = FileAccess.open(output_directory.path_join("session_%s.jsonl" % _session_id), FileAccess.WRITE)
	if _file == null:
		push_warning("Playtest logger could not open its session file.")
		set_process(false)
		return
	_start_usec = Time.get_ticks_usec()
	_last_usec = _start_usec
	_focused = get_window().has_focus() or DisplayServer.get_name() == "headless"
	_last_hp = GameState.noah_hp
	add_to_group("playtest_logger")
	GameState.stage_changed.connect(_on_stage_changed)
	GameState.state_changed.connect(_on_state_changed)
	LoopManager.death_recorded.connect(_on_death)
	AIService.turn_requested.connect(_on_ai_requested)
	AIService.turn_resolved.connect(_on_ai_resolved)
	AIService.turn_cancelled.connect(_on_ai_cancelled)
	_write("session_start", {"inspectable_count": _inspect_ids.size(), "active_clock_id": "focused_unpaused_monotonic"})
	if not GameState.stage_id.is_empty():
		_on_stage_changed("", GameState.stage_id)
		_on_state_changed(0)


func _process(_delta: float) -> void:
	_sample_clock()


func _notification(what: int) -> void:
	if _file == null:
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_sample_clock()
		_focused = what == NOTIFICATION_APPLICATION_FOCUS_IN
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		finish_session()


func _exit_tree() -> void:
	finish_session()


func finish_session() -> void:
	if _file == null or _finished:
		return
	_sample_clock()
	_close_stage("session_end")
	_close_forge(false)
	for id: Variant in _pending_ai.keys():
		_end_ai(int(id), "cancelled", "session_end")
	_write("session_end", {"completed": _completion_seen})
	_finished = true
	_file.close()
	_file = null


func record_forge_strike(elapsed_sec: float, hits_before: int, hits_after: int, accepted: bool) -> void:
	if _file == null or not accepted or _forge_start < 0.0 or not is_finite(elapsed_sec) or elapsed_sec < 0.0:
		return
	var distance: float = INF
	var inside: bool = false
	for center: float in _forge_centers:
		if elapsed_sec >= center - _forge_half_window and elapsed_sec < center + _forge_half_window:
			inside = true
			distance = absf(elapsed_sec - center)
			break
	if inside and hits_after <= hits_before:
		return
	var outcome: String = "miss"
	if hits_after > hits_before:
		outcome = "precision" if distance <= FORGE_PRECISION_SEC else "normal"
	_forge_counts[outcome] = int(_forge_counts.get(outcome, 0)) + 1
	_write("forge_strike", {"outcome_id": outcome, "forge_elapsed_sec": elapsed_sec, "hit_count_after": hits_after})


func record_combat_action(action_id: StringName) -> void:
	if _file == null or GameState.stage_id != "noah_patrol" or GameState.map_id != "graywood" or not GameState.map_ready:
		return
	if action_id == &"swing" or action_id == &"dodge":
		_write("combat_action", {"action_id": str(action_id)})


func record_inspect(inspectable_id: String) -> void:
	if _file == null or not _inspect_ids.has(inspectable_id) or not _inspect_window_open():
		return
	_write("inspect_triggered", {"inspectable_id": inspectable_id, "protagonist_id": GameState.protagonist_id})


func _on_stage_changed(_previous: String, stage_id: String) -> void:
	_sample_clock()
	_close_stage("stage_changed")
	_stage = stage_id
	_stage_loop = LoopManager.loop_index
	var beat: Dictionary = _beat_index.get("%s:%s" % [_stage_loop, stage_id], {}) as Dictionary
	_beat = str(beat.get("beat_id", ""))
	_planning_sec = float(beat.get("planning_budget_sec", -1.0))
	_stage_active = _active_sec
	_stage_wall = _wall_sec()
	_completion_seen = _completion_seen or stage_id == "mvp_complete"
	if not _stage.is_empty():
		_write("stage_start", {"stage_id": _stage, "beat_id": _beat, "loop_index": _stage_loop, "planning_budget_sec": _planning_sec})


func _close_stage(reason: String) -> void:
	if _stage.is_empty():
		return
	_write("stage_duration", {
		"stage_id": _stage, "beat_id": _beat, "loop_index": _stage_loop, "planning_budget_sec": _planning_sec,
		"duration_sec": maxf(0.0, _active_sec - _stage_active), "wall_duration_sec": maxf(0.0, _wall_sec() - _stage_wall), "close_reason_id": reason,
	})


func _on_state_changed(_revision: int) -> void:
	_sample_clock()
	var forge: Dictionary = GameState.forge_state
	if _forge_start < 0.0 and not forge.is_empty():
		_forge_start = _active_sec
		_forge_loop = LoopManager.loop_index
		_forge_mode = str(forge.get("forge_mode", ""))
		_forge_counts = {"precision": 0, "normal": 0, "miss": 0}
		_write("forge_start", {"forge_mode": _forge_mode, "loop_index": _forge_loop})
	elif _forge_start >= 0.0 and forge.is_empty():
		_close_forge(GameState.stage_id == "erin_sell")
	var hp: int = GameState.noah_hp
	if _last_hp >= 0 and hp > 0 and hp < _last_hp and GameState.map_id == "graywood" and GameState.stage_id == "noah_patrol":
		_write("combat_action", {"action_id": "received_hit", "hp_before": _last_hp, "hp_after": hp})
	_last_hp = hp
	if _inspect_window_open():
		var key: String = "%s:%s" % [LoopManager.loop_index, GameState.protagonist_id]
		if not _exposure_keys.has(key):
			_exposure_keys[key] = true
			for inspectable_id: Variant in _inspect_ids:
				_write("inspect_opportunity", {"inspectable_id": str(inspectable_id), "protagonist_id": GameState.protagonist_id})


func _inspect_window_open() -> bool:
	return GameState.map_ready and GameState.map_id == "hearth_shop" and GameState.stage_id in INSPECT_STAGE_IDS


func _close_forge(completed: bool) -> void:
	if _forge_start < 0.0:
		return
	_write("forge_duration", {
		"forge_mode": _forge_mode, "loop_index": _forge_loop, "completed": completed,
		"duration_sec": maxf(0.0, _active_sec - _forge_start), "outcome_counts": _forge_counts,
		"strike_events_observed": not _forge_counts.is_empty() and int(_forge_counts.get("precision", 0)) + int(_forge_counts.get("normal", 0)) + int(_forge_counts.get("miss", 0)) > 0,
		"sword_quality": GameState.sword_quality if completed else -1,
	})
	_forge_start = -1.0


func _on_death(loop_index: int, death_count: int) -> void:
	_write("combat_action", {"action_id": "received_hit", "hp_after": 0, "lethal": true, "loop_index": loop_index})
	_write("death", {"death_count": death_count, "loop_index": loop_index, "map_id": GameState.map_id})


func _on_ai_requested(request_id: int, npc_id: String, choice_id: String) -> void:
	if npc_id != "martha" or _pending_ai.has(request_id):
		return
	_pending_ai[request_id] = Time.get_ticks_usec()
	_write("ai_turn_requested", {"request_id": request_id, "npc_id": npc_id, "choice_id": choice_id})


func _on_ai_resolved(request_id: int, _npc_id: String, _response: Dictionary, source_id: String, reason_code: String) -> void:
	_end_ai(request_id, source_id, reason_code)


func _on_ai_cancelled(request_id: int, reason_code: String) -> void:
	_end_ai(request_id, "cancelled", reason_code)


func _end_ai(request_id: int, source_id: String, reason_code: String) -> void:
	if not _pending_ai.has(request_id):
		return
	var started_usec: int = int(_pending_ai[request_id])
	_pending_ai.erase(request_id)
	_write("ai_turn_ended", {
		"request_id": request_id, "source_id": source_id, "reason_code": reason_code,
		"fallback_used": source_id == "local", "duration_ms": float(Time.get_ticks_usec() - started_usec) / 1000.0,
	})


func _sample_clock() -> void:
	if _file == null:
		return
	var now_usec: int = Time.get_ticks_usec()
	if _focused and not get_tree().paused and not _stage.is_empty():
		_active_sec += float(now_usec - _last_usec) / 1000000.0
	_last_usec = now_usec


func _wall_sec() -> float:
	return float(Time.get_ticks_usec() - _start_usec) / 1000000.0


func _write(event_id: String, payload: Dictionary) -> void:
	if _file == null or _finished:
		return
	_sample_clock()
	_event_sequence += 1
	var event: Dictionary = {"schema_version": 1, "session_id": _session_id, "event_id": event_id, "event_sequence": _event_sequence,
		"elapsed_sec": _wall_sec(), "active_elapsed_sec": _active_sec, "stage_id": _stage,
		"beat_id": _beat, "loop_index": _stage_loop}
	event.merge(payload, true)
	_file.store_line(JSON.stringify(event))
	_file.flush()


func _load_tables() -> void:
	var story: Dictionary = _read_json(STORY)
	for entry: Variant in story.get("beats", []) as Array:
		if entry is Dictionary:
			var beat: Dictionary = entry as Dictionary
			_beat_index["%s:%s" % [int(beat.get("loop_index", 0)), str(beat.get("stage_id", ""))]] = beat
	for entry: Variant in story.get("inspectables", []) as Array:
		if entry is Dictionary:
			var item: Dictionary = entry as Dictionary
			var inspectable_id: String = str(item.get("inspectable_id", ""))
			if not inspectable_id.is_empty():
				_inspect_ids[inspectable_id] = true
	var order: Dictionary = _read_json(WEAPONS).get("mvp_forge_order", {}) as Dictionary
	var centers: Array = order.get("strike_centers_sec", []) as Array
	if not centers.is_empty():
		_forge_centers.clear()
		for value: Variant in centers:
			_forge_centers.append(float(value))
	_forge_half_window = float(order.get("strike_half_window_sec", 0.25))


func _read_json(path: String) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data as Dictionary if data is Dictionary else {}
