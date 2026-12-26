extends CanvasLayer

@onready var _hud_root: Control = $HudRoot
@onready var _day_label: Label = $HudRoot/TopLeftPanel/Margin/VBox/HeaderRow/DayLabel
@onready var _loop_label: Label = $HudRoot/TopLeftPanel/Margin/VBox/HeaderRow/LoopLabel
@onready var _profile_label: Label = $HudRoot/TopLeftPanel/Margin/VBox/ProfileRow/ProfileNameLabel
@onready var _portrait_rect: TextureRect = $HudRoot/TopLeftPanel/Margin/VBox/ProfileRow/PortraitFrame/PortraitTexture
@onready var _meter_container: VBoxContainer = $HudRoot/TopLeftPanel/Margin/VBox/MeterContainer
@onready var _meter_title: Label = $HudRoot/TopLeftPanel/Margin/VBox/MeterContainer/MeterTitleLabel
@onready var _bar_bg: ColorRect = $HudRoot/TopLeftPanel/Margin/VBox/MeterContainer/BarTrack
@onready var _bar_fill: ColorRect = $HudRoot/TopLeftPanel/Margin/VBox/MeterContainer/BarTrack/ValueFill
@onready var _bar_floor: ColorRect = $HudRoot/TopLeftPanel/Margin/VBox/MeterContainer/BarTrack/FloorFill
@onready var _resource_label: Label = $HudRoot/TopLeftPanel/Margin/VBox/ResourceLabel
@onready var _map_name_label: Label = $HudRoot/TopRightPanel/Margin/VBox/MapNameLabel
@onready var _interact_prompt: PanelContainer = $HudRoot/InteractPrompt
@onready var _interact_label: Label = $HudRoot/InteractPrompt/Margin/InteractLabel
@onready var _toast_label: Label = $HudRoot/ToastLabel
@onready var _pause_overlay: ColorRect = $PauseOverlay

var _toast_timer: float = 0.0
var _loaded_portrait_id: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_interact_prompt.visible = false
	_pause_overlay.visible = false
	_toast_label.visible = false

	GameState.state_changed.connect(_on_game_state_changed)
	GameState.stage_changed.connect(_on_stage_changed)
	GameState.truth_flags_changed.connect(_on_truth_flags_changed)
	refresh_display()


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_timer <= 0.0:
			_toast_label.visible = false


func set_interact_prompt(interact_id: String, display_label: String) -> void:
	if interact_id.is_empty():
		_interact_prompt.visible = false
		return
	_interact_label.text = "[E] %s" % display_label
	_interact_prompt.visible = true


func show_toast(message: String, duration_sec: float = 2.0) -> void:
	_toast_label.text = message
	_toast_label.visible = true
	_toast_timer = duration_sec


func set_paused_visible(is_paused: bool) -> void:
	_pause_overlay.visible = is_paused


