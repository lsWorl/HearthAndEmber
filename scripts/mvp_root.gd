extends Node2D

const DirectorScript = preload("res://scripts/presentation/PresentationDirector.gd")
const OverlayScript = preload("res://scripts/presentation/TransitionOverlay.gd")
const DialogueScript = preload("res://scripts/presentation/PixelDialogueUI.gd")
const PresentationHudScript = preload("res://scripts/presentation/DisguisedHUD.gd")
const BossScene: PackedScene = preload("res://scenes/dungeon/MistTideLord.tscn")
const BossScript = preload("res://scenes/dungeon/MistTideLord.gd")

const MAP_SCENE_PATHS: Dictionary = {
	"hunter_camp": "res://scenes/camp/HunterCamp.tscn",
	"hearth_shop": "res://scenes/shop/WeaponShop.tscn",
	"town_street": "res://scenes/town/TownStreet.tscn",
	"graywood": "res://scenes/dungeon/MistyForest.tscn",
}

const ACTOR_SCENE_PATHS: Dictionary = {
	"erin": "res://scenes/entities/PlayerElina.tscn",
	"noah": "res://scenes/actors/noah.tscn",
}

@onready var _map_container: Node2D = $MapContainer
@onready var _actor_layer: Node2D = $ActorLayer
@onready var _pixel_camera: Camera2D = $PixelCamera
@onready var _camera_shake: CameraShake = $PixelCamera/CameraShake
@onready var _hud: CanvasLayer = $ShopHUD
@onready var _forge_minigame: CanvasLayer = $ForgeMinigame
@onready var _title_screen: CanvasLayer = $TitleScreen
@onready var _pause_overlay: CanvasLayer = $PauseOverlay

var _presentation: DirectorScript = null
var _presentation_overlay: OverlayScript = null
var _presentation_dialogue: DialogueScript = null
var _presentation_hud: PresentationHudScript = null
var _presentation_wired: bool = false

var _active_map: Node2D = null
var _active_actor: ActorController = null
var _is_paused: bool = false
var _is_window_focused: bool = true
var _awakening_bgm_stopped: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _camera_shake != null:
		_camera_shake.add_to_group("camera_shake")
	_update_pixel_camera()

	if not _wire_presentation():
		push_error("MvpRoot failed to wire PresentationDirector; aborting startup.")
		return

	GameState.stage_changed.connect(_on_stage_changed)
	if _forge_minigame != null and _forge_minigame.has_signal("forge_closed"):
		_forge_minigame.connect("forge_closed", _on_forge_closed)
	if _title_screen != null and _title_screen.has_signal("start_requested"):
		_title_screen.connect("start_requested", _on_title_start_requested)
	if _pause_overlay != null:
		if _pause_overlay.has_signal("resume_requested"):
			_pause_overlay.connect("resume_requested", _on_pause_resume_requested)
		if _pause_overlay.has_signal("return_to_title_requested"):
			_pause_overlay.connect("return_to_title_requested", return_to_title)

	if GameState.stage_id.is_empty():
		_show_title_screen()
	else:
		_set_gameplay_hud_visible(true)
		if _title_screen != null and _title_screen.has_method("close_title"):
			_title_screen.call("close_title")
		_presentation.queue_map_request(GameState.map_id, GameState.spawn_id, GameState.scene_epoch)


func _wire_presentation() -> bool:
	_presentation_overlay = OverlayScript.new()
	_presentation_dialogue = DialogueScript.new()
	_presentation_hud = PresentationHudScript.new()
	_presentation = DirectorScript.new()
	add_child(_presentation_overlay)
	add_child(_presentation_dialogue)
	add_child(_presentation_hud)
	add_child(_presentation)

	if not _presentation.setup(_presentation_overlay, _presentation_dialogue, _camera_shake):
		_teardown_presentation()
		return false

	_presentation.map_mount_allowed.connect(_load_map_and_spawn)
	_presentation.input_lock_changed.connect(_on_presentation_input_lock_changed)
	_presentation.visual_cue_requested.connect(_on_visual_cue_requested)
	GameState.map_requested.connect(_presentation.queue_map_request)

	# Keep legacy ShopHUD resource/objective/prompt widgets below DisguisedHUD.
	if _hud != null:
		_hud.call("use_presentation_meter")
		var remaining_panel: Control = _hud.get_node_or_null("HudRoot/TopLeftPanel") as Control
		if remaining_panel != null:
			remaining_panel.position.y = 166.0

	_presentation_wired = true
	return true


