extends Node

signal state_changed(revision: int)
signal stage_changed(previous_stage_id: String, stage_id: String)
signal truth_flags_changed(truth_flags: Dictionary)
signal map_requested(map_id: String, spawn_id: String, scene_epoch: int)

const VALID_ACTIONS: Array[String] = [
	"start_forge",
	"forge_strike",
	"sell_sword",
	"close_shop",
	"talk_barton",
	"use_exit",
	"hit_basic",
	"take_basic_hit",
	"harvest",
	"enter_elite",
	"talk_toby",
	"finish_meeting",
	"confirm_ai_line",
	"start_hearth_rest",
]

const VALID_REST_CHOICES: Array[String] = [
	"warm_by_fire",
	"drink_tea",
	"listen_to_hammering",
]

const CLOSE_SHOP_HOLD_SEC: float = 0.75
const ELITE_STRIKE_SEC: float = 1.20
const AWAKENING_REWIND_SEC: float = 1.50
const MEETING_MIN_CONFIRM_SEC: float = 2.00
const HEARTH_REST_DURATION_SEC: float = 3.00
const ISOLATION_STEP_SEC: float = 20.0
const ACT1_PATH: String = "res://data/act1_calendar_and_beats.json"
const ACT1_PERIODS: Array[String] = ["morning", "dusk", "night"]

var _act1_data: Dictionary = {}
var _act1_index: int = -1
var _act1_noah_gold: int = 0
var _act1_finished: bool = false
var _act1_claim_pending: bool = false
var act1_active: bool:
	get: return _act1_index >= 0
var act1_finished: bool:
	get: return _act1_finished

var _content_bundle: Dictionary = {}
var _data_validation_report: Dictionary = {}
var _started: bool = false

var _revision: int = 0
var _stage_id: String = ""
var _protagonist_id: String = ""
var _map_id: String = ""
var _spawn_id: String = ""
var _scene_epoch: int = 0
var _map_ready: bool = false

var _day_index: int = 1
var _time_of_day: String = "morning"
var _weather_id: String = "clear"
var _curse_erosion: int = 12
var _curse_erosion_floor: int = 12
var _forced_forge_count: int = 0
var _loop_fatigue: int = 0
var _isolation_remainder_sec: float = 0.0

var _shop_gold: int = 10
var _shop_materials: Dictionary = {"iron_ore": 3}
var _noah_materials: Dictionary = {"iron_ore": 0, "mist_herb": 0}
var _sword_owner_id: String = "none"
var _sword_quality: int = -1
var _noah_hp: int = 30
var _basic_enemy_hp: int = 30
var _harvested_ids: Array[String] = []

var _forge_state: Dictionary = {}
var _rest_choice_id: String = ""
var _rest_elapsed_sec: float = 0.0
var _story_elapsed_sec: float = 0.0
var _last_ai_turn: Dictionary = {}
var _closing_shop_pending: bool = false

# Read-only properties per ARCHITECTURE_CONTRACT §3.1
var revision: int:
	get: return _revision
var stage_id: String:
	get: return _stage_id
var protagonist_id: String:
	get: return _protagonist_id
var map_id: String:
	get: return _map_id
var spawn_id: String:
	get: return _spawn_id
var scene_epoch: int:
	get: return _scene_epoch
var map_ready: bool:
	get: return _map_ready

var day_index: int:
	get: return _day_index
var time_of_day: String:
	get: return _time_of_day
var weather_id: String:
	get: return _weather_id
var curse_erosion: int:
	get: return _curse_erosion
var curse_erosion_floor: int:
	get: return _curse_erosion_floor
var forced_forge_count: int:
	get: return _forced_forge_count
var loop_fatigue: int:
	get: return _loop_fatigue
var isolation_remainder_sec: float:
	get: return _isolation_remainder_sec

var truth_flags: Dictionary:
	get: return LoopManager.truth_flags
var loop_count: int:
	get: return LoopManager.loop_count

var shop_gold: int:
	get: return _shop_gold
var shop_materials: Dictionary:
	get: return _shop_materials.duplicate(true)
var noah_materials: Dictionary:
	get: return _noah_materials.duplicate(true)
var sword_owner_id: String:
	get: return _sword_owner_id
var sword_quality: int:
	get: return _sword_quality
var noah_hp: int:
	get: return _noah_hp
var basic_enemy_hp: int:
	get: return _basic_enemy_hp
var harvested_ids: Array[String]:
	get:
		var copy: Array[String] = []
		copy.assign(_harvested_ids)
		return copy

var forge_state: Dictionary:
	get: return _forge_state.duplicate(true)
var rest_choice_id: String:
	get: return _rest_choice_id
var story_elapsed_sec: float:
	get: return _story_elapsed_sec
var last_ai_turn: Dictionary:
	get: return _last_ai_turn.duplicate(true)

var is_closing_shop: bool:
	get: return _closing_shop_pending

var data_validation_report: Dictionary:
	get: return _data_validation_report.duplicate(true)


func _ready() -> void:
	reload_content_data()
	call_deferred("_bootstrap_telemetry_bridge")


func _bootstrap_telemetry_bridge() -> void:
	if get_tree() == null:
		return
	if not get_tree().get_nodes_in_group("telemetry_bridge").is_empty():
		return
	if not get_tree().get_nodes_in_group("playtest_logger").is_empty():
		return
	var bridge_script: Script = load("res://autoloads/TelemetryBridge.gd") as Script
	if bridge_script != null:
		var bridge: Node = bridge_script.new() as Node
		bridge.name = "TelemetryBridge"
		add_child(bridge)


func reload_content_data() -> Dictionary:
	var result: Dictionary = ContentDataLoader.load_all()
	_data_validation_report = result.duplicate(true)
	if result.has("data") and result["data"] is Dictionary:
		_content_bundle = result["data"] as Dictionary
	if not bool(result.get("ok", false)):
		push_error("GameState JSON validation failed: %s" % [result.get("errors", [])])
	return _data_validation_report.duplicate(true)


