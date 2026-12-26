extends CanvasLayer

@onready var _hud_root: Control = $HudRoot
@onready var _day_label: Label = $HudRoot/TopLeftPanel/Margin/VBox/HeaderRow/DayLabel
@onready var _loop_label: Label = $HudRoot/TopLeftPanel/Margin/VBox/HeaderRow/LoopLabel
@onready var _profile_label: Label = $HudRoot/TopLeftPanel/Margin/VBox/ProfileRow/ProfileNameLabel
@onready var _portrait_rect: TextureRect = $HudRoot/TopLeftPanel/Margin/VBox/ProfileRow/PortraitFrame/PortraitTexture
@onready var _meter_container: VBoxContainer = $HudRoot/TopLeftPanel/Margin/VBox/MeterContainer
@onready var _meter_title: Label = $HudRoot/TopLeftPanel/Margin/VBox/MeterContainer/MeterHeader/MeterTitleLabel
@onready var _meter_hint: Label = $HudRoot/TopLeftPanel/Margin/VBox/MeterContainer/MeterHeader/MeterHintLabel
@onready var _bar_bg: ColorRect = $HudRoot/TopLeftPanel/Margin/VBox/MeterContainer/BarTrack
@onready var _bar_fill: ColorRect = $HudRoot/TopLeftPanel/Margin/VBox/MeterContainer/BarTrack/ValueFill
@onready var _bar_floor: ColorRect = $HudRoot/TopLeftPanel/Margin/VBox/MeterContainer/BarTrack/FloorFill
@onready var _gold_value_label: Label = $HudRoot/TopLeftPanel/Margin/VBox/ResourceRow/GoldValue
@onready var _ore_value_label: Label = $HudRoot/TopLeftPanel/Margin/VBox/ResourceRow/OreValue
@onready var _sword_badge: HBoxContainer = $HudRoot/TopLeftPanel/Margin/VBox/ResourceRow/SwordBadge
@onready var _sword_label: Label = $HudRoot/TopLeftPanel/Margin/VBox/ResourceRow/SwordBadge/SwordValue
@onready var _noah_res_label: Label = $HudRoot/TopLeftPanel/Margin/VBox/NoahResourceLabel
@onready var _erin_res_row: HBoxContainer = $HudRoot/TopLeftPanel/Margin/VBox/ResourceRow
@onready var _map_name_label: Label = $HudRoot/TopRightPanel/Margin/VBox/MapNameLabel
@onready var _objective_label: Label = $HudRoot/TopRightPanel/Margin/VBox/ObjectiveLabel
@onready var _interact_prompt: PanelContainer = $HudRoot/InteractPrompt
@onready var _interact_label: Label = $HudRoot/InteractPrompt/Margin/InteractLabel
@onready var _toast_label: Label = $HudRoot/ToastLabel
@onready var _pause_overlay: ColorRect = $PauseOverlay

var _toast_timer: float = 0.0
var _presentation_has_meter: bool = false


func use_presentation_meter() -> void:
	_presentation_has_meter = true
	_meter_container.hide()
	(_day_label.get_parent() as Control).hide()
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
	_interact_label.text = "[E / Space] %s" % display_label
	_interact_prompt.visible = true


