extends Node

signal map_mount_allowed(map_id: String, spawn_id: String, scene_epoch: int)
signal input_lock_changed(locked: bool)
signal visual_cue_requested(cue_id: String)

const Overlay = preload("res://scripts/presentation/TransitionOverlay.gd")
const Dialogue = preload("res://scripts/presentation/PixelDialogueUI.gd")
const STORY_PATH := "res://data/story_beats_v2.json"
const INSPECT_IDS := {
	"inspect_bread": "inspect_counter_bread",
	"inspect_forge": "inspect_hearth_fire",
	"inspect_photo": "inspect_old_smith_photo",
	"inspect_hammer": "inspect_blue_check_hammer",
}

var _overlay: Overlay
var _dialogue: Dialogue
var _camera_shake: CameraShake
var _rules: Dictionary = {}
var _transitions: Dictionary = {}
var _inspectables: Dictionary = {}
var _beats: Array[Dictionary] = []
var _barks: Array[Dictionary] = []
var _ready_to_play: bool = false

var _track: Dictionary = {}
var _track_time: float = 0.0
var _fade_in_time: float = 0.0
var _heard: Dictionary = {}
var _beat_heard: Dictionary = {}
var _previous_transition_cues: Dictionary = {}
var _mount_epoch: int = -1
var _last_mounted_epoch: int = -1
var _mount_map: String = ""
var _mount_spawn: String = ""
var _mount_sent: bool = false
var _mount_acked: bool = false
var _cover_armed: bool = false
var _last_map: String = ""
var _special: String = ""
var _special_time: float = 0.0
var _waking: Dictionary = {}
var _last_fragment: int = -1
var _capture_slot: int = -1
var _meeting_read: bool = false
var _ai_request: int = 0
var _ai_epoch: int = -1
var _once: Dictionary = {}
var _anchors: Dictionary = {}
var _bark_count: Dictionary = {}
var _bark_anchor: Node2D
var _bark_text: String = ""
var _bark_time: float = 0.0
var _bark_cooldown: float = 0.0
var _locked: bool = false
var _suspended: bool = false
var _act1_dialogue_epoch: int = -1
var _act1_last_timeline_index: int = -1


func setup(overlay: Overlay, dialogue: Dialogue, camera_shake: CameraShake) -> bool:
	_overlay = overlay
	_dialogue = dialogue
	_camera_shake = camera_shake
	var source: FileAccess = FileAccess.open(STORY_PATH, FileAccess.READ)
	if source == null:
		push_error("Presentation data unavailable: " + STORY_PATH)
		return false
	var parser := JSON.new()
	if parser.parse(source.get_as_text()) != OK or not parser.data is Dictionary:
		push_error("Invalid presentation JSON: " + parser.get_error_message())
		return false
	var data: Dictionary = parser.data as Dictionary
	for key: String in ["transitions", "beats", "inspectables", "ambient_barks"]:
		if not data.get(key) is Array or _rows(data.get(key)).is_empty():
			push_error("Missing presentation data: " + key)
			return false
	if not data.get("presentation_rules") is Dictionary:
		push_error("Missing presentation_rules")
		return false
	_rules = data["presentation_rules"] as Dictionary
	_beats = _rows(data["beats"])
	_barks = _rows(data["ambient_barks"])
	for transition: Dictionary in _rows(data["transitions"]):
		_transitions[str(transition.get("transition_id", ""))] = transition
	for inspectable: Dictionary in _rows(data["inspectables"]):
		_inspectables[str(inspectable.get("inspectable_id", ""))] = inspectable
	GameState.stage_changed.connect(_on_stage_changed)
	AIService.turn_resolved.connect(_on_ai_resolved)
	AIService.turn_cancelled.connect(_on_ai_cancelled)
	_dialogue.lines_finished.connect(_on_lines_finished)
	_dialogue.choice_selected.connect(_on_choice_selected)
	_dialogue.choice_cancelled.connect(_on_choice_cancelled)
	_ready_to_play = true
	return true


func is_input_locked() -> bool:
	return _locked


func set_suspended(suspended: bool) -> void:
	_suspended = suspended
	if _ready_to_play:
		_dialogue.set_input_suspended(suspended)