func get_content_bundle() -> Dictionary:
	return _content_bundle.duplicate(true)


func start_new_game(use_act1: bool = false) -> Dictionary:
	if _started:
		return {"ok": false, "error_code": "already_done"}
	if use_act1 and not _load_act1():
		return {"ok": false, "error_code": "invalid_act1_calendar"}

	_started = true
	WorldMemory._reset_for_new_game()
	LoopManager._reset_for_new_game()
	AIService._cancel_active_request_internal("stale_context")

	var previous_stage: String = _stage_id
	_init_loop_1_state()
	if use_act1:
		_act1_noah_gold = int((_act1_data["economy"] as Dictionary)["noah_start_gold"])
		_set_act1_index(0)
	_scene_epoch = 1
	_map_ready = false
	_revision += 1

	stage_changed.emit(previous_stage, _stage_id)
	state_changed.emit(_revision)
	map_requested.emit(_map_id, _spawn_id, _scene_epoch)
	return {"ok": true, "error_code": ""}


func _load_act1() -> bool:
	if not FileAccess.file_exists(ACT1_PATH):
		return false
	var decoded: Variant = JSON.parse_string(FileAccess.get_file_as_string(ACT1_PATH))
	if not decoded is Dictionary:
		return false
	var content: Dictionary = decoded as Dictionary
	if not content.get("calendar") is Array or not content.get("beats") is Array:
		return false
	var calendar: Array = content.get("calendar", []) as Array
	var beats: Array = content.get("beats", []) as Array
	if calendar.size() != LoopManager.ACT1_DAY_COUNT or beats.size() < 4 or not content.has_all(["boss", "economy", "transitions"]):
		return false
	for index: int in range(calendar.size()):
		var day: Dictionary = calendar[index] as Dictionary
		if int(day.get("day_index", 0)) != index + 1:
			return false
		var periods: Dictionary = day.get("periods", {}) as Dictionary
		for period: String in ACT1_PERIODS:
			var profile: Dictionary = periods.get(period, {}) as Dictionary
			if not profile.has("weather_id") or not profile.has("environment_id"):
				return false
	var last_day: int = 0
	var last_period: int = -1
	var seen: Dictionary = {}
	for index: int in range(beats.size()):
		var beat: Dictionary = beats[index] as Dictionary
		var day_index_value: int = int(beat.get("day_index", 0))
		var beat_id: String = str(beat.get("beat_id", ""))
		if day_index_value < 1 or day_index_value > LoopManager.ACT1_DAY_COUNT or beat_id.is_empty() or seen.has(beat_id):
			return false
		var period_index: int = ACT1_PERIODS.find(str(beat.get("time_of_day", "")))
		if period_index < 0:
			return false
		if index == beats.size() - 1:
			if day_index_value != 1 or str(beat.get("stage_id")) != "act1_epilogue" or last_day != LoopManager.ACT1_DAY_COUNT:
				return false
		elif day_index_value < last_day or day_index_value > last_day + 1:
			return false
		elif day_index_value == last_day and period_index < last_period:
			return false
		if int(beat.get("loop_index", 0)) != (2 if index == beats.size() - 1 else 1):
			return false
		var role: String = str(beat.get("protagonist_id", ""))
		var maps: Array = ["hearth_shop", "town_street"] if role == "erin" else ["hunter_camp", "graywood"]
		if role not in ["erin", "noah"] or str(beat.get("map_id", "")) not in maps:
			return false
		seen[beat_id] = true
		last_day = day_index_value
		last_period = period_index
	if str(beats[-3].get("stage_id", "")) != "act1_sacrifice" or str(beats[-2].get("stage_id", "")) != "noah_awakening":
		return false
	_act1_data = content
	return true


func get_act1_beat() -> Dictionary:
	if not act1_active:
		return {}
	return (_act1_data["beats"][_act1_index] as Dictionary).duplicate(true)


func get_act1_config(section: String) -> Variant:
	var value: Variant = _act1_data.get(section, {})
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	return value


func get_calendar_profile() -> Dictionary:
	if not act1_active:
		return {}
	var profile: Dictionary = _act1_data["calendar"][_day_index - 1]["periods"][_time_of_day]
	return profile.duplicate(true)


func get_act1_ore_price() -> int:
	return WorldMemory.get_trade_route_unit_price(_act1_economy("ore_price_before_clear"), _act1_economy("ore_price_after_clear"))


func _act1_economy(key: String) -> int:
	return int((_act1_data["economy"] as Dictionary)[key])


func _set_act1_index(index: int) -> void:
	_act1_index = index
	var beat: Dictionary = get_act1_beat()
	_stage_id = str(beat["stage_id"])
	_protagonist_id = str(beat["protagonist_id"])
	_map_id = str(beat["map_id"])
	_spawn_id = str(beat["spawn_id"])
	_day_index = int(beat["day_index"])
	_time_of_day = str(beat["time_of_day"])
	_weather_id = str(get_calendar_profile()["weather_id"])
	_story_elapsed_sec = 0.0
	_recompute_curse_erosion()
	if _stage_id == "act1_boss":
		_noah_hp = 30


func _advance_act1() -> void:
	var previous_stage: String = _stage_id
	var previous_map: String = _map_id
	var previous_actor: String = _protagonist_id
	var previous_day: int = _day_index
	var previous_period: String = _time_of_day
	_set_act1_index(_act1_index + 1)
	var needs_mount: bool = (
		previous_map != _map_id or previous_actor != _protagonist_id
		or previous_day != _day_index or previous_period != _time_of_day
	)
	if needs_mount:
		_scene_epoch += 1
		_map_ready = false
	_revision += 1
	_emit_stage_and_state(previous_stage)
	if needs_mount:
		_emit_map_requested(_map_id, _spawn_id, _scene_epoch)