func show_toast(message: String, duration_sec: float = 2.4) -> void:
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

	# Day & strictly gated Loop Count (never shown when knows_time_loop == false)
	if metrics.has("day_index"):
		var day_m: Dictionary = metrics["day_index"] as Dictionary
		_day_label.text = "%s %d" % [str(day_m.get("label", "Day")), int(day_m.get("value", 1))]
	else:
		_day_label.text = ""

	if metrics.has("loop_count"):
		var loop_m: Dictionary = metrics["loop_count"] as Dictionary
		var loop_title: String = "回溯 #" if GameState.act1_active else str(loop_m.get("label", "")) + " "
		_loop_label.text = "%s%d" % [loop_title, int(loop_m.get("value", 1))]
		_loop_label.visible = true
	else:
		_loop_label.text = ""
		_loop_label.visible = false

	# Public non-spoiler profile & Nearest pixel portrait
	var profile: Dictionary = GameState.get_public_profile(GameState.protagonist_id)
	_profile_label.text = str(profile.get("display_name", ""))
	_update_portrait(str(profile.get("default_portrait_id", "")))

	# Dual-layer meter projection strictly via GameState.get_display_metrics()
	var bundle: Dictionary = GameState.get_content_bundle()
	var mvp_cfg: Dictionary = bundle.get("mvp_content", {}) as Dictionary
	var metrics_cfg: Dictionary = mvp_cfg.get("display_metrics", {}) as Dictionary

	if metrics.has("curse_erosion"):
		var m: Dictionary = metrics["curse_erosion"] as Dictionary
		var label_text: String = str(m.get("label", ""))
		var val: int = int(m.get("value", 0))
		var floor_val: int = int(m.get("floor_value", 0))
		var style_id: String = str(m.get("style_id", "warm_stamina"))
		var curse_cfg: Dictionary = metrics_cfg.get("curse_erosion", {}) as Dictionary
		_meter_container.visible = true
		_meter_title.text = "%s %d/100" % [label_text, val]
		_meter_hint.text = str(curse_cfg.get("unlocked_tooltip", "")) if style_id == "ember_erosion" else str(curse_cfg.get("locked_tooltip", "旧伤劳损"))
		_render_meter_bar(val, floor_val, style_id)
	elif metrics.has("loop_fatigue"):
		var m: Dictionary = metrics["loop_fatigue"] as Dictionary
		var label_text: String = str(m.get("label", ""))
		var val: int = int(m.get("value", 0))
		var fatigue_cfg: Dictionary = metrics_cfg.get("loop_fatigue", {}) as Dictionary
		var knows_loop: bool = bool(GameState.truth_flags.get("knows_time_loop", false))
		_meter_container.visible = true
		_meter_title.text = "%s %d/100" % [label_text, val]
		_meter_hint.text = str(fatigue_cfg.get("unlocked_tooltip", "")) if knows_loop else str(fatigue_cfg.get("locked_tooltip", "失眠"))
		_render_meter_bar(val, 0, "plain")
	else:
		_meter_container.visible = false
	if _presentation_has_meter:
		_meter_container.hide()

	# Perspective-specific resources
	if GameState.protagonist_id == "erin":
		_erin_res_row.visible = true
		_noah_res_label.visible = false
		var gold_m: Dictionary = metrics.get("shop_gold", {}) as Dictionary
		var mat_m: Dictionary = metrics.get("shop_materials", {}) as Dictionary
		var mat_dict: Dictionary = mat_m.get("value", {}) as Dictionary
		_gold_value_label.text = "%d" % int(gold_m.get("value", 0))
		_ore_value_label.text = "%d" % int(mat_dict.get("iron_ore", 0))
		var has_sword: bool = (GameState.sword_owner_id == "shop")
		_sword_badge.visible = has_sword
		if has_sword:
			_sword_label.text = "无名铁剑(%d★)" % maxi(0, GameState.sword_quality)
	else:
		_erin_res_row.visible = false
		_noah_res_label.visible = true
		var parts: Array[String] = []
		if metrics.has("noah_materials"):
			var nm: Dictionary = metrics["noah_materials"] as Dictionary
			var nd: Dictionary = nm.get("value", {}) as Dictionary
			parts.append("%s 矿:%d 草:%d" % [str(nm.get("label", "")), int(nd.get("iron_ore", 0)), int(nd.get("mist_herb", 0))])
		if metrics.has("loop_memory_score"):
			var mem: Dictionary = metrics["loop_memory_score"] as Dictionary
			parts.append("%s %d/3" % [str(mem.get("label", "")), int(mem.get("value", 0))])
		_noah_res_label.text = "  ".join(parts)

	# Map display name & stage objective (100% spoiler-free)
	var maps_cfg: Dictionary = mvp_cfg.get("maps", {}) as Dictionary
	var map_info: Dictionary = maps_cfg.get(GameState.map_id, {}) as Dictionary
	_map_name_label.text = str(map_info.get("display_name", GameState.map_id))
	if GameState.act1_active:
		var area: String = "谷外围 · 猎人营地" if GameState.map_id == "hunter_camp" else _map_name_label.text
		_map_name_label.text = "%s · %s" % [area, str(GameState.get_calendar_profile().get("display_name", ""))]
	_objective_label.text = _get_stage_objective(GameState.stage_id)


func _get_stage_objective(stage: String) -> String:
	if GameState.act1_active:
		if GameState.act1_finished:
			return "第一幕 完"
		var objective: String = str(GameState.get_act1_beat().get("objective", ""))
		if stage == "act1_restock":
			return "目标：找巴顿购入两块铁矿。当前单价 %d 枚。" % GameState.get_act1_ore_price()
		if stage == "act1_boss":
			return "%s   体力 %d/30" % [objective, GameState.noah_hp]
		return "目标：" + objective if not objective.is_empty() else ""
	match stage:
		"erin_forge":
			return "目标：前往铁砧锻造「无名铁剑」"
		"erin_sell":
			return "目标：前往柜台交付给巴顿"
		"erin_close":
			if GameState.is_closing_shop:
				return "正在落栓打烊..."
			return "目标：前往木门门闩处打烊"
		"noah_barton":
			return "黄昏街道 · 诺亚视角（M3 预演）"
		_:
			return "WASD 移动 | E 交互 | Esc 暂停"


func _render_meter_bar(value: int, floor_value: int, style_id: String) -> void:
	var max_width: float = 128.0
	var val_ratio: float = clampf(float(value) / 100.0, 0.0, 1.0)
	var floor_ratio: float = clampf(float(floor_value) / 100.0, 0.0, 1.0)
	_bar_fill.size.x = roundf(max_width * val_ratio)
	_bar_floor.size.x = roundf(max_width * floor_ratio)
	_bar_floor.visible = floor_value > 0

	if style_id == "ember_erosion":
		_bar_bg.color = Color(0.14, 0.08, 0.09, 1.0)
		_bar_fill.color = Color(0.84, 0.24, 0.16, 1.0)
		_bar_floor.color = Color(0.38, 0.12, 0.14, 1.0)
		_meter_title.modulate = Color(1.0, 0.56, 0.44, 1.0)
	elif style_id == "warm_stamina":
		_bar_bg.color = Color(0.20, 0.14, 0.11, 1.0)
		_bar_fill.color = Color(0.90, 0.56, 0.24, 1.0)
		_bar_floor.color = Color(0.98, 0.85, 0.60, 1.0)
		_meter_title.modulate = Color(1.0, 0.93, 0.82, 1.0)
	else:
		_bar_bg.color = Color(0.14, 0.17, 0.22, 1.0)
		_bar_fill.color = Color(0.42, 0.64, 0.84, 1.0)
		_bar_floor.color = Color(0.65, 0.78, 0.90, 1.0)
		_meter_title.modulate = Color(0.88, 0.94, 1.0, 1.0)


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