func _teardown_presentation() -> void:
	_presentation_wired = false
	if _presentation != null and is_instance_valid(_presentation):
		if GameState.map_requested.is_connected(_presentation.queue_map_request):
			GameState.map_requested.disconnect(_presentation.queue_map_request)
		var cb_stage := Callable(_presentation, "_on_stage_changed")
		if GameState.stage_changed.is_connected(cb_stage):
			GameState.stage_changed.disconnect(cb_stage)
		var cb_ai_res := Callable(_presentation, "_on_ai_resolved")
		if AIService.turn_resolved.is_connected(cb_ai_res):
			AIService.turn_resolved.disconnect(cb_ai_res)
		var cb_ai_can := Callable(_presentation, "_on_ai_cancelled")
		if AIService.turn_cancelled.is_connected(cb_ai_can):
			AIService.turn_cancelled.disconnect(cb_ai_can)
		if _presentation.map_mount_allowed.is_connected(_load_map_and_spawn):
			_presentation.map_mount_allowed.disconnect(_load_map_and_spawn)
		if _presentation.input_lock_changed.is_connected(_on_presentation_input_lock_changed):
			_presentation.input_lock_changed.disconnect(_on_presentation_input_lock_changed)
		if _presentation.visual_cue_requested.is_connected(_on_visual_cue_requested):
			_presentation.visual_cue_requested.disconnect(_on_visual_cue_requested)
		if _presentation.get_parent() == self:
			remove_child(_presentation)
		_presentation.queue_free()
	_presentation = null

	for node: Node in [_presentation_hud, _presentation_dialogue, _presentation_overlay]:
		if node != null and is_instance_valid(node):
			if node.get_parent() == self:
				remove_child(node)
			node.queue_free()
	_presentation_hud = null
	_presentation_dialogue = null
	_presentation_overlay = null


func _on_presentation_input_lock_changed(locked: bool) -> void:
	if locked and is_instance_valid(_active_actor):
		_active_actor.can_move = false


func _on_visual_cue_requested(cue_id: String) -> void:
	if cue_id == "anvil_strike_flash" and _active_map != null and _active_map.has_method("flash_anvil"):
		_active_map.call("flash_anvil", 0.10)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_is_window_focused = false
		if _presentation != null:
			_presentation.set_suspended(_is_paused or not _is_window_focused)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_is_window_focused = true
		if _presentation != null:
			_presentation.set_suspended(_is_paused or not _is_window_focused)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F11:
		var window: Window = get_window()
		window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not _presentation_wired or _presentation == null:
		return

	if _is_title_open():
		return

	if event.is_action_pressed("pause"):
		_set_paused(not _is_paused)
		get_viewport().set_input_as_handled()
		return

	if _is_paused:
		return

	if _presentation.is_input_locked():
		_presentation.handle_input(event)
		get_viewport().set_input_as_handled()
		return

	if _forge_minigame != null and bool(_forge_minigame.call("is_open")):
		return

	if event.is_action_pressed("interact") or event.is_action_pressed("confirm"):
		if _handle_interact_input():
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _presentation_wired or _presentation == null or _presentation_hud == null:
		return

	if _is_title_open():
		_presentation.set_suspended(true)
		return

	var suspended: bool = _is_paused or not _is_window_focused
	_presentation.set_suspended(suspended)
	var presentation_delta: float = 0.0 if suspended else delta / maxf(Engine.time_scale, 0.01)
	var external_modal: bool = _forge_minigame != null and bool(_forge_minigame.call("is_open"))
	var stage_roam: bool = _is_free_roam_stage(GameState.stage_id)
	var can_move: bool = (
		not suspended and not external_modal and stage_roam
		and GameState.map_ready and not GameState.is_closing_shop
		and GameState.forge_state.is_empty() and not _presentation.is_input_locked()
	)

	# Advance PresentationDirector before GameState to keep critical frame order deterministic.
	_presentation.tick(presentation_delta, can_move, _active_actor)
	can_move = can_move and not _presentation.is_input_locked()
	if is_instance_valid(_active_actor):
		_active_actor.can_move = can_move

	var gameplay_delta: float = presentation_delta if GameState.map_ready else 0.0
	GameState.advance_gameplay(gameplay_delta, can_move)

	# Rewind beat 3 audio fade-out at 1.10s per POLISH_SPEC §6
	if GameState.stage_id == "noah_awakening" and not _awakening_bgm_stopped and GameState.story_elapsed_sec >= 1.1:
		_awakening_bgm_stopped = true
		var am: Node = get_node_or_null("/root/AudioManager")
		if am != null and am.has_method("stop_bgm"):
			am.call("stop_bgm", 0.30)

	_presentation_hud.set_curtain_active(GameState.stage_id == "noah_awakening")
	_presentation_hud.tick(presentation_delta)
	_update_pixel_camera()