func queue_map_request(map_id: String, spawn_id: String, scene_epoch: int) -> void:
	if not is_inside_tree():
		return
	if not _ready_to_play:
		map_mount_allowed.emit(map_id, spawn_id, scene_epoch)
		return
	if scene_epoch != GameState.scene_epoch or scene_epoch <= maxi(_mount_epoch, _last_mounted_epoch):
		return
	_hide_bark()
	_anchors.clear()
	_mount_epoch = scene_epoch
	_mount_map = map_id
	_mount_spawn = spawn_id
	_mount_sent = false
	_mount_acked = false
	_cover_armed = false
	_fade_in_time = 0.0
	if _special == "rewind":
		_render_rewind(1.5)
		_begin_transition("forest_to_day_one", 0.8, true)
		_overlay.clear_reverse()
		_overlay.set_subtitle("")
		_overlay.set_effect("black_then_white", 1.0, Overlay.WHITE)
		_special = ""
	elif _track.is_empty():
		if GameState.act1_active:
			_begin_transition(_first_transition(GameState.get_act1_beat()))
		else:
			var transition: Dictionary = _find_map_transition(map_id)
			_begin_transition(str(transition.get("transition_id", "boot_to_shop")))
	_sync_lock()


func map_mount_ack(scene_epoch: int) -> void:
	if scene_epoch != _mount_epoch or scene_epoch != GameState.scene_epoch or not _mount_sent or _mount_acked or not GameState.map_ready:
		return
	_mount_acked = true
	_last_mounted_epoch = scene_epoch
	_last_map = _mount_map
	var cg_id: String = str(_track.get("cg_id", ""))
	if not cg_id.is_empty():
		_overlay.show_cg(cg_id)
	elif str(_track.get("transition_id", "")) == "forest_to_day_one":
		var waking: Dictionary = _current_beat().get("waking_cutaway", {}) as Dictionary
		if not waking.is_empty() and _requirements_met(waking):
			_overlay.show_waking(1.0)


func bind_bark_anchor(npc_id: String, anchor: Node2D) -> void:
	_anchors[npc_id] = anchor


func handle_input(event: InputEvent) -> bool:
	if not _ready_to_play or _suspended or not _locked:
		return false
	if _dialogue.is_open():
		_dialogue.handle_input(event)
	elif GameState.stage_id == "noah_meeting" and _meeting_read and not event.is_echo():
		if event.is_action_pressed("confirm") or event.is_action_pressed("interact"):
			_try_finish_meeting()
	return true


func try_interact(interact_id: String) -> bool:
	if not _ready_to_play or _locked or _suspended or not GameState.map_ready:
		return false
	var resolved_id: String = str(INSPECT_IDS.get(interact_id, interact_id))
	if GameState.act1_active:
		if _inspectables.has(resolved_id):
			for item: Dictionary in _rows(GameState.get_act1_config("inspectables")):
				if str(item["inspectable_id"]) == resolved_id and str(item["map_id"]) == GameState.map_id and _mark_once(resolved_id + ":" + GameState.protagonist_id):
					_dialogue.show_lines("inspect", _rows(item["lines"]))
					_sync_lock()
			return true
		if GameState.stage_id == "erin_forge":
			return false
		if GameState.can_complete_act1_beat(interact_id, GameState.scene_epoch):
			_act1_dialogue_epoch = GameState.scene_epoch
			_play_beat(_current_beat(), "act1_interact:" + interact_id)
			return true
		return false
	if _inspectables.has(resolved_id):
		_try_inspect(resolved_id)
		return true
	var beat: Dictionary = _current_beat()
	var trigger: String = str(beat.get("trigger_id", ""))
	match interact_id:
		"shop_counter":
			if trigger == "counter_interact":
				_play_beat(beat, "sell_sword")
				return true
		"shop_door_latch":
			if trigger == "door_latch_interact" and _dispatch("close_shop"):
				_begin_transition(_first_transition(beat))
				return true
		"npc_barton":
			if trigger == "barton_interact":
				_play_beat(beat, "talk_barton")
				return true
		"npc_toby":
			if trigger == "toby_interact":
				_play_beat(beat, "talk_toby")
				return true
		"npc_martha":
			if trigger == "martha_interact":
				_hide_bark()
				_dialogue.show_choices("martha", "炉边的玛莎", _rows(beat.get("npc_choices")), "choice_id", "utterance")
				_sync_lock()
				return true
		"hearth_bench":
			if trigger == "hearth_bench_interact":
				_dialogue.show_choices("rest", "在炉边歇一会儿", _rows(beat.get("rest_choices")), "rest_choice_id", "display_name")
				_sync_lock()
				return true
		"street_to_graywood", "graywood_to_street":
			if GameState.stage_id == "noah_patrol":
				_dispatch("use_exit", {"exit_id": interact_id})
				return true
	return false


