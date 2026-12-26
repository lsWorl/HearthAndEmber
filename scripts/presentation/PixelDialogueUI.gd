extends CanvasLayer

signal lines_finished(context_id: String)
signal choice_selected(context_id: String, choice_id: String)
signal choice_cancelled(context_id: String)

const PORTRAIT_BASE: Array[Vector2] = [Vector2(154, 466), Vector2(1446, 466)]
const NAMES := {"erin": "艾琳", "noah": "诺亚", "barton": "巴顿", "martha": "玛莎", "toby": "托比"}
const COLORS := {"erin": Color("8a5650"), "noah": Color("495e81"), "barton": Color("78634e"), "martha": Color("61765d"), "toby": Color("a86647")}
const SHOCK_X: Array[int] = [0, -2, 2, -1, 1, 0, 0]

class PortraitBorder extends Control:
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ONE, size - Vector2(2, 2)), Color("a9784f"), false, 2.0)
		draw_rect(Rect2(2, size.y - 39, size.x - 4, 37), Color("201922df"))

var _frame: Control
var _bubble: Label
var _speaker: Label
var _body: RichTextLabel
var _buttons: VBoxContainer
var _slots: Array[ColorRect] = []
var _portraits: Array[TextureRect] = []
var _previous_portraits: Array[TextureRect] = []
var _plate_labels: Array[Label] = []
var _slot_speakers: Array[String] = ["", ""]
var _slot_portraits: Array[String] = ["", ""]
var _slot_age: Array[float] = [1.0, 1.0]
var _lines: Array[Dictionary] = []
var _option_ids: Array[String] = []
var _option_controls: Array[Button] = []
var _mode: String = ""
var _context: String = ""
var _cursor: int = 0
var _selected: int = 0
var _elapsed: float = 0.0
var _minimum: float = 0.0
var _shown: int = 0
var _phonemes: int = 0
var _sound_age: float = 1.0
var _speaking_slot: int = 0
var _shock_age: float = 1.0
var _suspended: bool = false


func _ready() -> void:
	layer = 50
	_frame = Control.new()
	_frame.size = Vector2(1920, 1080)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_frame)
	for side in range(2):
		var slot := ColorRect.new()
		slot.position = PORTRAIT_BASE[side]
		slot.size = Vector2(320, 340)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_frame.add_child(slot)
		_slots.append(slot)
		_previous_portraits.append(_make_portrait(slot))
		_portraits.append(_make_portrait(slot))
		var border := PortraitBorder.new()
		border.size = slot.size
		border.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(border)
		var caption := _label(Vector2(12, 300), Vector2(296, 34), 22)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.add_theme_constant_override("outline_size", 5)
		slot.add_child(caption)
		_plate_labels.append(caption)
	var panel := Panel.new()
	panel.position = Vector2(154, 808)
	panel.size = Vector2(1612, 216)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(panel)
	_speaker = _label(Vector2(32, 16), Vector2(1548, 34), 22)
	_speaker.add_theme_color_override("font_color", Color("ffd49b"))
	panel.add_child(_speaker)
	_body = RichTextLabel.new()
	_body.position = Vector2(32, 62)
	_body.size = Vector2(1548, 130)
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.scroll_active = false
	_body.add_theme_font_size_override("normal_font_size", 29)
	_body.add_theme_constant_override("line_separation", 10)
	panel.add_child(_body)
	_buttons = VBoxContainer.new()
	_buttons.position = Vector2(32, 52)
	_buttons.size.x = 1548
	_buttons.add_theme_constant_override("separation", 4)
	panel.add_child(_buttons)
	_bubble = _label(Vector2.ZERO, Vector2(288, 42), 22)
	_bubble.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bubble.add_theme_constant_override("outline_size", 8)
	add_child(_bubble)
	_bubble.hide()
	close()


func is_open() -> bool:
	return not _mode.is_empty()