func _update_pixel_camera() -> void:
	if _pixel_camera == null:
		return
	_pixel_camera.position = Vector2(240.0, 135.0)


func start_play_from_title() -> void:
	if _title_screen != null and _title_screen.has_method("close_title"):
		_title_screen.call("close_title")
	_start_playthrough(false)


func return_to_title() -> void:
	_set_paused(false)
	_clear_active_map_and_actor()
	if _forge_minigame != null and bool(_forge_minigame.call("is_open")) and _forge_minigame.has_method("close_forge"):
		_forge_minigame.call("close_forge")
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null:
		if am.has_method("set_bus_offset_db"):
			am.call("set_bus_offset_db", &"music", 0.0, 0.05)
			am.call("set_bus_offset_db", &"ambience", 0.0, 0.05)
		if am.has_method("set_scene_epoch"):
			am.call("set_scene_epoch", 0)
	_teardown_presentation()
	GameState._reset_for_tests()
	_awakening_bgm_stopped = false
	_wire_presentation()
	_show_title_screen()


func set_paused_for_test(paused: bool) -> void:
	_set_paused(paused)


func get_active_map_count() -> int:
	return _map_container.get_child_count()


func get_active_map_node() -> Node2D:
	return _active_map


func get_active_actor() -> ActorController:
	return _active_actor


func get_presentation() -> Node:
	return _presentation


func get_presentation_overlay() -> Node:
	return _presentation_overlay


func get_presentation_dialogue() -> Node:
	return _presentation_dialogue


func get_presentation_hud() -> Node:
	return _presentation_hud


func get_title_screen() -> CanvasLayer:
	return _title_screen


func get_pause_overlay() -> CanvasLayer:
	return _pause_overlay


func _is_title_open() -> bool:
	return _title_screen != null and bool(_title_screen.call("is_open"))


func _show_title_screen() -> void:
	_set_gameplay_hud_visible(false)
	if _title_screen != null and _title_screen.has_method("open_title"):
		_title_screen.call("open_title")


func _set_gameplay_hud_visible(vis: bool) -> void:
	if _hud != null:
		_hud.visible = vis
	if _presentation_hud != null:
		_presentation_hud.visible = vis


func _on_title_start_requested() -> void:
	_start_playthrough(true)


func _start_playthrough(use_act1: bool) -> void:
	_set_gameplay_hud_visible(true)
	if _hud != null and _hud.has_method("refresh_display"):
		_hud.call("refresh_display")
	if GameState.stage_id.is_empty():
		var result: Dictionary = GameState.start_new_game(use_act1)
		if not bool(result.get("ok", false)):
			_show_title_screen()
			push_error("Unable to start game: " + str(result.get("error_code", "")))


func _on_pause_resume_requested() -> void:
	_set_paused(false)


func _on_stage_changed(_previous_stage_id: String, next_stage_id: String) -> void:
	if not is_inside_tree():
		return
	if _hud != null and _hud.has_method("refresh_display"):
		_hud.call("refresh_display")
	var am: Node = get_node_or_null("/root/AudioManager")
	if am == null:
		return
	if next_stage_id == "noah_awakening":
		_awakening_bgm_stopped = false
		if am.has_method("set_bus_offset_db"):
			am.call("set_bus_offset_db", &"music", -24.0, 0.10)
			am.call("set_bus_offset_db", &"ambience", -24.0, 0.10)
	elif next_stage_id == "erin_forge" or next_stage_id == "noah_meeting":
		if am.has_method("set_bus_offset_db"):
			am.call("set_bus_offset_db", &"music", 0.0, 0.25)
			am.call("set_bus_offset_db", &"ambience", 0.0, 0.25)


