extends CanvasLayer

signal forge_closed(completed: bool)

enum PanelPhase {
	CLOSED,
	SELECT_MODE,
	STRIKING,
	RESULT,
}

const SWEET_LEFT_RATIO: float = (0.60 - 0.25) / 1.20   # 0.291667
const SWEET_RIGHT_RATIO: float = (0.60 + 0.25) / 1.20  # 0.708333

@onready var _backdrop: ColorRect = $Backdrop
@onready var _title_label: Label = $Backdrop/CenterPanel/Margin/VBox/HeaderRow/TitleLabel
@onready var _recipe_label: Label = $Backdrop/CenterPanel/Margin/VBox/RecipeRow/RecipeLabel
@onready var _mode_box: VBoxContainer = $Backdrop/CenterPanel/Margin/VBox/ModeSelectBox
@onready var _btn_normal: Button = $Backdrop/CenterPanel/Margin/VBox/ModeSelectBox/NormalModeBtn
@onready var _btn_forced: Button = $Backdrop/CenterPanel/Margin/VBox/ModeSelectBox/ForcedModeBtn
@onready var _mode_desc: Label = $Backdrop/CenterPanel/Margin/VBox/ModeSelectBox/ModeDescLabel
@onready var _strike_box: VBoxContainer = $Backdrop/CenterPanel/Margin/VBox/StrikeBox
@onready var _bar_track: ColorRect = $Backdrop/CenterPanel/Margin/VBox/StrikeBox/BarTrack
@onready var _sweet_zone: ColorRect = $Backdrop/CenterPanel/Margin/VBox/StrikeBox/BarTrack/SweetZone
@onready var _center_mark: ColorRect = $Backdrop/CenterPanel/Margin/VBox/StrikeBox/BarTrack/CenterMark
@onready var _cursor_rect: ColorRect = $Backdrop/CenterPanel/Margin/VBox/StrikeBox/BarTrack/Cursor
@onready var _gem1: ColorRect = $Backdrop/CenterPanel/Margin/VBox/StrikeBox/StrikeRow/Gem1
@onready var _gem2: ColorRect = $Backdrop/CenterPanel/Margin/VBox/StrikeBox/StrikeRow/Gem2
@onready var _gem3: ColorRect = $Backdrop/CenterPanel/Margin/VBox/StrikeBox/StrikeRow/Gem3
@onready var _feedback_label: Label = $Backdrop/CenterPanel/Margin/VBox/StrikeBox/FeedbackLabel
@onready var _result_box: VBoxContainer = $Backdrop/CenterPanel/Margin/VBox/ResultBox
@onready var _result_title: Label = $Backdrop/CenterPanel/Margin/VBox/ResultBox/ResultTitle
@onready var _result_detail: Label = $Backdrop/CenterPanel/Margin/VBox/ResultBox/ResultDetail
@onready var _footer_hint: Label = $Backdrop/CenterPanel/Margin/VBox/FooterHint

var _phase: PanelPhase = PanelPhase.CLOSED
var _selected_index: int = 0
var _normal_desc: String = ""
var _forced_desc: String = ""
var _output_display_name: String = "无名铁剑"
var _last_hit_count: int = 0
var _feedback_timer: float = 0.0
var _selected_mode_id: String = "normal"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	visible = false
	_btn_normal.pressed.connect(_on_normal_pressed)
	_btn_forced.pressed.connect(_on_forced_pressed)
	GameState.state_changed.connect(_on_game_state_changed)
	GameState.stage_changed.connect(_on_stage_changed)
	_bar_track.resized.connect(_setup_sweet_zone_geometry)
	_setup_sweet_zone_geometry()


func is_open() -> bool:
	return _phase != PanelPhase.CLOSED


func open_forge() -> void:
	if GameState.stage_id != "erin_forge" or not GameState.map_ready:
		return
	_load_weapons_metadata()
	_selected_index = 0
	_selected_mode_id = "normal"
	_last_hit_count = 0
	_phase = PanelPhase.SELECT_MODE
	visible = true
	_refresh_mode_ui()


func close_panel(completed: bool = false) -> void:
	_phase = PanelPhase.CLOSED
	visible = false
	forge_closed.emit(completed)


