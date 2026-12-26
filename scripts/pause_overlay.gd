extends CanvasLayer

signal resume_requested
signal return_to_title_requested

@onready var _master_slider: HSlider = $PauseRoot/Panel/Margin/VBox/MasterRow/MasterSlider
@onready var _master_value: Label = $PauseRoot/Panel/Margin/VBox/MasterRow/MasterValue
@onready var _bgm_slider: HSlider = $PauseRoot/Panel/Margin/VBox/BgmRow/BgmSlider
@onready var _bgm_value: Label = $PauseRoot/Panel/Margin/VBox/BgmRow/BgmValue
@onready var _sfx_slider: HSlider = $PauseRoot/Panel/Margin/VBox/SfxRow/SfxSlider
@onready var _sfx_value: Label = $PauseRoot/Panel/Margin/VBox/SfxRow/SfxValue
@onready var _resume_btn: Button = $PauseRoot/Panel/Margin/VBox/ButtonRow/ResumeButton
@onready var _title_btn: Button = $PauseRoot/Panel/Margin/VBox/ButtonRow/ReturnTitleButton


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	if _master_slider != null:
		_master_slider.focus_mode = Control.FOCUS_NONE
		_master_slider.value_changed.connect(_on_master_changed)
	if _bgm_slider != null:
		_bgm_slider.focus_mode = Control.FOCUS_NONE
		_bgm_slider.value_changed.connect(_on_bgm_changed)
	if _sfx_slider != null:
		_sfx_slider.focus_mode = Control.FOCUS_NONE
		_sfx_slider.value_changed.connect(_on_sfx_changed)
	if _resume_btn != null:
		_resume_btn.focus_mode = Control.FOCUS_NONE
		_resume_btn.pressed.connect(_on_resume_pressed)
	if _title_btn != null:
		_title_btn.focus_mode = Control.FOCUS_NONE
		_title_btn.pressed.connect(_on_return_title_pressed)

	_sync_sliders_from_audio()


func open_pause() -> void:
	_sync_sliders_from_audio()
	visible = true


func close_pause() -> void:
	visible = false


func is_open() -> bool:
	return visible


func _sync_sliders_from_audio() -> void:
	var am: Node = get_node_or_null("/root/AudioManager")
	var m_pct: float = 100.0
	var b_pct: float = 100.0
	var s_pct: float = 100.0
	if am != null and am.has_method("get_user_volume_percent"):
		m_pct = float(am.call("get_user_volume_percent", &"master"))
		b_pct = float(am.call("get_user_volume_percent", &"bgm"))
		s_pct = float(am.call("get_user_volume_percent", &"sfx"))

	if _master_slider != null:
		_master_slider.set_value_no_signal(m_pct)
	if _bgm_slider != null:
		_bgm_slider.set_value_no_signal(b_pct)
	if _sfx_slider != null:
		_sfx_slider.set_value_no_signal(s_pct)
	_update_value_labels(m_pct, b_pct, s_pct)


func _on_master_changed(val: float) -> void:
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null and am.has_method("set_user_volume_percent"):
		am.call("set_user_volume_percent", &"master", val)
	if _master_value != null:
		_master_value.text = "%d%%" % int(roundf(val))


func _on_bgm_changed(val: float) -> void:
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null and am.has_method("set_user_volume_percent"):
		am.call("set_user_volume_percent", &"bgm", val)
	if _bgm_value != null:
		_bgm_value.text = "%d%%" % int(roundf(val))


func _on_sfx_changed(val: float) -> void:
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null and am.has_method("set_user_volume_percent"):
		am.call("set_user_volume_percent", &"sfx", val)
	if _sfx_value != null:
		_sfx_value.text = "%d%%" % int(roundf(val))


func _update_value_labels(m_pct: float, b_pct: float, s_pct: float) -> void:
	if _master_value != null:
		_master_value.text = "%d%%" % int(roundf(m_pct))
	if _bgm_value != null:
		_bgm_value.text = "%d%%" % int(roundf(b_pct))
	if _sfx_value != null:
		_sfx_value.text = "%d%%" % int(roundf(s_pct))


func _on_resume_pressed() -> void:
	resume_requested.emit()


func _on_return_title_pressed() -> void:
	return_to_title_requested.emit()