func _clear_active_map_and_actor() -> void:
	for child: Node in _map_container.get_children():
		_map_container.remove_child(child)
		child.queue_free()
	_active_map = null

	for actor_child: Node in _actor_layer.get_children():
		_actor_layer.remove_child(actor_child)
		actor_child.queue_free()
	_active_actor = null


func _load_map_and_spawn(map_id: String, spawn_id: String, scene_epoch: int) -> void:
	if scene_epoch != GameState.scene_epoch:
		return

	_clear_active_map_and_actor()

	if not MAP_SCENE_PATHS.has(map_id):
		push_error("Unknown map_id requested: %s" % map_id)
		return

	var map_packed: PackedScene = load(str(MAP_SCENE_PATHS[map_id])) as PackedScene
	if map_packed == null:
		push_error("Failed to load map scene: %s" % str(MAP_SCENE_PATHS[map_id]))
		return

	var map_instance: Node2D = map_packed.instantiate() as Node2D
	_map_container.add_child(map_instance)
	_active_map = map_instance

	var spawn_pos: Vector2 = _find_spawn_position(map_instance, spawn_id)
	var protagonist_id: String = GameState.protagonist_id
	if not ACTOR_SCENE_PATHS.has(protagonist_id):
		protagonist_id = "erin"

	var actor_packed: PackedScene = load(str(ACTOR_SCENE_PATHS[protagonist_id])) as PackedScene
	if actor_packed != null:
		var actor_instance: ActorController = actor_packed.instantiate() as ActorController
		actor_instance.global_position = spawn_pos
		actor_instance.can_move = false
		_actor_layer.add_child(actor_instance)
		_active_actor = actor_instance
		if GameState.act1_active and actor_instance.actor_id == "noah":
			actor_instance.combat_enabled = GameState.stage_id in ["act1_clear_route", "act1_boss"]
		_active_actor.highlighted_interactable_changed.connect(_on_highlighted_interactable_changed)
		_active_actor.enemy_struck.connect(_on_actor_enemy_struck)
		var zones: Array[InteractableZone] = _collect_interactables(map_instance)
		_active_actor.set_interactables(zones)
		if GameState.act1_active and GameState.stage_id == "act1_boss":
			var boss: BossScript = BossScene.instantiate() as BossScript
			boss.position = Vector2(366, 152)
			var boss_config: Dictionary = GameState.get_act1_config("boss") as Dictionary
			boss.setup(_active_actor, scene_epoch, boss_config)
			map_instance.add_child(boss)
			if spawn_id == str(boss_config["retry_spawn_id"]):
				_show_toast("退回林道喘口气，再找它收招的空档。", 3.6)

	if _hud != null and _hud.has_method("set_interact_prompt"):
		_hud.call("set_interact_prompt", "", "")

	if is_instance_valid(_active_actor):
		_active_actor.can_move = false

	var ack: Dictionary = GameState.acknowledge_map(scene_epoch)
	if not bool(ack.get("ok", false)) and not (
		str(ack.get("error_code", "")) == "already_done"
		and GameState.map_ready and GameState.scene_epoch == scene_epoch
	):
		return

	# Bind NPC bark anchors (single authority owned by PresentationDirector)
	if _presentation != null:
		for npc_id: String in ["barton", "martha", "toby"]:
			var anchor: Node2D = _active_map.get_node_or_null("BarkAnchors/" + npc_id) as Node2D
			if anchor == null:
				anchor = _active_map.get_node_or_null("Interactables/npc_" + npc_id) as Node2D
			if anchor != null:
				_presentation.bind_bark_anchor(npc_id, anchor)

	if _active_map.has_signal("npc_proximity_entered"):
		_active_map.connect("npc_proximity_entered", _on_map_npc_proximity_entered)

	# Sync AudioManager epoch, BGM crossfade & map ambience per AUDIO_SYSTEM_SPEC
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null:
		if audio.has_method("set_scene_epoch"):
			audio.call("set_scene_epoch", scene_epoch)
		if audio.has_method("set_bus_offset_db"):
			audio.call("set_bus_offset_db", &"music", 0.0, 0.25)
			audio.call("set_bus_offset_db", &"ambience", 0.0, 0.25)
		if map_id == "hearth_shop":
			var is_rain_reunion: bool = (GameState.weather_id == "rain") or (GameState.stage_id in ["noah_meeting", "noah_martha", "noah_ai_line", "noah_hearth", "mvp_complete"])
			var bgm_id: StringName = &"bgm_rainy_reunion" if is_rain_reunion else &"bgm_shop_warm"
			audio.call("play_bgm", bgm_id, 0.70)
			audio.call("start_ambience", &"sfx_hearth_loop", scene_epoch, 0.25)
		elif map_id == "town_street":
			if GameState.weather_id == "rain":
				audio.call("play_bgm", &"bgm_rainy_reunion", 0.70)
				audio.call("start_ambience", &"sfx_rain_loop", scene_epoch, 0.25)
			else:
				audio.call("play_bgm", &"bgm_shop_warm", 0.70)
		elif map_id in ["graywood", "hunter_camp"]:
			if GameState.weather_id == "rain":
				audio.call("play_bgm", &"bgm_rainy_reunion", 0.70)
				audio.call("start_ambience", &"sfx_rain_loop", scene_epoch, 0.25)
			else:
				audio.call("play_bgm", &"bgm_forest_mist", 0.70)

	if _presentation != null:
		_presentation.map_mount_ack(scene_epoch)