func _unhandled_input(event: InputEvent) -> void:
	if _phase == PanelPhase.CLOSED or get_tree().paused:
		return

	if _phase == PanelPhase.SELECT_MODE:
		if event.is_action_pressed("move_up") or event.is_action_pressed("move_down"):
			_selected_index = 1 - _selected_index
			_refresh_mode_ui()
			var am: Node = get_node_or_null("/root/AudioManager")
			if am != null:
				am.call("play_sfx", &"ui_click", -2.0, 0)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("confirm"):
			var am: Node = get_node_or_null("/root/AudioManager")
			if am != null:
				am.call("play_sfx", &"ui_click", 0.0, 0)
			_start_selected_mode()
			get_viewport().set_input_as_handled()
	elif _phase == PanelPhase.STRIKING:
		if event.is_action_pressed("confirm"):
			_perform_strike()
			get_viewport().set_input_as_handled()
	elif _phase == PanelPhase.RESULT:
		if event.is_action_pressed("confirm") or event.is_action_pressed("interact"):
			close_panel(true)
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _phase != PanelPhase.STRIKING:
		return
	if _feedback_timer > 0.0:
		_feedback_timer = maxf(0.0, _feedback_timer - delta)
		if _feedback_timer <= 0.0:
			_feedback_label.text = "在金色精准区内按 Space 敲击！"
			_feedback_label.modulate = Color(0.95, 0.88, 0.72, 1.0)

	var fs: Dictionary = GameState.forge_state
	if fs.is_empty():
		return
	var elapsed: float = float(fs.get("elapsed_sec", 0.0))
	_update_cursor_position(elapsed)
	_update_hit_gems(fs.get("hit_window_ids", []) as Array)


func _setup_sweet_zone_geometry() -> void:
	if _sweet_zone == null:
		return
	var span: float = _strike_bar_span()
	var cursor_center: float = _cursor_rect.size.x * 0.5
	var sx: float = roundf(cursor_center + span * SWEET_LEFT_RATIO)
	var sw: float = roundf(cursor_center + span * SWEET_RIGHT_RATIO) - sx
	_sweet_zone.position.x = sx
	_sweet_zone.size.x = sw
	_center_mark.position.x = roundf(cursor_center + span * 0.5 - _center_mark.size.x * 0.5)


func _strike_bar_span() -> float:
	return maxf(0.0, maxf(_bar_track.size.x, _bar_track.custom_minimum_size.x) - _cursor_rect.size.x)


func _update_cursor_position(elapsed_sec: float) -> void:
	# Maps GameState strike windows [1.00±0.25), [2.20±0.25), [3.40±0.25)
	# exactly onto the centered golden sweet zone via a smooth reciprocating wave.
	var norm_x: float = 0.0
	if elapsed_sec < 0.40:
		norm_x = clampf((0.40 - elapsed_sec) / 1.20, 0.0, 1.0)
	else:
		var u: float = (elapsed_sec - 0.40) / 1.20
		var cycle: float = fposmod(u, 2.0)
		norm_x = cycle if cycle <= 1.0 else (2.0 - cycle)
	_cursor_rect.position.x = roundf(clampf(norm_x, 0.0, 1.0) * _strike_bar_span())


func _update_hit_gems(hit_ids: Array) -> void:
	var gems: Array[ColorRect] = [_gem1, _gem2, _gem3]
	for idx: int in range(gems.size()):
		var win_id: int = idx + 1
		if hit_ids.has(win_id):
			gems[idx].color = Color(1.0, 0.82, 0.28, 1.0)
		else:
			gems[idx].color = Color(0.28, 0.22, 0.20, 1.0)


func _load_weapons_metadata() -> void:
	var bundle: Dictionary = GameState.get_content_bundle()
	var weapons: Dictionary = bundle.get("weapons", {}) as Dictionary
	var order: Dictionary = weapons.get("mvp_forge_order", {}) as Dictionary
	var output_id: String = str(order.get("output_item_id", "hearth_sword"))

	var items_var: Variant = weapons.get("items", [])
	if items_var is Array:
		for item_var: Variant in (items_var as Array):
			if item_var is Dictionary and str((item_var as Dictionary).get("item_id", "")) == output_id:
				_output_display_name = str((item_var as Dictionary).get("display_name", "无名铁剑"))
				break

	var modes: Dictionary = order.get("forge_modes", {}) as Dictionary
	var normal_cfg: Dictionary = modes.get("normal", {}) as Dictionary
	var forced_cfg: Dictionary = modes.get("forced_mana", {}) as Dictionary
	_btn_normal.text = "▶ %s" % str(normal_cfg.get("display_name", "普通锻造"))
	_btn_forced.text = "  %s" % str(forced_cfg.get("display_name", "趁热加锤"))
	_normal_desc = str(normal_cfg.get("description", "按平时的节奏打三锤。"))
	_forced_desc = str(forced_cfg.get("description", "趁铁坯最热时用力压实。炉火疲惫会上升，旧伤也会酸一阵。"))

	var ore_have: int = int(GameState.shop_materials.get("iron_ore", 0))
	_recipe_label.text = "消耗 铁矿石 ×2（现有 %d） → 锻造「%s」" % [ore_have, _output_display_name]