func tick(delta_sec: float, can_show_optional: bool, actor: Node2D) -> void:
	if not _ready_to_play or _suspended or delta_sec < 0.0:
		return
	_dialogue.tick(delta_sec)
	if not _track.is_empty():
		_tick_transition(delta_sec)
	match _special:
		"elite":
			_tick_elite(minf(GameState.story_elapsed_sec + delta_sec, 1.2))
		"rewind":
			_render_rewind(minf(GameState.story_elapsed_sec + delta_sec, 1.5))
		"act1_sacrifice":
			_tick_act1_sacrifice(GameState.story_elapsed_sec + delta_sec)
		"act1_end":
			_special_time += delta_sec
			var card: Dictionary = _current_beat().get("end_card", {}) as Dictionary
			_overlay.show_end_card(str(card.get("title", "")), str(card.get("subtitle", "")), smoothstep(0.0, float(card.get("fade_in_sec", 1.10)), _special_time))
		"waking":
			_tick_waking(delta_sec)
		"rest":
			_special_time += delta_sec
			var warmth: float = clampf(_special_time / 3.0, 0.0, 1.0)
			_overlay.set_warm_light(warmth * 0.75, Vector2(244, 146), lerpf(24.0, 146.0, warmth))
	_sync_lock()
	_tick_barks(delta_sec, can_show_optional and not _locked, actor)


func notify_combat_impact(strength: String = "light", hitstop_ms: float = 50.0) -> void:
	if _suspended or _locked or not GameState.map_ready:
		return
	_shake(strength)
	var hitstop: Node = get_node_or_null("/root/HitstopManager")
	if hitstop == null:
		hitstop = get_tree().get_first_node_in_group("hitstop_manager")
	if hitstop != null and hitstop.has_method("trigger_hitstop"):
		hitstop.call("trigger_hitstop", hitstop_ms)


func _begin_transition(transition_id: String, initial_time: float = 0.0, retain_cues: bool = false) -> void:
	_track = _transitions.get(transition_id, {}) as Dictionary
	if GameState.act1_active and _track.is_empty():
		for transition: Dictionary in _rows(GameState.get_act1_config("transitions")):
			if str(transition["transition_id"]) == transition_id:
				_track = transition
				break
	_track_time = initial_time
	_fade_in_time = 0.0
	if not retain_cues:
		_heard.clear()
	_hide_bark()
	_sync_lock()


func _find_map_transition(map_id: String) -> Dictionary:
	for transition_value: Variant in _transitions.values():
		var transition: Dictionary = transition_value as Dictionary
		if str(transition.get("to_map_id", "")) != map_id or str(transition.get("from_map_id", "")) != _last_map:
			continue
		if int(transition.get("loop_index", LoopManager.loop_index)) == LoopManager.loop_index:
			return transition
	return {}


