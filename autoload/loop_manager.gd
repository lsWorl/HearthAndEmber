extends Node

signal death_recorded(loop_index: int, death_count: int)
signal loop_reset(previous_loop_index: int, loop_index: int)
signal truth_flags_changed(truth_flags: Dictionary)

const ACT1_DAY_COUNT: int = 7

var _loop_index: int = 1
var _death_count: int = 0
var _rewind_pending: bool = false
var _truth_flags: Dictionary = {
	"knows_time_loop": false,
	"knows_curse_truth": false,
	"knows_bloodline": false,
}

var loop_index: int:
	get:
		return _loop_index

var loop_count: int:
	get:
		return _loop_index

var day_index: int:
	get:
		return GameState.day_index

var death_count: int:
	get:
		return _death_count

var rewind_pending: bool:
	get:
		return _rewind_pending

var truth_flags: Dictionary:
	get:
		return _truth_flags.duplicate(true)


func complete_rewind(expected_scene_epoch: int) -> Dictionary:
	if expected_scene_epoch != GameState.scene_epoch:
		return {"ok": false, "error_code": "stale_scene"}
	if not GameState.map_ready:
		return {"ok": false, "error_code": "stale_scene"}
	if _loop_index != 1:
		return {"ok": false, "error_code": "already_done"}
	if GameState.stage_id != "noah_awakening" or not _rewind_pending:
		return {"ok": false, "error_code": "invalid_stage"}
	if GameState.story_elapsed_sec < 1.50:
		return {"ok": false, "error_code": "invalid_stage"}

	# Atomic cross-singleton transaction: validate -> write all -> emit in contract order
	var previous_loop: int = _loop_index
	var previous_stage: String = GameState.stage_id

	var wm_events: Array[Dictionary] = []
	var clue_ev: Dictionary = WorldMemory._write_clue("clue_first_rewind", previous_loop)
	if not clue_ev.is_empty():
		wm_events.append(clue_ev)
	WorldMemory._reset_for_loop_rewind()

	_loop_index = 2
	_rewind_pending = false
	var truth_changed: bool = false
	if not bool(_truth_flags["knows_time_loop"]):
		_truth_flags["knows_time_loop"] = true
		truth_changed = true

	AIService._cancel_active_request_internal("stale_context")
	var req_info: Dictionary = GameState._apply_loop_rewind_reset()

	# Strict signal order per ARCHITECTURE_CONTRACT §4:
	# 1. WorldMemory signals
	WorldMemory._emit_pending_events(wm_events)
	# 2. LoopManager loop_reset
	loop_reset.emit(previous_loop, _loop_index)
	# 3. truth_flags_changed (LoopManager then GameState)
	if truth_changed:
		var flags_copy: Dictionary = _truth_flags.duplicate(true)
		truth_flags_changed.emit(flags_copy)
		GameState._emit_truth_flags_changed(flags_copy)
	# 4. GameState stage_changed & state_changed
	GameState._emit_stage_and_state(previous_stage)
	# 5. GameState map_requested
	GameState._emit_map_requested(
		str(req_info["map_id"]),
		str(req_info["spawn_id"]),
		int(req_info["scene_epoch"])
	)

	return {"ok": true, "error_code": ""}


func _reset_for_new_game() -> void:
	_loop_index = 1
	_death_count = 0
	_rewind_pending = false
	_truth_flags = {
		"knows_time_loop": false,
		"knows_curse_truth": false,
		"knows_bloodline": false,
	}


func _write_first_death() -> Dictionary:
	_death_count += 1
	_rewind_pending = true
	return {"loop_index": _loop_index, "death_count": _death_count}


func _emit_death_recorded(loop_idx: int, deaths: int) -> void:
	death_recorded.emit(loop_idx, deaths)


func _apply_truth_flag_for_test_fixture(flag_name: String, enabled: bool) -> bool:
	# Internal-only test fixture helper (not exposed as a gameplay action or public setter).
	if not _truth_flags.has(flag_name):
		return false
	if bool(_truth_flags[flag_name]) == enabled:
		return false
	_truth_flags[flag_name] = enabled
	var flags_copy: Dictionary = _truth_flags.duplicate(true)
	truth_flags_changed.emit(flags_copy)
	GameState._emit_truth_flags_changed(flags_copy)
	return true