func can_complete_act1_beat(interact_id: String, expected_epoch: int) -> bool:
	return act1_active and not _act1_finished and not _act1_claim_pending and _map_ready and _scene_epoch == expected_epoch and not interact_id.is_empty() and str(get_act1_beat()["trigger_id"]) == interact_id and (
		_stage_id != "act1_clear_route" or _basic_enemy_hp == 0
	)


func complete_act1_beat(interact_id: String, expected_epoch: int) -> bool:
	if not can_complete_act1_beat(interact_id, expected_epoch) or _stage_id == "erin_forge":
		return false
	if _stage_id == "erin_sell":
		return bool(_handle_sell_sword().get("ok", false))
	var events: Array[Dictionary] = []
	var event_tag: String = ""
	match _stage_id:
		"act1_sword_delivery":
			var price: int = _act1_economy("camp_sword_price")
			if _sword_owner_id != "barton" or _act1_noah_gold < price:
				return false
			_act1_noah_gold -= price
			_sword_owner_id = "noah"
			event_tag = "sword_delivered_to_noah"
		"act1_rain_aid_push":
			event_tag = "south_gate_cart_freed"
		"act1_clear_route":
			event_tag = str(get_act1_beat()["on_complete_world_event"])
		"act1_restock":
			var count: int = _act1_economy("restock_ore_count")
			var cost: int = count * get_act1_ore_price()
			if _shop_gold < cost or not WorldMemory.has_world_event("trade_route_cleared"):
				return false
			_shop_gold -= cost
			_shop_materials["iron_ore"] = int(_shop_materials.get("iron_ore", 0)) + count
			event_tag = "discounted_ore_bought"
		"act1_repairs", "act1_ramparts":
			var ore: int = int(_shop_materials.get("iron_ore", 0))
			if ore < 1:
				return false
			_shop_materials["iron_ore"] = ore - 1
			event_tag = "axle_repaired" if _stage_id == "act1_repairs" else "latch_reinforced"
		"act1_ruin":
			event_tag = "shelter_passage_found"
		"act1_sanctuary":
			event_tag = "shelter_passage_checked"
		"act1_epilogue":
			_act1_finished = true
			_revision += 1
			state_changed.emit(_revision)
			return true
	if not event_tag.is_empty():
		_append_non_empty(events, WorldMemory._write_world_event(event_tag, LoopManager.loop_index))
	_act1_claim_pending = true
	_advance_act1()
	_act1_claim_pending = false
	WorldMemory._emit_pending_events(events)
	return true


func begin_act1_sacrifice(expected_epoch: int) -> void:
	if act1_active and _map_ready and _stage_id == "act1_boss" and _scene_epoch == expected_epoch:
		_advance_act1()


func apply_act1_boss_hit(damage: int, expected_epoch: int) -> bool:
	if not act1_active or not _map_ready or _stage_id != "act1_boss" or expected_epoch != _scene_epoch or damage <= 0:
		return false
	if damage >= _noah_hp:
		_noah_hp = 30
		_spawn_id = str((_act1_data["boss"] as Dictionary)["retry_spawn_id"])
		_scene_epoch += 1
		_map_ready = false
		_revision += 1
		state_changed.emit(_revision)
		_emit_map_requested(_map_id, _spawn_id, _scene_epoch)
		return true
	_noah_hp -= damage
	_revision += 1
	state_changed.emit(_revision)
	return true


func get_snapshot() -> Dictionary:
	return {
		"revision": _revision,
		"stage_id": _stage_id,
		"protagonist_id": _protagonist_id,
		"map_id": _map_id,
		"spawn_id": _spawn_id,
		"scene_epoch": _scene_epoch,
		"map_ready": _map_ready,
		"day_index": _day_index,
		"time_of_day": _time_of_day,
		"weather_id": _weather_id,
		"curse_erosion": _curse_erosion,
		"curse_erosion_floor": _curse_erosion_floor,
		"forced_forge_count": _forced_forge_count,
		"loop_fatigue": _loop_fatigue,
		"isolation_remainder_sec": _isolation_remainder_sec,
		"truth_flags": LoopManager.truth_flags,
		"loop_count": LoopManager.loop_count,
		"shop_gold": _shop_gold,
		"shop_materials": _shop_materials.duplicate(true),
		"noah_materials": _noah_materials.duplicate(true),
		"sword_owner_id": _sword_owner_id,
		"sword_quality": _sword_quality,
		"noah_hp": _noah_hp,
		"basic_enemy_hp": _basic_enemy_hp,
		"harvested_ids": _harvested_ids.duplicate(),
		"forge_state": _forge_state.duplicate(true),
		"rest_choice_id": _rest_choice_id,
		"story_elapsed_sec": _story_elapsed_sec,
		"last_ai_turn": _last_ai_turn.duplicate(true),
	}


