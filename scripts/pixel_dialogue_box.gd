extends CanvasLayer

signal dialogue_finished(context_id: String, confirmed: bool)

const CHARS_PER_SEC: float = 34.0

@onready var _panel: PanelContainer = $DialoguePanel
@onready var _portrait_rect: TextureRect = $DialoguePanel/Margin/HBox/PortraitFrame/PortraitTexture
@onready var _speaker_label: Label = $DialoguePanel/Margin/HBox/TextCol/SpeakerLabel
@onready var _body_label: Label = $DialoguePanel/Margin/HBox/TextCol/BodyLabel
@onready var _hint_label: Label = $DialoguePanel/Margin/HBox/TextCol/HintLabel

var _lines: Array[Dictionary] = []
var _current_index: int = 0
var _context_id: String = ""
var _active: bool = false
var _final_hint: String = "按 Space / E 继续"
var _reveal_progress: float = 0.0
var _total_chars: int = 0
var _last_tick_char: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	visible = false


func is_open() -> bool:
	return _active


func open_lines(context_id: String, lines: Array[Dictionary], final_confirm_hint: String = "按 Space / E 确认") -> void:
	if lines.is_empty():
		return
	_context_id = context_id
	_lines = lines.duplicate(true)
	_current_index = 0
	_final_hint = final_confirm_hint
	_active = true
	visible = true
	_render_current_line()


func _process(delta: float) -> void:
	if not _active or get_tree().paused:
		return
	if _body_label.visible_characters >= 0 and _body_label.visible_characters < _total_chars:
		_reveal_progress += delta * CHARS_PER_SEC
		var next_vis: int = mini(_total_chars, int(floorf(_reveal_progress)))
		if next_vis > _body_label.visible_characters:
			_body_label.visible_characters = next_vis
			if next_vis - _last_tick_char >= 2:
				_last_tick_char = next_vis
				var am: Node = get_node_or_null("/root/AudioManager")
				if am != null:
					var spk: String = str(_lines[_current_index].get("speaker_id", ""))
					var type_cue: StringName = &"sfx_type_female" if (spk == "erin" or spk == "martha") else &"sfx_type_male"
					am.call("play_sfx", type_cue, 0.0, 0)


func _unhandled_input(event: InputEvent) -> void:
	if not _active or get_tree().paused:
		return
	if event.is_action_pressed("confirm") or event.is_action_pressed("interact"):
		if _body_label.visible_characters >= 0 and _body_label.visible_characters < _total_chars:
			_body_label.visible_characters = _total_chars
			get_viewport().set_input_as_handled()
			return
		var am: Node = get_node_or_null("/root/AudioManager")
		if am != null:
			am.call("play_sfx", &"ui_click", -2.0, 0)
		_advance_line()
		get_viewport().set_input_as_handled()


func _advance_line() -> void:
	_current_index += 1
	if _current_index >= _lines.size():
		var finished_ctx: String = _context_id
		_active = false
		visible = false
		_lines.clear()
		dialogue_finished.emit(finished_ctx, true)
		return
	_render_current_line()


func _render_current_line() -> void:
	var line: Dictionary = _lines[_current_index]
	var speaker_id: String = str(line.get("speaker_id", ""))
	var portrait_id: String = str(line.get("portrait_id", ""))
	var text: String = str(line.get("text", ""))

	var profile: Dictionary = GameState.get_public_profile(speaker_id)
	var speaker_name: String = str(profile.get("display_name", speaker_id))
	_speaker_label.text = speaker_name
	_body_label.text = text
	_total_chars = text.length()
	_reveal_progress = 0.0
	_last_tick_char = 0
	_body_label.visible_characters = 0

	var is_last: bool = (_current_index == _lines.size() - 1)
	_hint_label.text = _final_hint if is_last else "按 Space / E 下一句 (%d/%d)" % [_current_index + 1, _lines.size()]
	_set_portrait(portrait_id, speaker_id)


func _set_portrait(portrait_id: String, speaker_id: String) -> void:
	var portrait_path: String = "res://assets/portraits/%s.png" % portrait_id
	if not portrait_id.is_empty() and ResourceLoader.exists(portrait_path):
		var tex: Resource = load(portrait_path)
		if tex is Texture2D:
			_portrait_rect.texture = tex as Texture2D
			return
	var fallback_map: Dictionary = {
		"barton": "res://assets/props/barton_npc.png",
		"martha": "res://assets/props/martha_npc.png",
		"toby": "res://assets/props/toby_npc.png",
		"erin": "res://assets/portraits/elina_tired.png",
		"noah": "res://assets/portraits/noah_guarded.png",
	}
	var fb_path: String = str(fallback_map.get(speaker_id, ""))
	if not fb_path.is_empty() and ResourceLoader.exists(fb_path):
		var fb_tex: Resource = load(fb_path)
		if fb_tex is Texture2D:
			_portrait_rect.texture = fb_tex as Texture2D
			return
	_portrait_rect.texture = null