func _refresh_mode_ui() -> void:
	_title_label.text = "暖炉铁砧 · 锻造委托"
	_mode_box.visible = true
	_strike_box.visible = false
	_result_box.visible = false

	var bundle: Dictionary = GameState.get_content_bundle()
	var order: Dictionary = (bundle.get("weapons", {}) as Dictionary).get("mvp_forge_order", {}) as Dictionary
	var modes: Dictionary = order.get("forge_modes", {}) as Dictionary
	var normal_name: String = str((modes.get("normal", {}) as Dictionary).get("display_name", "普通锻造"))
	var forced_name: String = str((modes.get("forced_mana", {}) as Dictionary).get("display_name", "趁热加锤"))

	_btn_normal.text = ("▶ " if _selected_index == 0 else "  ") + normal_name
	_btn_forced.text = ("▶ " if _selected_index == 1 else "  ") + forced_name
	_mode_desc.text = _normal_desc if _selected_index == 0 else _forced_desc
	_footer_hint.text = "W/S 切换方式 | Space 开始打铁"


func _on_normal_pressed() -> void:
	if _phase != PanelPhase.SELECT_MODE:
		return
	_selected_index = 0
	_start_selected_mode()


func _on_forced_pressed() -> void:
	if _phase != PanelPhase.SELECT_MODE:
		return
	_selected_index = 1
	_start_selected_mode()


func _start_selected_mode() -> void:
	_selected_mode_id = "normal" if _selected_index == 0 else "forced_mana"
	var res: Dictionary = GameState.dispatch_action("start_forge", {"forge_mode": _selected_mode_id}, GameState.scene_epoch)
	if not bool(res.get("ok", false)):
		_mode_desc.text = "无法开工：%s" % str(res.get("error_code", ""))
		return

	_phase = PanelPhase.STRIKING
	_last_hit_count = 0
	_mode_box.visible = false
	_strike_box.visible = true
	_result_box.visible = false
	_feedback_label.text = "在金色精准区内按 Space 敲击！（共 3 锤）"
	_feedback_label.modulate = Color(0.95, 0.88, 0.72, 1.0)
	_footer_hint.text = "Space / Enter 敲击 | Esc 暂停"
	_update_hit_gems([])
	_update_cursor_position(0.0)


func _perform_strike() -> void:
	var prev_hits: int = (GameState.forge_state.get("hit_window_ids", []) as Array).size()
	GameState.dispatch_action("forge_strike", {}, GameState.scene_epoch)
	var curr_hits: Array = GameState.forge_state.get("hit_window_ids", []) as Array
	_update_hit_gems(curr_hits)
	var is_precision: bool = curr_hits.size() > prev_hits
	var am: Node = get_node_or_null("/root/AudioManager")
	if is_precision:
		_last_hit_count = curr_hits.size()
		_feedback_label.text = "★ 精准敲击！（%d / 3）" % _last_hit_count
		_feedback_label.modulate = Color(1.0, 0.86, 0.35, 1.0)
		if am != null:
			am.call("play_sfx", &"sfx_forge_perfect", 0.0, GameState.scene_epoch)
	else:
		_feedback_label.text = "偏移了一点，留意金色区域！"
		_feedback_label.modulate = Color(0.86, 0.56, 0.48, 1.0)
		if am != null:
			am.call("play_sfx", &"sfx_forge_miss", 0.0, GameState.scene_epoch)

	var root_scene: Node = get_tree().current_scene
	if root_scene != null and root_scene.has_method("trigger_anvil_strike_juice"):
		root_scene.call("trigger_anvil_strike_juice", is_precision)
	_feedback_timer = 0.55


func _show_result_card() -> void:
	_phase = PanelPhase.RESULT
	_mode_box.visible = false
	_strike_box.visible = false
	_result_box.visible = true
	var q: int = maxi(0, GameState.sword_quality)
	var stars: String = ""
	for i: int in range(3):
		stars += "★" if i < q else "☆"
	var expected_gold: int = 12 + 2 * q
	_result_title.text = "锻造完成：「%s」 %s" % [_output_display_name, stars]
	var extra_note: String = "（趁热加锤压实了刃口，手臂有些发酸）" if _selected_mode_id == "forced_mana" else "（火候平稳，刃口齐整）"
	_result_detail.text = "品质 %d / 3 · 预计交付售价 %d 金币\n%s" % [q, expected_gold, extra_note]
	_footer_hint.text = "按 Space / E 收剑入库，前往柜台交付给巴顿"


func _on_stage_changed(prev_stage: String, next_stage: String) -> void:
	if _phase == PanelPhase.STRIKING and prev_stage == "erin_forge" and next_stage == "erin_sell":
		_show_result_card()


func _on_game_state_changed(_revision: int) -> void:
	if _phase == PanelPhase.STRIKING and GameState.stage_id == "erin_sell":
		_show_result_card()