func get_display_metrics() -> Dictionary:
	if not _map_ready or _stage_id.is_empty() or _stage_id == "noah_awakening":
		return {}

	var flags: Dictionary = LoopManager.truth_flags
	var knows_loop: bool = bool(flags.get("knows_time_loop", false))
	var knows_curse: bool = bool(flags.get("knows_curse_truth", false))
	var metrics_cfg: Dictionary = _get_mvp_content_section("display_metrics")

	var result: Dictionary = {}

	# day_index: visible in all perspectives
	var day_cfg: Dictionary = metrics_cfg.get("day_index", {}) as Dictionary
	result["day_index"] = {
		"label": str(day_cfg.get("label", "Day")),
		"value": _day_index,
		"style_id": str(day_cfg.get("style_id", "plain")),
	}

	# loop_count: strictly hidden when knows_time_loop == false
	if knows_loop:
		var loop_cfg: Dictionary = metrics_cfg.get("loop_count", {}) as Dictionary
		result["loop_count"] = {
			"label": str(loop_cfg.get("unlocked_label", "周目")),
			"value": LoopManager.loop_count,
			"style_id": str(loop_cfg.get("style_id", "plain")),
		}

	if _protagonist_id == "erin":
		var curse_cfg: Dictionary = metrics_cfg.get("curse_erosion", {}) as Dictionary
		result["curse_erosion"] = {
			"label": str(curse_cfg.get("unlocked_label", "余烬侵蚀")) if knows_curse else str(curse_cfg.get("locked_label", "炉火疲惫")),
			"value": _curse_erosion,
			"floor_value": _curse_erosion_floor,
			"style_id": str(curse_cfg.get("unlocked_style_id", "ember_erosion")) if knows_curse else str(curse_cfg.get("locked_style_id", "warm_stamina")),
		}
		var gold_cfg: Dictionary = metrics_cfg.get("shop_gold", {}) as Dictionary
		result["shop_gold"] = {
			"label": str(gold_cfg.get("label", "金币")),
			"value": _shop_gold,
			"style_id": str(gold_cfg.get("style_id", "plain")),
		}
		var mat_cfg: Dictionary = metrics_cfg.get("shop_materials", {}) as Dictionary
		result["shop_materials"] = {
			"label": str(mat_cfg.get("label", "素材")),
			"value": _shop_materials.duplicate(true),
			"style_id": str(mat_cfg.get("style_id", "plain")),
		}
	elif _protagonist_id == "noah":
		var fatigue_cfg: Dictionary = metrics_cfg.get("loop_fatigue", {}) as Dictionary
		result["loop_fatigue"] = {
			"label": str(fatigue_cfg.get("unlocked_label", "时间剥离感")) if knows_loop else str(fatigue_cfg.get("locked_label", "疲惫")),
			"value": _loop_fatigue,
			"style_id": str(fatigue_cfg.get("unlocked_style_id", "plain")) if knows_loop else str(fatigue_cfg.get("locked_style_id", "plain")),
		}
		var nmat_cfg: Dictionary = metrics_cfg.get("noah_materials", {}) as Dictionary
		result["noah_materials"] = {
			"label": str(nmat_cfg.get("label", "随身素材")),
			"value": _noah_materials.duplicate(true),
			"style_id": str(nmat_cfg.get("style_id", "plain")),
		}
		if knows_loop:
			var mem_cfg: Dictionary = metrics_cfg.get("loop_memory_score", {}) as Dictionary
			result["loop_memory_score"] = {
				"label": str(mem_cfg.get("unlocked_label", "记忆")),
				"value": WorldMemory.loop_memory_score,
				"style_id": str(mem_cfg.get("style_id", "plain")),
			}

	return result.duplicate(true)


func get_display_metric_label(metric_id: String) -> String:
	var metrics: Dictionary = get_display_metrics()
	if not metrics.has(metric_id):
		return ""
	return str((metrics[metric_id] as Dictionary).get("label", ""))


func get_visible_notebook_entries() -> Array[Dictionary]:
	if not _map_ready or _protagonist_id != "noah" or _stage_id == "noah_awakening":
		return []

	var knows_loop: bool = bool(LoopManager.truth_flags.get("knows_time_loop", false))
	var entries_cfg: Dictionary = _get_mvp_content_section("notebook_entries")
	var result: Array[Dictionary] = []

	for entry_id: String in WorldMemory._get_clue_order():
		if not entries_cfg.has(entry_id):
			continue
		var entry_def: Dictionary = entries_cfg[entry_id] as Dictionary
		var requires_loop: bool = bool(entry_def.get("requires_time_loop_truth", true))
		if requires_loop and not knows_loop:
			continue
		result.append({
			"entry_id": entry_id,
			"text": str(entry_def.get("text", "")),
		})
	return result


func get_public_profile(character_id: String) -> Dictionary:
	# Strictly returns public non-spoiler profile; ignores internal secrets while knows_bloodline == false.
	var profiles: Dictionary = _get_mvp_content_section("public_profiles")
	if not profiles.has(character_id):
		return {}
	return (profiles[character_id] as Dictionary).duplicate(true)


func acknowledge_map(expected_scene_epoch: int) -> Dictionary:
	if not _started or expected_scene_epoch != _scene_epoch:
		return {"ok": false, "error_code": "stale_scene"}
	if _map_ready:
		return {"ok": false, "error_code": "already_done"}
	_map_ready = true
	_revision += 1
	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func dispatch_action(action_id: String, payload: Dictionary, expected_scene_epoch: int) -> Dictionary:
	if not VALID_ACTIONS.has(action_id):
		return {"ok": false, "error_code": "invalid_action"}
	if not _started or expected_scene_epoch != _scene_epoch or not _map_ready:
		return {"ok": false, "error_code": "stale_scene"}
	if act1_active and action_id not in ["start_forge", "forge_strike", "hit_basic", "take_basic_hit", "harvest"]:
		return {"ok": false, "error_code": "invalid_stage"}

	match action_id:
		"start_forge":
			return _handle_start_forge(payload)
		"forge_strike":
			return _handle_forge_strike()
		"sell_sword":
			return _handle_sell_sword()
		"close_shop":
			return _handle_close_shop()
		"talk_barton":
			return _handle_talk_barton()
		"use_exit":
			return _handle_use_exit(payload)
		"hit_basic":
			return _handle_hit_basic()
		"take_basic_hit":
			return _handle_take_basic_hit()
		"harvest":
			return _handle_harvest(payload)
		"enter_elite":
			return _handle_enter_elite()
		"talk_toby":
			return _handle_talk_toby()
		"finish_meeting":
			return _handle_finish_meeting()
		"confirm_ai_line":
			return _handle_confirm_ai_line(payload)
		"start_hearth_rest":
			return _handle_start_hearth_rest(payload)
		_:
			return {"ok": false, "error_code": "invalid_action"}