func _on_map_npc_proximity_entered(_npc_id: String, _map_id: String, _radius_px: float) -> void:
	# Proximity signal observed; PresentationDirector._tick_barks is the sole authority for ambient barks.
	pass


func _find_spawn_position(map_node: Node2D, spawn_id: String) -> Vector2:
	var spawns_root: Node = map_node.get_node_or_null("Spawns")
	if spawns_root != null:
		var marker: Node2D = spawns_root.get_node_or_null(spawn_id) as Node2D
		if marker != null:
			return marker.global_position
	push_warning("Spawn marker '%s' not found on map '%s', falling back to center." % [spawn_id, map_node.name])
	return Vector2(240.0, 135.0)


func _collect_interactables(map_node: Node2D) -> Array[InteractableZone]:
	var zones: Array[InteractableZone] = []
	var root: Node = map_node.get_node_or_null("Interactables")
	if root == null:
		return zones
	for child: Node in root.get_children():
		if child is InteractableZone:
			zones.append(child as InteractableZone)
	return zones


func _on_highlighted_interactable_changed(interact_id: String, display_label: String) -> void:
	if _hud != null and _hud.has_method("set_interact_prompt"):
		_hud.call("set_interact_prompt", interact_id, display_label)


func _handle_interact_input() -> bool:
	if not GameState.map_ready or GameState.is_closing_shop or _active_actor == null or not is_instance_valid(_active_actor):
		return false
	var target: InteractableZone = _active_actor.get_highlighted_interactable()
	if target == null:
		return false

	# First dispatch: PresentationDirector owns inspectables, sell/close/barton/toby/martha/hearth_bench & patrol exits.
	if _presentation != null and _presentation.try_interact(target.interact_id):
		return true
	if GameState.act1_active and target.interact_id not in ["forge_anvil", "forest_ore", "forest_herb"]:
		if GameState.stage_id == "act1_clear_route" and target.interact_id == "elite_gate":
			_show_toast("先赶走堵住商路的魔物。")
		return true

	match target.interact_id:
		"forge_anvil":
			if GameState.stage_id == "erin_forge" and _forge_minigame != null:
				_forge_minigame.call("open_forge")
				return true
			if not GameState.act1_active:
				_show_toast("今天的委托剑已经打好了，去柜台交给巴顿吧。")
			return true

		"shop_counter":
			if GameState.stage_id == "erin_forge":
				_show_toast("先去铁砧把巴顿委托的无名铁剑打好吧。")
			elif GameState.stage_id == "erin_close":
				_show_toast("柜台已清点完毕，去木门门闩处打烊吧。")
			return true

		"shop_door_latch":
			if GameState.stage_id == "erin_forge":
				_show_toast("巴顿的委托剑还没打好，现在还不能打烊。")
			elif GameState.stage_id == "erin_sell":
				_show_toast("先把打好的「无名铁剑」在柜台交给巴顿吧。")
			return true

		"weapon_rack":
			_show_toast("木架上整齐摆着几把普通铁剑与备料。")
			return true

		"hearth_bench":
			_show_toast("炉火还旺着，边上留着一块烤得温热的面包。")
			return true

		"shop_entrance":
			if GameState.weather_id == "rain":
				_show_toast("门缝里透出暖炉的光，可以先找托比问问。")
			else:
				_show_toast("木门已经落了闩，今天武器铺打烊了。")
			return true

		"forest_ore", "forest_herb":
			var h_res: Dictionary = GameState.dispatch_action("harvest", {"node_id": target.interact_id}, GameState.scene_epoch)
			if bool(h_res.get("ok", false)):
				var am_h: Node = get_node_or_null("/root/AudioManager")
				if am_h != null:
					var h_cue: StringName = &"ore_chip" if target.interact_id == "forest_ore" else &"herb_pull"
					am_h.call("play_sfx", h_cue, 0.0, GameState.scene_epoch)
				_show_toast("已采集：%s" % target.display_label)
			return true

		"elite_gate":
			var e_res: Dictionary = GameState.dispatch_action("enter_elite", {}, GameState.scene_epoch)
			if not bool(e_res.get("ok", false)):
				_show_toast("深处雾气太浓：请先击败灰雾小怪并采齐矿石与雾叶草。")
			return true

		"street_to_graywood", "graywood_to_street":
			var res: Dictionary = GameState.dispatch_action("use_exit", {"exit_id": target.interact_id}, GameState.scene_epoch)
			if not bool(res.get("ok", false)):
				_show_toast("先和街口的巴顿打个招呼借把剑吧。")
			return true

		_:
			_show_toast("附近没有可执行的交互：%s" % target.display_label)
			return true