func _tick_transition(delta_sec: float) -> void:
	var fade: Dictionary = _track.get("fade", {}) as Dictionary
	var out_sec: float = float(fade.get("fade_out_sec", 0.0))
	var hold_sec: float = float(fade.get("hold_sec", 0.0))
	var in_sec: float = float(fade.get("fade_in_sec", 0.0))
	var boundary: float = out_sec + hold_sec
	var style: String = str(_track.get("fade_style_id", "fade"))
	var wants_mount: bool = str(fade.get("hold_until", "")) == "destination_map_ready"
	if wants_mount:
		_track_time = minf(_track_time + delta_sec, boundary)
		var color: Color = Overlay.WHITE if style == "black_then_white" else Overlay.BLACK
		if not _mount_acked:
			var alpha: float = 1.0 if out_sec <= 0.0 else clampf(_track_time / out_sec, 0.0, 1.0)
			_overlay.set_effect(style, alpha, color)
			_emit_cues(_track, _track_time, _heard, boundary)
			if _track_time >= boundary and _mount_epoch >= 0 and not _mount_sent:
				_overlay.set_effect(style, 1.0, color)
				var rules: Dictionary = GameState.get_act1_config("presentation_rules") as Dictionary if GameState.act1_active else _rules
				if bool(rules.get("cover_before_mount", true)) and not _cover_armed:
					_cover_armed = true
					return
				_mount_sent = true
				map_mount_allowed.emit(_mount_map, _mount_spawn, _mount_epoch)
			return
		_fade_in_time += delta_sec
		var progress: float = clampf(_fade_in_time / maxf(in_sec, 0.001), 0.0, 1.0)
		_overlay.set_effect(style, 1.0 - progress, color)
		# The rewind cue clock is longer than its outgoing fade fields.
		var cue_base: float = float(_track.get("outgoing_track_sec", boundary))
		_emit_cues(_track, cue_base + _fade_in_time, _heard)
		if progress >= 1.0:
			_finish_transition()
		return
	_track_time += delta_sec
	_emit_cues(_track, _track_time, _heard)
	var ratio: float = clampf((_track_time - boundary) / maxf(in_sec, 0.001), 0.0, 1.0)
	if style == "crossfade":
		_overlay.set_art_alpha(1.0 - ratio)
	elif style == "fade_to_end_card":
		_overlay.set_warm_light((1.0 - ratio) * 0.25, Vector2(244, 146), 40.0)
		var card: Dictionary = _current_beat().get("end_card", {}) as Dictionary
		_overlay.show_end_card(str(card.get("title", "")), str(card.get("subtitle", "")), ratio)
	if _track_time >= boundary + in_sec:
		_finish_transition()


func _finish_transition() -> void:
	var transition: Dictionary = _track
	_track = {}
	_previous_transition_cues.clear()
	if bool(_rules.get("transition_sound_cues_override_same_beat_cue_ids", true)):
		for cue: Dictionary in _rows(transition.get("sound_cues")):
			_previous_transition_cues[str(cue.get("cue_id", ""))] = true
	var transition_id: String = str(transition.get("transition_id", ""))
	var was_mount: bool = str((transition.get("fade", {}) as Dictionary).get("hold_until")) == "destination_map_ready"
	if was_mount:
		_mount_epoch = -1
		_mount_sent = false
		_mount_acked = false
	if str(transition.get("fade_style_id", "")) == "crossfade":
		_overlay.hide_art()
	_overlay.set_effect("fade", 0.0)
	var lines: Array[Dictionary] = _rows(transition.get("lines"))
	if not lines.is_empty():
		var read_time: float = maxf(2.0, float(_rules.get("transition_line_min_read_sec", 2.0)))
		_dialogue.show_lines("after_transition:" + transition_id, lines, read_time)
	elif was_mount:
		_after_map_transition()
	_sync_lock()


func _after_map_transition() -> void:
	var beat: Dictionary = _current_beat()
	if GameState.act1_active:
		if not _rows(beat.get("entry_lines")).is_empty() and _mark_once(str(beat["beat_id"]) + ":entry"):
			_emit_cues(beat.get("entry_sequence", {}) as Dictionary, 0.0, {})
			var rules: Dictionary = GameState.get_act1_config("presentation_rules") as Dictionary
			_dialogue.show_lines("act1_entry", _rows(beat["entry_lines"]), float(rules.get("transition_line_min_read_sec", 2.0)))
			_sync_lock()
		return
	if not _requirements_met(beat):
		return
	match GameState.stage_id:
		"erin_forge":
			if not _mark_once(str(beat.get("beat_id", ""))):
				return
			_waking = beat.get("waking_cutaway", {}) as Dictionary
			if not _waking.is_empty() and _requirements_met(_waking):
				_special = "waking"
				_special_time = 0.0
				_tick_waking(0.0)
			else:
				_play_beat(beat, "shop_open")
		"noah_patrol":
			var entry: Dictionary = beat.get("entry_sequence", {}) as Dictionary
			if GameState.map_id == str(entry.get("map_id", "")) and _mark_once(str(entry.get("event_id", ""))):
				_play_beat(beat, "forest_entry", maxf(2.0, float(entry.get("duration_sec", 4.5)) / 2.0))
		"noah_meeting":
			_meeting_read = false
			if _mark_once(str(beat.get("beat_id", ""))):
				_play_beat(beat, "meeting")