func advance_gameplay(delta_seconds: float, can_move: bool) -> void:
	if not _started or not _map_ready:
		return
	if is_nan(delta_seconds) or is_inf(delta_seconds) or delta_seconds <= 0.0:
		return

	# 1. Isolation fatigue accumulation (GDD §4.2)
	var in_isolation_zone: bool = (
		(_stage_id == "noah_patrol" and _map_id == "graywood")
		or (act1_active and _map_id == "graywood" and _stage_id not in ["act1_sacrifice", "noah_awakening"])
		or (_stage_id == "noah_toby" and _map_id == "town_street" and _weather_id == "rain")
	)
	if can_move and _protagonist_id == "noah" and in_isolation_zone:
		var elapsed: float = _isolation_remainder_sec + delta_seconds
		var steps: int = int(floor(elapsed / ISOLATION_STEP_SEC))
		_isolation_remainder_sec = elapsed - float(steps) * ISOLATION_STEP_SEC
		if steps > 0:
			var prev_fatigue: int = _loop_fatigue
			_loop_fatigue = clampi(_loop_fatigue + steps, 0, 100)
			if _loop_fatigue != prev_fatigue:
				_revision += 1
				state_changed.emit(_revision)

	# 2. Active forging timer
	if _stage_id == "erin_forge" and not _forge_state.is_empty():
		var forge_order: Dictionary = _get_forge_order()
		var completion_sec: float = float(forge_order.get("completion_sec", 3.65))
		var new_elapsed: float = float(_forge_state["elapsed_sec"]) + delta_seconds
		_forge_state["elapsed_sec"] = new_elapsed
		if new_elapsed >= completion_sec:
			_complete_forge()

	# 3. Close shop 0.75s hold -> switch to Noah in town_street
	if _stage_id == "erin_close" and _closing_shop_pending:
		_story_elapsed_sec += delta_seconds
		if _story_elapsed_sec >= CLOSE_SHOP_HOLD_SEC:
			_complete_close_shop_transition()

	# 4. Elite 1.20s scripted lethal hit -> noah_awakening
	if _stage_id == "noah_elite":
		_story_elapsed_sec += delta_seconds
		if _story_elapsed_sec >= ELITE_STRIKE_SEC:
			_commit_first_death()
	elif _stage_id == "act1_sacrifice":
		_story_elapsed_sec += delta_seconds
		if _story_elapsed_sec >= float((_act1_data["boss"] as Dictionary)["sacrifice_sec"]):
			_commit_first_death()
		# Keep the first frame of the rewind at exactly t=0.
		return

	# 5. Awakening 1.50s automatic rewind -> LoopManager.complete_rewind()
	if _stage_id == "noah_awakening":
		_story_elapsed_sec += delta_seconds
		if _story_elapsed_sec >= AWAKENING_REWIND_SEC:
			LoopManager.complete_rewind(_scene_epoch)

	# 6. First meeting CG timer (caps at 2.00s)
	if _stage_id == "noah_meeting":
		_story_elapsed_sec = minf(MEETING_MIN_CONFIRM_SEC, _story_elapsed_sec + delta_seconds)

	# 7. Hearth rest 3.00s completion
	if _stage_id == "noah_hearth" and not _rest_choice_id.is_empty():
		_rest_elapsed_sec += delta_seconds
		if _rest_elapsed_sec >= HEARTH_REST_DURATION_SEC:
			_complete_hearth_rest()


# --- Internal action handlers ---

func _handle_start_forge(payload: Dictionary) -> Dictionary:
	if _stage_id != "erin_forge" or _map_id != "hearth_shop":
		return {"ok": false, "error_code": "invalid_stage"}
	if not _forge_state.is_empty():
		return {"ok": false, "error_code": "busy"}
	var forge_mode: String = str(payload.get("forge_mode", ""))
	if forge_mode != "normal" and forge_mode != "forced_mana":
		return {"ok": false, "error_code": "invalid_payload"}
	var ore_count: int = int(_shop_materials.get("iron_ore", 0))
	if ore_count < 2:
		return {"ok": false, "error_code": "insufficient_materials"}

	var empty_hits: Array[int] = []
	_forge_state = {
		"forge_mode": forge_mode,
		"elapsed_sec": 0.0,
		"hit_window_ids": empty_hits,
	}
	_revision += 1
	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func _handle_forge_strike() -> Dictionary:
	if _stage_id != "erin_forge" or _forge_state.is_empty():
		return {"ok": false, "error_code": "invalid_stage"}
	var forge_order: Dictionary = _get_forge_order()
	var centers: Array = forge_order.get("strike_centers_sec", [1.0, 2.2, 3.4]) as Array
	var half_win: float = float(forge_order.get("strike_half_window_sec", 0.25))
	var elapsed: float = float(_forge_state["elapsed_sec"])
	var hits: Array = _forge_state["hit_window_ids"] as Array
	var hits_before: int = hits.size()

	for idx: int in range(centers.size()):
		var window_id: int = idx + 1
		var center: float = float(centers[idx])
		if elapsed >= (center - half_win) and elapsed < (center + half_win):
			if not hits.has(window_id):
				hits.append(window_id)
				_revision += 1
				state_changed.emit(_revision)
			if get_tree() != null:
				get_tree().call_group("playtest_logger", "record_forge_strike", elapsed, hits_before, hits.size(), true)
			return {"ok": true, "error_code": ""}
	if get_tree() != null:
		get_tree().call_group("playtest_logger", "record_forge_strike", elapsed, hits_before, hits.size(), true)
	return {"ok": true, "error_code": ""}


func _complete_forge() -> void:
	var forge_mode: String = str(_forge_state.get("forge_mode", "normal"))
	var hits: Array = _forge_state.get("hit_window_ids", []) as Array
	var mana_bonus: int = 1 if forge_mode == "forced_mana" else 0
	var prev_stage: String = _stage_id

	_shop_materials["iron_ore"] = maxi(0, int(_shop_materials.get("iron_ore", 0)) - 2)
	_sword_owner_id = "shop"
	_sword_quality = mini(3, hits.size() + mana_bonus)
	if forge_mode == "forced_mana":
		_forced_forge_count += 1
	_recompute_curse_erosion()
	_forge_state = {}
	if act1_active:
		_advance_act1()
		return
	_stage_id = "erin_sell"
	_revision += 1

	stage_changed.emit(prev_stage, _stage_id)
	state_changed.emit(_revision)