func _on_forge_closed(completed: bool) -> void:
	if completed:
		_show_toast("「无名铁剑」已入库，前往柜台交付给巴顿。", 2.6)


func _show_toast(msg: String, duration: float = 2.4) -> void:
	if _hud != null and _hud.has_method("show_toast"):
		_hud.call("show_toast", msg, duration)


func trigger_anvil_strike_juice(is_precision: bool) -> void:
	if _active_map != null and _active_map.has_method("flash_anvil"):
		_active_map.call("flash_anvil", 0.10)
	if _camera_shake != null:
		if is_precision:
			_camera_shake.shake_medium()
		else:
			_camera_shake.shake_light()
	if is_precision:
		var hm: Node = get_node_or_null("/root/HitstopManager")
		if hm != null:
			hm.call("trigger_hitstop", 42.0)


func _on_actor_enemy_struck(enemy: Node, _damage: int, _kb: Vector2) -> void:
	if enemy is BasicEnemy and GameState.stage_id in ["noah_patrol", "act1_clear_route"] and GameState.map_id == "graywood":
		GameState.dispatch_action("hit_basic", {}, GameState.scene_epoch)


func _set_paused(paused: bool) -> void:
	if _is_paused == paused:
		return
	_is_paused = paused
	get_tree().paused = _is_paused
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null and am.has_method("set_playback_paused"):
		am.call("set_playback_paused", _is_paused)
	if _presentation != null:
		_presentation.set_suspended(_is_paused or not _is_window_focused)
	if _pause_overlay != null:
		if _is_paused and _pause_overlay.has_method("open_pause"):
			_pause_overlay.call("open_pause")
		elif not _is_paused and _pause_overlay.has_method("close_pause"):
			_pause_overlay.call("close_pause")
	if _hud != null and _hud.has_method("set_paused_visible"):
		_hud.call("set_paused_visible", false)


func _is_free_roam_stage(stage: String) -> bool:
	if GameState.act1_active:
		return not GameState.act1_finished and stage not in ["act1_sacrifice", "noah_awakening"]
	return stage in [
		"erin_forge",
		"erin_sell",
		"erin_close",
		"noah_barton",
		"noah_patrol",
		"noah_toby",
		"noah_martha",
		"noah_hearth",
	]