func _on_stage_changed(previous: String, stage_id: String) -> void:
	if not is_inside_tree():
		return
	_beat_heard.clear()
	_previous_transition_cues.clear()
	if stage_id == "act1_sacrifice":
		_special = "act1_sacrifice"
		_capture_slot = -1
		_act1_last_timeline_index = -1
		_overlay.clear_reverse()
		_tick_act1_sacrifice(0.0)
	elif stage_id == "noah_elite":
		_special = "elite"
		_capture_slot = -1
		_heard.clear()
		_overlay.clear_reverse()
		_tick_elite(0.0)
	elif stage_id == "noah_awakening":
		if previous == "noah_elite":
			_tick_elite(1.2)
		_special = "rewind"
		_last_fragment = -1
		_heard.clear()
		_render_rewind(0.0)
	elif stage_id == "mvp_complete":
		_special = "end"
		_overlay.set_warm_light(0.3, Vector2(244, 146), 48.0)
		_play_beat(_current_beat(), "ending", 2.0)
	_sync_lock()


func _tick_act1_sacrifice(elapsed_sec: float) -> void:
	var timeline: Array[Dictionary] = _rows(_current_beat().get("timeline"))
	for index: int in range(_act1_last_timeline_index + 1, timeline.size()):
		var mark: Dictionary = timeline[index]
		if elapsed_sec < float(mark["at_sec"]):
			break
		_act1_last_timeline_index = index
		_overlay.set_subtitle(str(mark["text"]))
		if mark.has("cue_id"):
			_play_sfx(str(mark["cue_id"]))
			_shake("heavy")
	_overlay.set_effect("vignette", smoothstep(1.50, 2.40, elapsed_sec) * 0.72)
	var slot: int = mini(int((elapsed_sec - 1.80) * 15.0), 5)
	if elapsed_sec >= 1.80 and slot > _capture_slot:
		_capture_slot = slot
		_overlay.capture_reverse_frame()


func _tick_elite(elapsed_sec: float) -> void:
	var transition: Dictionary = _transitions.get("patrol_to_elite", {}) as Dictionary
	_emit_cues(transition, elapsed_sec, _heard)
	var amount: float = smoothstep(0.0, 0.25, elapsed_sec) * (1.0 - 0.30 * smoothstep(0.25, 0.40, elapsed_sec))
	_overlay.set_effect("vignette", amount)
	_overlay.set_subtitle(_joined_text(_rows(transition.get("lines"))) if elapsed_sec < 1.2 else "")
	var slot: int = mini(int(maxf(elapsed_sec - 0.8, 0.0) * 15.0), 5)
	if elapsed_sec >= 0.8 and slot > _capture_slot:
		_capture_slot = slot
		_overlay.capture_reverse_frame()
	if elapsed_sec >= 1.2 and not _heard.has("elite_shake"):
		_heard["elite_shake"] = true
		_shake("heavy")


func _render_rewind(elapsed_sec: float) -> void:
	var transition: Dictionary = _transitions.get("forest_to_day_one", {}) as Dictionary
	_emit_cues(transition, elapsed_sec, _heard, 1.5)
	var fragments: Array[Dictionary] = _rows(_current_beat().get("first_death_fragments"))
	for index in range(fragments.size()):
		var fragment: Dictionary = fragments[index]
		if elapsed_sec >= float(fragment.get("start_sec", 0.0)) and elapsed_sec < float(fragment.get("end_sec", 0.0)) and index != _last_fragment:
			_last_fragment = index
			_overlay.set_subtitle(str(fragment.get("text", "")))
	if elapsed_sec < 0.3:
		_overlay.set_effect("black_then_white", smoothstep(0.0, 0.3, elapsed_sec))
	elif elapsed_sec < 1.1:
		_overlay.set_effect("black_then_white", 1.0)
		var warmth: float = smoothstep(0.8, 0.9, elapsed_sec) * (1.0 - smoothstep(0.9, 1.1, elapsed_sec))
		_overlay.set_warm_light(warmth, Vector2(212, 142), 20.0)
	else:
		_overlay.set_warm_light(0.0, Vector2.ZERO, 0.0)
		if elapsed_sec >= 1.2 and elapsed_sec < 1.4:
			_overlay.show_reverse_frame((elapsed_sec - 1.2) / 0.2)
		var flash: float = 0.0
		if elapsed_sec < 1.2:
			flash = smoothstep(1.1, 1.2, elapsed_sec) * 0.85
		elif elapsed_sec < 1.4:
			flash = lerpf(0.85, 0.25, smoothstep(1.2, 1.4, elapsed_sec))
		else:
			flash = lerpf(0.25, 1.0, smoothstep(1.4, 1.5, elapsed_sec))
		_overlay.set_effect("black_then_white", flash, Overlay.WHITE)