func _handle_sell_sword() -> Dictionary:
	if _stage_id != "erin_sell" or _map_id != "hearth_shop":
		return {"ok": false, "error_code": "invalid_stage"}
	if _sword_owner_id != "shop":
		return {"ok": false, "error_code": "already_done"}

	var prev_stage: String = _stage_id
	var sale_price: int = 12 + 2 * _sword_quality
	_shop_gold += sale_price
	_sword_owner_id = "barton"
	var wm_events: Array[Dictionary] = []
	var ev: Dictionary = WorldMemory._write_world_event("sword_sold_to_barton", LoopManager.loop_index)
	if not ev.is_empty():
		wm_events.append(ev)

	if act1_active:
		_advance_act1()
		WorldMemory._emit_pending_events(wm_events)
		return {"ok": true, "error_code": ""}
	_stage_id = "erin_close"
	_revision += 1

	WorldMemory._emit_pending_events(wm_events)
	stage_changed.emit(prev_stage, _stage_id)
	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func _handle_close_shop() -> Dictionary:
	if _stage_id != "erin_close" or _map_id != "hearth_shop":
		return {"ok": false, "error_code": "invalid_stage"}
	if _day_index != 1 or _closing_shop_pending:
		return {"ok": false, "error_code": "already_done"}

	_day_index = 2
	_recompute_curse_erosion()
	if LoopManager.loop_index == 1:
		_time_of_day = "dusk"
		_weather_id = "clear"
	else:
		_time_of_day = "night"
		_weather_id = "rain"
	_closing_shop_pending = true
	_story_elapsed_sec = 0.0
	_revision += 1

	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func _complete_close_shop_transition() -> void:
	var prev_stage: String = _stage_id
	_closing_shop_pending = false
	_story_elapsed_sec = 0.0
	_protagonist_id = "noah"
	_stage_id = "noah_barton"
	_map_id = "town_street"
	_spawn_id = "noah_at_square"
	_scene_epoch += 1
	_map_ready = false
	_revision += 1

	stage_changed.emit(prev_stage, _stage_id)
	state_changed.emit(_revision)
	map_requested.emit(_map_id, _spawn_id, _scene_epoch)


func _handle_talk_barton() -> Dictionary:
	if _stage_id != "noah_barton" or _map_id != "town_street":
		return {"ok": false, "error_code": "invalid_stage"}
	if _sword_owner_id != "barton":
		return {"ok": false, "error_code": "already_done"}

	var prev_stage: String = _stage_id
	var loop_idx: int = LoopManager.loop_index
	var wm_events: Array[Dictionary] = []

	_sword_owner_id = "noah"
	_append_non_empty(wm_events, WorldMemory._write_world_event("sword_loaned_to_noah", loop_idx))
	_append_non_empty(wm_events, WorldMemory._write_npc_memory("barton", 0, "loaned_sword"))
	_append_non_empty(wm_events, WorldMemory._write_clue("note_barton_loan", loop_idx))

	if loop_idx == 1:
		_stage_id = "noah_patrol"
	else:
		_append_non_empty(wm_events, WorldMemory._write_world_event("barton_mark_identified", loop_idx))
		_append_non_empty(wm_events, WorldMemory._write_clue("clue_barton_mark", loop_idx))
		_append_non_empty(wm_events, WorldMemory._write_npc_memory("barton", 0, "recognized_sword_mark"))
		_stage_id = "noah_toby"

	_revision += 1
	WorldMemory._emit_pending_events(wm_events)
	stage_changed.emit(prev_stage, _stage_id)
	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func _handle_use_exit(payload: Dictionary) -> Dictionary:
	if _stage_id != "noah_patrol":
		return {"ok": false, "error_code": "invalid_stage"}
	var exit_id: String = str(payload.get("exit_id", ""))
	if exit_id == "street_to_graywood" and _map_id == "town_street":
		_map_id = "graywood"
		_spawn_id = "noah_at_forest_gate"
	elif exit_id == "graywood_to_street" and _map_id == "graywood":
		_map_id = "town_street"
		_spawn_id = "noah_at_street_gate"
	else:
		return {"ok": false, "error_code": "invalid_target"}

	_scene_epoch += 1
	_map_ready = false
	_revision += 1
	state_changed.emit(_revision)
	map_requested.emit(_map_id, _spawn_id, _scene_epoch)
	return {"ok": true, "error_code": ""}