func show_lines(context_id: String, lines: Array[Dictionary], min_read_sec: float = 0.0) -> void:
	close()
	if lines.is_empty():
		lines_finished.emit(context_id)
		return
	_context = context_id
	_lines = lines
	_minimum = maxf(0.0, min_read_sec)
	_mode = "timed" if _minimum > 0.0 else "lines"
	_frame.show()
	_set_line(0)


func show_choices(context_id: String, heading: String, choices: Array[Dictionary], id_key: String, label_key: String) -> void:
	close()
	_context = context_id
	_mode = "choice"
	_speaker.text = heading
	_speaker.show()
	_body.hide()
	_buttons.show()
	for choice: Dictionary in choices:
		var choice_id: String = str(choice.get(id_key, ""))
		if choice_id.is_empty():
			continue
		var button := Button.new()
		button.text = str(choice.get(label_key, ""))
		button.custom_minimum_size.y = 46.0
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 26)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.disabled = _suspended
		button.pressed.connect(_on_choice_pressed.bind(choice_id))
		_buttons.add_child(button)
		_option_ids.append(choice_id)
		_option_controls.append(button)
	_selected = 0
	_update_selection()
	_frame.show()


func show_waiting(text: String) -> void:
	close()
	_mode = "waiting"
	_speaker.hide()
	_body.text = text
	_body.visible_characters = -1
	_body.show()
	_frame.show()


func show_bark(text: String, canvas_position: Vector2) -> void:
	_bubble.text = text
	_bubble.position = Vector2(clampf(canvas_position.x - 144.0, 0.0, 1632.0), maxf(canvas_position.y - 87.0, 0.0)).round()
	_bubble.show()


func hide_bark() -> void:
	_bubble.hide()


func set_input_suspended(value: bool) -> void:
	_suspended = value
	for button: Button in _option_controls:
		button.disabled = value


func shake_portrait() -> void:
	_shock_age = 0.0


func close() -> void:
	_mode = ""
	_context = ""
	_frame.hide()
	_body.hide()
	_buttons.hide()
	for button: Button in _option_controls:
		_buttons.remove_child(button)
		button.queue_free()
	_option_controls.clear()
	_option_ids.clear()
	for side in range(2):
		_slots[side].hide()
		_slot_speakers[side] = ""
		_slot_portraits[side] = ""
	_shock_age = 1.0


func handle_input(event: InputEvent) -> bool:
	if not is_open() or _suspended:
		return false
	if event.is_echo():
		return true
	if _mode == "choice":
		if event.is_action_pressed("ui_cancel"):
			var context_id: String = _context
			close()
			choice_cancelled.emit(context_id)
		elif not _option_ids.is_empty():
			if event.is_action_pressed("move_up") or event.is_action_pressed("ui_up"):
				_selected = posmod(_selected - 1, _option_ids.size())
				_update_selection()
			elif event.is_action_pressed("move_down") or event.is_action_pressed("ui_down"):
				_selected = posmod(_selected + 1, _option_ids.size())
				_update_selection()
			elif event.is_action_pressed("confirm") or event.is_action_pressed("interact"):
				_on_choice_pressed(_option_ids[_selected])
	elif _mode == "lines" and (event.is_action_pressed("confirm") or event.is_action_pressed("interact")):
		if _shown < _body.text.length():
			_shown = _body.text.length()
			_body.visible_characters = -1
		else:
			_next_line()
	return true