func _tick_waking(delta_sec: float) -> void:
	_special_time += delta_sec
	_overlay.show_waking(1.0)
	for line: Dictionary in _rows(_waking.get("lines")):
		if _special_time >= float(line.get("start_sec", 0.0)) and _special_time < float(line.get("end_sec", 0.0)):
			_overlay.set_subtitle(str(line.get("text", "")))
	if _special_time >= float(_waking.get("duration_sec", 4.5)):
		_overlay.set_subtitle("")
		_special = ""
		_begin_transition("waking_to_forge")


func _try_finish_meeting() -> void:
	var beat: Dictionary = _current_beat()
	if GameState.map_ready and _track.is_empty() and _meeting_read and GameState.story_elapsed_sec >= float(beat.get("minimum_confirm_sec", 2.0)):
		if _dispatch("finish_meeting"):
			_meeting_read = false
			_begin_transition(_first_transition(beat))


func _on_lines_finished(context_id: String) -> void:
	if context_id.begins_with("act1_interact:"):
		var id: String = context_id.trim_prefix("act1_interact:")
		GameState.complete_act1_beat(id, _act1_dialogue_epoch)
		if GameState.act1_finished:
			_special = "act1_end"
			_special_time = 0.0
	elif context_id.begins_with("after_transition:"):
		var transition_id: String = context_id.trim_prefix("after_transition:")
		if transition_id == "waking_to_forge":
			_play_beat(_current_beat(), "shop_open")
		elif transition_id != "pixel_cg_to_shop":
			_after_map_transition()
	else:
		match context_id:
			"sell_sword", "talk_barton", "talk_toby":
				_dispatch(context_id)
			"meeting":
				_meeting_read = true
				_try_finish_meeting()
			"ai_line":
				var result: Dictionary = GameState.get_snapshot().get("last_ai_turn", {}) as Dictionary
				_dispatch("confirm_ai_line", {"request_id": int(result.get("request_id", 0))})
			"ending":
				var beat: Dictionary = _current_beat()
				_begin_transition(_first_transition(beat))
	_sync_lock()


func _on_choice_selected(context_id: String, choice_id: String) -> void:
	if context_id == "martha":
		var result: Dictionary = AIService.request_turn("martha", choice_id, GameState.scene_epoch)
		if bool(result.get("ok", false)):
			_ai_request = int(result.get("request_id", 0))
			_ai_epoch = GameState.scene_epoch
			_dialogue.show_waiting("玛莎添了一点热水。")
	elif context_id == "rest":
		var beat: Dictionary = _current_beat()
		for choice: Dictionary in _rows(beat.get("rest_choices")):
			if str(choice.get("rest_choice_id", "")) == choice_id and _dispatch("start_hearth_rest", {"rest_choice_id": choice_id}):
				_special = "rest"
				_special_time = 0.0
				_emit_visual(str(choice.get("visual_cue_id", "")))
				_play_sfx(str(choice.get("audio_cue_id", "")))
				_dialogue.show_lines("rest_line", _rows(choice.get("lines")), 2.0)
				break
	_sync_lock()


func _on_choice_cancelled(_context_id: String) -> void:
	_sync_lock()


func _on_ai_resolved(request_id: int, npc_id: String, response: Dictionary, _source_id: String, _reason_code: String) -> void:
	if request_id != _ai_request or npc_id != "martha" or _ai_epoch != GameState.scene_epoch or GameState.stage_id != "noah_ai_line":
		return
	_ai_request = 0
	var choices_beat: Dictionary = _get_beat("loop_2_martha_turn")
	var portraits: Dictionary = choices_beat.get("emotion_portrait_ids", {}) as Dictionary
	var lines: Array[Dictionary] = [{"speaker_id": "martha", "portrait_id": str(portraits.get(str(response.get("emotion", "")), "martha_calm")), "text": str(response.get("dialogue", ""))}]
	lines.append_array(_rows(_current_beat().get("lines")))
	_dialogue.show_lines("ai_line", lines)
	_sync_lock()