func _handle_hit_basic() -> Dictionary:
	if _stage_id not in ["noah_patrol", "act1_clear_route"] or _map_id != "graywood":
		return {"ok": false, "error_code": "invalid_stage"}
	if _basic_enemy_hp <= 0:
		return {"ok": false, "error_code": "already_done"}
	_basic_enemy_hp = maxi(0, _basic_enemy_hp - 10)
	_revision += 1
	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func _handle_take_basic_hit() -> Dictionary:
	if _stage_id not in ["noah_patrol", "act1_clear_route"] or _map_id != "graywood":
		return {"ok": false, "error_code": "invalid_stage"}
	if _basic_enemy_hp <= 0:
		return {"ok": false, "error_code": "invalid_stage"}
	_noah_hp = maxi(1, _noah_hp - 6)
	_revision += 1
	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func _handle_harvest(payload: Dictionary) -> Dictionary:
	if _stage_id not in ["noah_patrol", "act1_clear_route"] or _map_id != "graywood":
		return {"ok": false, "error_code": "invalid_stage"}
	var node_id: String = str(payload.get("node_id", ""))
	if node_id != "forest_ore" and node_id != "forest_herb":
		return {"ok": false, "error_code": "invalid_target"}
	if _harvested_ids.has(node_id):
		return {"ok": false, "error_code": "already_done"}

	_harvested_ids.append(node_id)
	if node_id == "forest_ore":
		_noah_materials["iron_ore"] = int(_noah_materials.get("iron_ore", 0)) + 2
	else:
		_noah_materials["mist_herb"] = int(_noah_materials.get("mist_herb", 0)) + 1
	_revision += 1
	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func _handle_enter_elite() -> Dictionary:
	if _stage_id != "noah_patrol" or _map_id != "graywood":
		return {"ok": false, "error_code": "invalid_stage"}
	if _basic_enemy_hp > 0 or not _harvested_ids.has("forest_ore") or not _harvested_ids.has("forest_herb"):
		return {"ok": false, "error_code": "invalid_stage"}

	var prev_stage: String = _stage_id
	_stage_id = "noah_elite"
	_story_elapsed_sec = 0.0
	_revision += 1
	stage_changed.emit(prev_stage, _stage_id)
	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func _commit_first_death() -> void:
	if _stage_id not in ["noah_elite", "act1_sacrifice"]:
		return
	var prev_stage: String = _stage_id
	_noah_hp = 0
	_loop_fatigue = clampi(_loop_fatigue + 30, 0, 100)
	var wm_events: Array[Dictionary] = []
	_append_non_empty(wm_events, WorldMemory._write_world_event("first_death", LoopManager.loop_index))
	var death_info: Dictionary = LoopManager._write_first_death()
	if act1_active:
		_sword_owner_id = "broken"
		_set_act1_index(_act1_index + 1)
	else:
		_stage_id = "noah_awakening"
	_story_elapsed_sec = 0.0
	_revision += 1

	WorldMemory._emit_pending_events(wm_events)
	LoopManager._emit_death_recorded(int(death_info["loop_index"]), int(death_info["death_count"]))
	stage_changed.emit(prev_stage, _stage_id)
	state_changed.emit(_revision)


func _handle_talk_toby() -> Dictionary:
	if _stage_id != "noah_toby" or _map_id != "town_street":
		return {"ok": false, "error_code": "invalid_stage"}
	var prev_stage: String = _stage_id
	var wm_events: Array[Dictionary] = []
	_append_non_empty(wm_events, WorldMemory._write_npc_memory("toby", 0, "invited_noah_inside"))

	_stage_id = "noah_meeting"
	_story_elapsed_sec = 0.0
	_map_id = "hearth_shop"
	_spawn_id = "noah_at_shop_door"
	_scene_epoch += 1
	_map_ready = false
	_revision += 1

	WorldMemory._emit_pending_events(wm_events)
	stage_changed.emit(prev_stage, _stage_id)
	state_changed.emit(_revision)
	map_requested.emit(_map_id, _spawn_id, _scene_epoch)
	return {"ok": true, "error_code": ""}


func _handle_finish_meeting() -> Dictionary:
	if _stage_id != "noah_meeting" or _map_id != "hearth_shop":
		return {"ok": false, "error_code": "invalid_stage"}
	if _story_elapsed_sec < MEETING_MIN_CONFIRM_SEC:
		return {"ok": false, "error_code": "invalid_stage"}

	var prev_stage: String = _stage_id
	var wm_events: Array[Dictionary] = []
	_append_non_empty(wm_events, WorldMemory._write_world_event("first_meeting_seen", LoopManager.loop_index))
	_stage_id = "noah_martha"
	_revision += 1

	WorldMemory._emit_pending_events(wm_events)
	stage_changed.emit(prev_stage, _stage_id)
	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func _handle_confirm_ai_line(payload: Dictionary) -> Dictionary:
	if _stage_id != "noah_ai_line" or _map_id != "hearth_shop":
		return {"ok": false, "error_code": "invalid_stage"}
	var req_id: int = int(payload.get("request_id", -1))
	if _last_ai_turn.is_empty() or req_id != int(_last_ai_turn.get("request_id", -2)):
		return {"ok": false, "error_code": "invalid_payload"}

	var prev_stage: String = _stage_id
	_stage_id = "noah_hearth"
	_revision += 1
	stage_changed.emit(prev_stage, _stage_id)
	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func _handle_start_hearth_rest(payload: Dictionary) -> Dictionary:
	if _stage_id != "noah_hearth" or _map_id != "hearth_shop":
		return {"ok": false, "error_code": "invalid_stage"}
	if not _rest_choice_id.is_empty():
		return {"ok": false, "error_code": "busy"}
	var choice_id: String = str(payload.get("rest_choice_id", ""))
	if not VALID_REST_CHOICES.has(choice_id):
		return {"ok": false, "error_code": "invalid_payload"}

	_rest_choice_id = choice_id
	_rest_elapsed_sec = 0.0
	_revision += 1
	state_changed.emit(_revision)
	return {"ok": true, "error_code": ""}


func _complete_hearth_rest() -> void:
	var prev_stage: String = _stage_id
	_loop_fatigue = 0
	_isolation_remainder_sec = 0.0
	var wm_events: Array[Dictionary] = []
	_append_non_empty(wm_events, WorldMemory._write_world_event("hearth_rest_completed", LoopManager.loop_index))
	_stage_id = "mvp_complete"
	_revision += 1

	WorldMemory._emit_pending_events(wm_events)
	stage_changed.emit(prev_stage, _stage_id)
	state_changed.emit(_revision)


# --- Cross-singleton internal hooks ---