func tick(delta_sec: float) -> void:
	if _mode != "lines" and _mode != "timed":
		return
	_elapsed += delta_sec
	_sound_age += delta_sec
	_shock_age += delta_sec
	for side in range(2):
		_slot_age[side] += delta_sec
		var slide: float = 24.0 * pow(1.0 - clampf(_slot_age[side] / 0.14, 0.0, 1.0), 3.0)
		var shock_step: int = mini(int(_shock_age / 0.017), SHOCK_X.size() - 1)
		var shake: int = SHOCK_X[shock_step] * 3 if side == _speaking_slot else 0
		_slots[side].position = PORTRAIT_BASE[side] + Vector2(roundf(slide) * (-1.0 if side == 0 else 1.0) + shake, -1.0 if shock_step == 2 and side == _speaking_slot else 0.0)
		var brightness: float = 1.0 if side == _speaking_slot else 0.58
		var enter_alpha: float = clampf(_slot_age[side] / 0.14, 0.0, 1.0)
		_slots[side].modulate = Color(brightness, brightness, brightness, enter_alpha)
		var blend: float = clampf(_slot_age[side] / 0.09, 0.0, 1.0)
		_previous_portraits[side].modulate.a = 1.0 - blend
		_portraits[side].modulate.a = blend
	var target: int = mini(int(_elapsed * 32.0), _body.text.length())
	if target > _shown:
		for index in range(_shown, target):
			if not _is_vocal(_body.text.substr(index, 1)):
				continue
			_phonemes += 1
			if _phonemes % 2 == 0 and _sound_age >= 0.062:
				var speaker_id: String = str(_lines[_cursor].get("speaker_id", ""))
				_play_sfx("sfx_type_female" if speaker_id in ["erin", "martha"] else "sfx_type_male")
				_sound_age = 0.0
		_shown = target
		_body.visible_characters = _shown
	if _mode == "timed" and _elapsed >= _minimum and _shown >= _body.text.length():
		_next_line()


func _set_line(index: int) -> void:
	_cursor = index
	_elapsed = 0.0
	_shown = 0
	_phonemes = 0
	var line: Dictionary = _lines[index]
	var speaker_id: String = str(line.get("speaker_id", ""))
	var portrait_id: String = str(line.get("portrait_id", ""))
	var side: int = 1 if speaker_id in ["noah", "barton", "toby"] else 0
	_speaking_slot = side
	_speaker.text = str(NAMES.get(speaker_id, ""))
	_speaker.show()
	_body.text = str(line.get("text", ""))
	_body.visible_characters = 0
	_body.show()
	_slots[side].show()
	if _slot_speakers[side] != speaker_id or _slot_portraits[side] != portrait_id:
		_previous_portraits[side].texture = _portraits[side].texture if not _slot_speakers[side].is_empty() else null
		var path: String = "res://assets/portraits/%s.png" % portrait_id
		_portraits[side].texture = load(path) as Texture2D if portrait_id.is_valid_identifier() and ResourceLoader.exists(path, "Texture2D") else null
		_slots[side].color = COLORS.get(speaker_id, Color("514858")) as Color
		_plate_labels[side].text = _speaker.text
		_slot_age[side] = 0.0
		_slots[side].modulate.a = 0.0
		_slot_speakers[side] = speaker_id
		_slot_portraits[side] = portrait_id
	if bool(line.get("startled", false)):
		shake_portrait()


func _next_line() -> void:
	if _cursor + 1 < _lines.size():
		_set_line(_cursor + 1)
		return
	var context_id: String = _context
	close()
	lines_finished.emit(context_id)


func _update_selection() -> void:
	for index in range(_option_controls.size()):
		_option_controls[index].modulate = Color("ffd49b") if index == _selected else Color.WHITE


func _on_choice_pressed(choice_id: String) -> void:
	if _mode != "choice" or _suspended:
		return
	var context_id: String = _context
	close()
	choice_selected.emit(context_id, choice_id)


func _is_vocal(character: String) -> bool:
	return not character.strip_edges().is_empty() and not "，。！？、：；,.!?;:…「」『』（）—-".contains(character)


func _play_sfx(cue_id: String) -> void:
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_sfx"):
		audio.call("play_sfx", cue_id)


func _make_portrait(parent: Control) -> TextureRect:
	var texture_rect := TextureRect.new()
	texture_rect.position = Vector2(2, 2)
	texture_rect.size = Vector2(316, 336)
	texture_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	texture_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(texture_rect)
	return texture_rect


func _label(at: Vector2, bounds: Vector2, font_size: int) -> Label:
	var label := Label.new()
	label.position = at
	label.size = bounds
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	label.add_theme_font_size_override("font_size", font_size)
	return label