func _on_ai_cancelled(request_id: int, _reason_code: String) -> void:
	if request_id == _ai_request:
		_ai_request = 0
		_dialogue.close()
		_sync_lock()


func _try_inspect(inspectable_id: String) -> void:
	var item: Dictionary = _inspectables[inspectable_id] as Dictionary
	if str(item.get("map_id", "")) != GameState.map_id:
		return
	for variant: Dictionary in _rows(item.get("variants")):
		var stages: Array = variant.get("stage_ids", []) as Array
		var loops: Array = variant.get("loop_indices", []) as Array
		if not stages.has(GameState.stage_id) or not loops.has(float(LoopManager.loop_index)) or str(variant.get("protagonist_id", "")) != GameState.protagonist_id or not _requirements_met(variant):
			continue
		var key: String = inspectable_id + ":" + GameState.protagonist_id
		if str(variant.get("repeat_policy_id", "")) == "once_per_loop_and_protagonist" and not _mark_once(key):
			return
		for cue: Variant in variant.get("visual_cue_ids", []) as Array:
			_emit_visual(str(cue))
		_hide_bark()
		_dialogue.show_lines("inspect", _rows(variant.get("lines")))
		_sync_lock()
		return


func _tick_barks(delta_sec: float, allowed: bool, actor: Node2D) -> void:
	_bark_cooldown = maxf(0.0, _bark_cooldown - delta_sec)
	if not allowed or not is_instance_valid(actor) or int(_rules.get("max_simultaneous_barks", 1)) < 1:
		_hide_bark()
		return
	if _bark_time > 0.0:
		_bark_time -= delta_sec
		if _bark_time > 0.0 and is_instance_valid(_bark_anchor):
			_dialogue.show_bark(_bark_text, _bark_anchor.get_global_transform_with_canvas().origin)
			return
		_hide_bark()
	if _bark_cooldown > 0.0 or not GameState.map_ready:
		return
	var best: Dictionary = {}
	var distance: float = INF
	for bark: Dictionary in _barks:
		if str(bark.get("map_id", "")) != GameState.map_id or int(bark.get("loop_index", 0)) != LoopManager.loop_index or str(bark.get("time_of_day", "")) != GameState.time_of_day or str(bark.get("weather_id", "")) != GameState.weather_id:
			continue
		var stages: Array = bark.get("stage_ids", []) as Array
		var id: String = str(bark.get("bark_id", ""))
		var bark_key: String = "%s:%s" % [LoopManager.loop_index, id]
		var npc: String = str(bark.get("npc_id", ""))
		var anchor: Node2D = _anchors.get(npc) as Node2D
		if not stages.has(GameState.stage_id) or not is_instance_valid(anchor) or int(_bark_count.get(bark_key, 0)) >= int(bark.get("max_plays_per_loop", 1)):
			continue
		var length: float = actor.global_position.distance_to(anchor.global_position)
		if length > float(bark.get("radius_px", 36.0)):
			continue
		if length < distance - 0.0001 or (is_equal_approx(length, distance) and id < str(best.get("bark_id", ""))):
			best = bark
			distance = length
			_bark_anchor = anchor
	if not best.is_empty():
		var key: String = "%s:%s" % [LoopManager.loop_index, best.get("bark_id", "")]
		_bark_count[key] = int(_bark_count.get(key, 0)) + 1
		_bark_text = str(best.get("text", "")).left(int(_rules.get("bark_max_chars", 10)))
		_bark_time = float(best.get("display_sec", 1.6))
		_bark_cooldown = maxf(2.5, float(_rules.get("bark_global_cooldown_sec", 2.5)))
		_dialogue.show_bark(_bark_text, _bark_anchor.get_global_transform_with_canvas().origin)


func _hide_bark() -> void:
	_bark_time = 0.0
	_bark_anchor = null
	_dialogue.hide_bark()