func _apply_loop_rewind_reset() -> Dictionary:
	_stage_id = "erin_forge"
	_protagonist_id = "erin"
	_map_id = "hearth_shop"
	_spawn_id = "erin_at_counter"
	_day_index = 1
	_time_of_day = "morning"
	_weather_id = "clear"
	_curse_erosion = 12
	_curse_erosion_floor = 12
	_forced_forge_count = 0
	_isolation_remainder_sec = 0.0
	# Note: _loop_fatigue is preserved across loop rewind per ARCHITECTURE_CONTRACT §5!
	_shop_gold = 10
	_shop_materials = {"iron_ore": 3}
	_noah_materials = {"iron_ore": 0, "mist_herb": 0}
	_sword_owner_id = "none"
	_sword_quality = -1
	_noah_hp = 30
	_basic_enemy_hp = 30
	_harvested_ids.clear()
	_forge_state = {}
	_rest_choice_id = ""
	_rest_elapsed_sec = 0.0
	_story_elapsed_sec = 0.0
	_last_ai_turn = {}
	_closing_shop_pending = false
	if act1_active:
		_set_act1_index(_act1_index + 1)
	_scene_epoch += 1
	_map_ready = false
	_revision += 1
	return {"map_id": _map_id, "spawn_id": _spawn_id, "scene_epoch": _scene_epoch}


func _commit_ai_turn_internal(request_id: int, npc_id: String, choice_id: String, source_id: String, response: Dictionary) -> Dictionary:
	var prev_stage: String = _stage_id
	var loop_idx: int = LoopManager.loop_index
	var wm_events: Array[Dictionary] = []

	_last_ai_turn = {
		"request_id": request_id,
		"npc_id": npc_id,
		"choice_id": choice_id,
		"source_id": source_id,
		"response": response.duplicate(true),
	}

	_append_non_empty(wm_events, WorldMemory._write_world_event("martha_turn_resolved", loop_idx))
	_append_non_empty(wm_events, WorldMemory._write_clue("clue_hearth_refuge", loop_idx))
	_append_non_empty(wm_events, WorldMemory._write_npc_memory("martha", int(response.get("affection_delta", 0)), "offered_hearth_rest"))

	_stage_id = "noah_ai_line"
	_revision += 1

	return {
		"wm_events": wm_events,
		"previous_stage": prev_stage,
	}


func _emit_truth_flags_changed(flags_copy: Dictionary) -> void:
	truth_flags_changed.emit(flags_copy)


func _emit_stage_and_state(previous_stage: String) -> void:
	if previous_stage != _stage_id:
		stage_changed.emit(previous_stage, _stage_id)
	state_changed.emit(_revision)


func _emit_map_requested(req_map_id: String, req_spawn_id: String, req_epoch: int) -> void:
	map_requested.emit(req_map_id, req_spawn_id, req_epoch)


func _request_map_for_verification(target_map_id: String, target_spawn_id: String, target_protagonist_id: String = "") -> Dictionary:
	# Helper for M1 map loading / epoch transition verification in tests.
	var maps_cfg: Dictionary = _get_mvp_content_section("maps")
	if not maps_cfg.has(target_map_id):
		return {"ok": false, "error_code": "invalid_target"}
	var map_def: Dictionary = maps_cfg[target_map_id] as Dictionary
	var spawns: Array = map_def.get("spawns", []) as Array
	if not spawns.has(target_spawn_id):
		return {"ok": false, "error_code": "invalid_target"}
	if not target_protagonist_id.is_empty():
		_protagonist_id = target_protagonist_id
	_map_id = target_map_id
	_spawn_id = target_spawn_id
	_scene_epoch += 1
	_map_ready = false
	_revision += 1
	state_changed.emit(_revision)
	map_requested.emit(_map_id, _spawn_id, _scene_epoch)
	return {"ok": true, "error_code": "", "scene_epoch": _scene_epoch}


func _reset_for_tests() -> void:
	_act1_index = -1
	_act1_data.clear()
	_act1_noah_gold = 0
	_act1_finished = false
	_act1_claim_pending = false
	_started = false
	_revision = 0
	_stage_id = ""
	_protagonist_id = ""
	_map_id = ""
	_spawn_id = ""
	_scene_epoch = 0
	_map_ready = false
	_init_loop_1_state()
	_stage_id = ""
	_protagonist_id = ""
	_map_id = ""
	_spawn_id = ""
	WorldMemory._reset_for_new_game()
	LoopManager._reset_for_new_game()
	AIService._cancel_active_request_internal("stale_context")


func _init_loop_1_state() -> void:
	_stage_id = "erin_forge"
	_protagonist_id = "erin"
	_map_id = "hearth_shop"
	_spawn_id = "erin_at_counter"
	_day_index = 1
	_time_of_day = "morning"
	_weather_id = "clear"
	_curse_erosion = 12
	_curse_erosion_floor = 12
	_forced_forge_count = 0
	_loop_fatigue = 0
	_isolation_remainder_sec = 0.0
	_shop_gold = 10
	_shop_materials = {"iron_ore": 3}
	_noah_materials = {"iron_ore": 0, "mist_herb": 0}
	_sword_owner_id = "none"
	_sword_quality = -1
	_noah_hp = 30
	_basic_enemy_hp = 30
	_harvested_ids.clear()
	_forge_state = {}
	_rest_choice_id = ""
	_rest_elapsed_sec = 0.0
	_story_elapsed_sec = 0.0
	_last_ai_turn = {}
	_closing_shop_pending = false


func _recompute_curse_erosion() -> void:
	_curse_erosion_floor = clampi(12 + 3 * (_day_index - 1), 0, 100)
	_curse_erosion = clampi(_curse_erosion_floor + 8 * _forced_forge_count, _curse_erosion_floor, 100)


func _get_mvp_content_section(section_name: String) -> Dictionary:
	var mvp: Dictionary = _content_bundle.get("mvp_content", {}) as Dictionary
	return mvp.get(section_name, {}) as Dictionary


func _get_forge_order() -> Dictionary:
	var weapons: Dictionary = _content_bundle.get("weapons", {}) as Dictionary
	return weapons.get("mvp_forge_order", {}) as Dictionary


func _append_non_empty(list: Array[Dictionary], item: Dictionary) -> void:
	if not item.is_empty():
		list.append(item)