func refresh_display() -> void:
	var metrics: Dictionary = GameState.get_display_metrics()
	if metrics.is_empty():
		_hud_root.visible = false
		return
	_hud_root.visible = true

	# Day & strictly gated Loop Count
	if metrics.has("day_index"):
		var day_m: Dictionary = metrics["day_index"] as Dictionary
		_day_label.text = "%s %d" % [str(day_m.get("label", "Day")), int(day_m.get("value", 1))]
	else:
		_day_label.text = ""

	if metrics.has("loop_count"):
		var loop_m: Dictionary = metrics["loop_count"] as Dictionary
		_loop_label.text = "%s %d" % [str(loop_m.get("label", "")), int(loop_m.get("value", 1))]
		_loop_label.visible = true
	else:
		_loop_label.text = ""
		_loop_label.visible = false

	# Public non-spoiler character profile & Nearest pixel portrait
	var profile: Dictionary = GameState.get_public_profile(GameState.protagonist_id)
	_profile_label.text = str(profile.get("display_name", ""))
	var portrait_id: String = str(profile.get("default_portrait_id", ""))
	_update_portrait(portrait_id)

	# Dual-layer meter projection (Erin's stamina/erosion OR Noah's fatigue/detachment)
	if metrics.has("curse_erosion"):
		var m: Dictionary = metrics["curse_erosion"] as Dictionary
		var label_text: String = str(m.get("label", ""))
		var val: int = int(m.get("value", 0))
		var floor_val: int = int(m.get("floor_value", 0))
		var style_id: String = str(m.get("style_id", "warm_stamina"))
		_meter_container.visible = true
		_meter_title.text = "%s %d/100" % [label_text, val]
		_render_meter_bar(val, floor_val, style_id)
	elif metrics.has("loop_fatigue"):
		var m: Dictionary = metrics["loop_fatigue"] as Dictionary
		var label_text: String = str(m.get("label", ""))
		var val: int = int(m.get("value", 0))
		_meter_container.visible = true
		_meter_title.text = "%s %d/100" % [label_text, val]
		_render_meter_bar(val, 0, "plain")
	else:
		_meter_container.visible = false

	# Resources strictly from display metrics
	var parts: Array[String] = []
	if metrics.has("shop_gold"):
		var gm: Dictionary = metrics["shop_gold"] as Dictionary
		parts.append("%s %d" % [str(gm.get("label", "")), int(gm.get("value", 0))])
	if metrics.has("shop_materials"):
		var sm: Dictionary = metrics["shop_materials"] as Dictionary
		var mat_dict: Dictionary = sm.get("value", {}) as Dictionary
		parts.append("%s 矿:%d" % [str(sm.get("label", "")), int(mat_dict.get("iron_ore", 0))])
	if metrics.has("noah_materials"):
		var nm: Dictionary = metrics["noah_materials"] as Dictionary
		var nmat_dict: Dictionary = nm.get("value", {}) as Dictionary
		parts.append("%s 矿:%d 草:%d" % [str(nm.get("label", "")), int(nmat_dict.get("iron_ore", 0)), int(nmat_dict.get("mist_herb", 0))])
	if metrics.has("loop_memory_score"):
		var mem: Dictionary = metrics["loop_memory_score"] as Dictionary
		parts.append("%s %d/3" % [str(mem.get("label", "")), int(mem.get("value", 0))])
	_resource_label.text = "  ".join(parts)

	# Map display name
	var bundle: Dictionary = GameState.get_content_bundle()
	var mvp: Dictionary = bundle.get("mvp_content", {}) as Dictionary
	var maps: Dictionary = mvp.get("maps", {}) as Dictionary
	var map_info: Dictionary = maps.get(GameState.map_id, {}) as Dictionary
	_map_name_label.text = str(map_info.get("display_name", GameState.map_id))


func _render_meter_bar(value: int, floor_value: int, style_id: String) -> void:
	var max_width: float = 112.0
	var val_ratio: float = clampf(float(value) / 100.0, 0.0, 1.0)
	var floor_ratio: float = clampf(float(floor_value) / 100.0, 0.0, 1.0)
	_bar_fill.size.x = roundf(max_width * val_ratio)
	_bar_floor.size.x = roundf(max_width * floor_ratio)
	_bar_floor.visible = floor_value > 0

	if style_id == "ember_erosion":
		# Unlocked dark charcoal + ember bar
		_bar_bg.color = Color(0.14, 0.09, 0.10, 1.0)
		_bar_fill.color = Color(0.82, 0.25, 0.16, 1.0)
		_bar_floor.color = Color(0.36, 0.13, 0.14, 1.0)
	elif style_id == "warm_stamina":
		# Locked warm stamina bar with lighter solid floor band
		_bar_bg.color = Color(0.20, 0.14, 0.11, 1.0)
		_bar_fill.color = Color(0.90, 0.58, 0.26, 1.0)
		_bar_floor.color = Color(0.97, 0.84, 0.62, 1.0)
	else:
		# Noah's plain bar
		_bar_bg.color = Color(0.14, 0.17, 0.22, 1.0)
		_bar_fill.color = Color(0.42, 0.64, 0.84, 1.0)
		_bar_floor.color = Color(0.65, 0.78, 0.90, 1.0)


func _update_portrait(portrait_id: String) -> void:
	if portrait_id == _loaded_portrait_id:
		return
	_loaded_portrait_id = portrait_id
	if portrait_id.is_empty():
		_portrait_rect.texture = null
		return
	var path: String = "res://assets/portraits/%s.png" % portrait_id
	if ResourceLoader.exists(path):
		var tex: Resource = load(path)
		if tex is Texture2D:
			_portrait_rect.texture = tex as Texture2D
			return
	_portrait_rect.texture = null


func _on_game_state_changed(_revision: int) -> void:
	refresh_display()


func _on_stage_changed(_prev: String, _next: String) -> void:
	refresh_display()


func _on_truth_flags_changed(_flags: Dictionary) -> void:
	refresh_display()
