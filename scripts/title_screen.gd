extends CanvasLayer

signal start_requested
signal quit_requested

@onready var _hearth_glow: Sprite2D = $TitleRoot/HearthGlow
@onready var _sparks: GPUParticles2D = $TitleRoot/EmberSparks
@onready var _start_btn: Button = $TitleRoot/CenterCard/Margin/VBox/ButtonBox/StartButton
@onready var _quit_btn: Button = $TitleRoot/CenterCard/Margin/VBox/ButtonBox/QuitButton

var _selected_index: int = 0
var _glow_time: float = 0.0


func _ready() -> void:
	layer = 55
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _start_btn != null:
		_start_btn.focus_mode = Control.FOCUS_NONE
		_start_btn.pressed.connect(_on_start_pressed)
		_start_btn.mouse_entered.connect(_on_button_hover.bind(0))
	if _quit_btn != null:
		_quit_btn.focus_mode = Control.FOCUS_NONE
		_quit_btn.pressed.connect(_on_quit_pressed)
		_quit_btn.mouse_entered.connect(_on_button_hover.bind(1))
	_update_selection_visuals()


func _process(delta: float) -> void:
	if not visible:
		return
	_glow_time += delta
	# Quantized 16Hz hearth charcoal breath
	var t: float = floorf(_glow_time * 16.0) / 16.0
	if _hearth_glow != null:
		var pulse: float = 0.44 + 0.08 * sin(TAU * 0.85 * t) + 0.04 * sin(TAU * 1.9 * t + 0.6)
		_hearth_glow.modulate = Color(1.0, 0.62, 0.28, clampf(pulse, 0.28, 0.62))
		_hearth_glow.position = Vector2(1400.0 + 2.0 * roundf(sin(TAU * 0.55 * t)), 658.0 + 2.0 * roundf(cos(TAU * 0.72 * t)))


func _unhandled_input(event: InputEvent) -> void:
	if not visible or event.is_echo():
		return
	if event.is_action_pressed("move_up"):
		_selected_index = (_selected_index + 1) % 2
		_play_ui_click()
		_update_selection_visuals()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("move_down"):
		_selected_index = (_selected_index + 1) % 2
		_play_ui_click()
		_update_selection_visuals()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("confirm") or event.is_action_pressed("interact"):
		if _selected_index == 0:
			_on_start_pressed()
		else:
			_on_quit_pressed()
		get_viewport().set_input_as_handled()


func open_title() -> void:
	_selected_index = 0
	visible = true
	if _sparks != null:
		_sparks.emitting = true
	_update_selection_visuals()
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null and am.has_method("play_bgm"):
		am.call("play_bgm", &"bgm_title", 0.70)


func close_title() -> void:
	visible = false
	if _sparks != null:
		_sparks.emitting = false


func is_open() -> bool:
	return visible


func _on_button_hover(index: int) -> void:
	if _selected_index != index:
		_selected_index = index
		_update_selection_visuals()


func _on_start_pressed() -> void:
	if not visible:
		return
	_play_ui_click()
	close_title()
	start_requested.emit()


func _on_quit_pressed() -> void:
	if not visible:
		return
	_play_ui_click()
	quit_requested.emit()
	if DisplayServer.get_name() != "headless":
		get_tree().quit()


func _update_selection_visuals() -> void:
	if _start_btn != null:
		_start_btn.text = "▶ 开始试玩" if _selected_index == 0 else "  开始试玩"
		_start_btn.modulate = Color(1.0, 0.94, 0.78, 1.0) if _selected_index == 0 else Color(0.82, 0.75, 0.66, 0.92)
	if _quit_btn != null:
		_quit_btn.text = "▶ 退出游戏" if _selected_index == 1 else "  退出游戏"
		_quit_btn.modulate = Color(1.0, 0.94, 0.78, 1.0) if _selected_index == 1 else Color(0.82, 0.75, 0.66, 0.92)


func _play_ui_click() -> void:
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null and am.has_method("play_sfx"):
		am.call("play_sfx", &"ui_click", -2.0, 0)