func _play_beat(beat: Dictionary, context_id: String, timed_sec: float = 0.0) -> void:
	_hide_bark()
	for cue: Variant in beat.get("visual_cue_ids", []) as Array:
		_emit_visual(str(cue))
	for cue: Dictionary in _rows(beat.get("sound_cues")):
		var id: String = str(cue.get("cue_id", ""))
		if _previous_transition_cues.has(id):
			_beat_heard["%s:%s" % [id, float(cue.get("at_sec", 0.0))]] = true
	_previous_transition_cues.clear()
	_emit_cues(beat, 0.0, _beat_heard)
	var lines: Array[Dictionary] = _rows(beat.get("lines"))
	if lines.is_empty():
		for reference: Dictionary in _rows(beat.get("dialogue_refs")):
			var dialogue: Dictionary = AIService.get_mock_dialogue_by_id(str(reference.get("npc_id", "")), LoopManager.loop_index, str(reference.get("dialogue_id", "")))
			lines.append_array(_rows(dialogue.get("lines")))
	_dialogue.show_lines(context_id, lines, timed_sec)
	_sync_lock()


func _current_beat() -> Dictionary:
	if GameState.act1_active:
		return GameState.get_act1_beat()
	for beat: Dictionary in _beats:
		if int(beat.get("loop_index", 0)) == LoopManager.loop_index and str(beat.get("stage_id", "")) == GameState.stage_id:
			return beat
	return {}


func _get_beat(beat_id: String) -> Dictionary:
	for beat: Dictionary in _beats:
		if str(beat.get("beat_id", "")) == beat_id:
			return beat
	return {}


func _requirements_met(data: Dictionary) -> bool:
	var expected: Dictionary = data.get("required_truth_flags", {}) as Dictionary
	var actual: Dictionary = GameState.truth_flags
	for flag: Variant in expected:
		if actual.get(flag) != expected.get(flag):
			return false
	for tag: Variant in data.get("required_world_event_tags", []) as Array:
		if not WorldMemory.has_world_event(str(tag)):
			return false
	for id: Variant in data.get("required_entry_ids", []) as Array:
		if not WorldMemory.has_clue(str(id)):
			return false
	return true


func _dispatch(action_id: String, payload: Dictionary = {}) -> bool:
	return bool(GameState.dispatch_action(action_id, payload, GameState.scene_epoch).get("ok", false))


func _first_transition(beat: Dictionary) -> String:
	var ids: Array = beat.get("transition_ids", []) as Array
	return str(ids[0]) if not ids.is_empty() else ""


func _mark_once(id: String) -> bool:
	var key: String = "%s:%s" % [LoopManager.loop_index, id]
	if _once.has(key):
		return false
	_once[key] = true
	return true


func _rows(value: Variant) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if value is Array:
		for item: Variant in value:
			if item is Dictionary:
				rows.append(item as Dictionary)
	return rows


func _joined_text(lines: Array[Dictionary]) -> String:
	var text_parts := PackedStringArray()
	for line: Dictionary in lines:
		text_parts.append(str(line.get("text", "")))
	return "\n".join(text_parts)


func _emit_cues(track: Dictionary, elapsed: float, consumed: Dictionary, until_exclusive: float = INF) -> void:
	for cue: Dictionary in _rows(track.get("sound_cues")):
		var at: float = float(cue.get("at_sec", 0.0))
		var id: String = str(cue.get("cue_id", ""))
		var key: String = "%s:%s" % [id, at]
		if at <= elapsed + 0.0001 and at < until_exclusive and not consumed.has(key):
			consumed[key] = true
			_play_sfx(id)


func _play_sfx(cue_id: String) -> void:
	var audio: Node = get_node_or_null("/root/AudioManager")
	if not cue_id.is_empty() and audio != null and audio.has_method("play_sfx"):
		audio.call("play_sfx", cue_id)


func _emit_visual(cue_id: String) -> void:
	if not cue_id.is_empty():
		visual_cue_requested.emit(cue_id)


func _shake(strength: String) -> void:
	if not is_instance_valid(_camera_shake):
		return
	match strength:
		"heavy":
			_camera_shake.shake_heavy()
		"medium":
			_camera_shake.shake_medium()
		_:
			_camera_shake.shake_light()


func _sync_lock() -> void:
	var next: bool = not _track.is_empty() or not _special.is_empty() or _mount_epoch >= 0 or _dialogue.is_open() or GameState.stage_id in ["noah_meeting", "mvp_complete"]
	if next != _locked:
		_locked = next
		input_lock_changed.emit(_locked)
