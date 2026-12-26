extends CanvasLayer

class MetricBar extends Control:
	var amount: float = 0.0
	var floor_amount: float = 0.0
	var fill: Color = Color("dfa367")
	var scorch: float = 0.0

	func _draw() -> void:
		var groove := Rect2(Vector2.ZERO, size)
		draw_rect(groove, Color("382e3b"))
		var width: float = roundf(size.x * clampf(amount, 0.0, 100.0) / 100.0)
		if width > 0.0:
			draw_rect(Rect2(0.0, 0.0, width, size.y), fill.lerp(Color("ffe1a0"), scorch))
		if floor_amount > 0.0:
			var x: float = clampf(roundf(size.x * floor_amount / 100.0) - 1.0, 0.0, size.x - 1.0)
			draw_rect(Rect2(x, 0.0, 1.0, size.y), Color("fff2c4"))


var _panel: Panel
var _day: Label
var _loop: Label
var _metric: Label
var _bar: MetricBar
var _target: float = 0.0
var _initial: float = 0.0
var _elapsed: float = 0.26
var _scorch_elapsed: float = 1.0
var _loop_elapsed: float = 1.0
var _metric_id: String = ""
var _known_curse: bool = false
var _known_loop: bool = false
var _flags_initialized: bool = false
var _curtain: bool = false


func _ready() -> void:
	layer = 30
	_panel = Panel.new()
	_panel.position = Vector2(28, 24)
	_panel.size = Vector2(380, 130)
	_panel.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_day = _label(Vector2(18, 10), Vector2(128, 30))
	_loop = _label(Vector2(203, 10), Vector2(157, 30))
	_loop.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_metric = _label(Vector2(18, 53), Vector2(340, 32))
	_bar = MetricBar.new()
	_bar.position = Vector2(18, 101)
	_bar.size = Vector2(344, 8)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_bar)
	GameState.state_changed.connect(_on_state_changed)
	GameState.truth_flags_changed.connect(_on_truth_flags_changed)
	refresh()


func set_curtain_active(active: bool) -> void:
	if _curtain != active:
		_curtain = active
		refresh()


func refresh() -> void:
	var metrics: Dictionary = GameState.get_display_metrics()
	var flags: Dictionary = GameState.truth_flags
	var knows_curse: bool = bool(flags.get("knows_curse_truth", false))
	var knows_loop: bool = bool(flags.get("knows_time_loop", false))
	if _flags_initialized and knows_curse and not _known_curse:
		_scorch_elapsed = 0.0
	if _flags_initialized and knows_loop and not _known_loop:
		_loop_elapsed = 0.0
	_known_curse = knows_curse
	_known_loop = knows_loop
	_flags_initialized = true
	_panel.visible = not _curtain and not metrics.is_empty()
	if metrics.is_empty():
		return
	var day: Dictionary = metrics.get("day_index", {}) as Dictionary
	_day.text = "Day %s" % str(day.get("value", ""))
	var loop_metric: Dictionary = metrics.get("loop_count", {}) as Dictionary
	_loop.visible = knows_loop and not loop_metric.is_empty()
	var loop_template: String = "回溯 #%s" if GameState.act1_active else "周目 %s"
	_loop.text = loop_template % str(loop_metric.get("value", "")) if _loop.visible else ""
	var metric_id: String = "curse_erosion" if metrics.has("curse_erosion") else "loop_fatigue"
	var metric: Dictionary = metrics.get(metric_id, {}) as Dictionary
	_bar.visible = not metric.is_empty()
	_metric.visible = _bar.visible
	if metric.is_empty():
		return
	var value: float = float(metric.get("value", 0))
	if _metric_id != metric_id:
		_bar.amount = value
		_target = value
		_elapsed = 0.26
		_metric_id = metric_id
	elif not is_equal_approx(value, _target):
		_initial = _bar.amount
		_target = value
		_elapsed = 0.0
	if metric_id == "curse_erosion":
		_metric.text = "余烬侵蚀" if knows_curse else "炉火疲惫"
		_bar.floor_amount = float(metric.get("floor_value", 0))
		_bar.fill = Color("c1604b") if knows_curse else Color("dfa367")
	else:
		_metric.text = "时间剥离感" if knows_loop else "失眠 / 疲惫"
		_bar.floor_amount = 0.0
		_bar.fill = Color("94accd")
	_bar.queue_redraw()


func tick(delta_sec: float) -> void:
	if not _panel.visible:
		return
	if _elapsed < 0.26:
		_elapsed += delta_sec
		var blend: float = 1.0 - pow(1.0 - minf(_elapsed / 0.26, 1.0), 3.0)
		_bar.amount = lerpf(_initial, _target, blend)
		_bar.queue_redraw()
	_loop_elapsed += delta_sec
	_loop.modulate.a = clampf(_loop_elapsed / 0.25, 0.0, 1.0)
	if _metric_id == "curse_erosion" and _scorch_elapsed < 0.22:
		_scorch_elapsed = minf(_scorch_elapsed + delta_sec, 0.22)
		_bar.scorch = 1.0 - _scorch_elapsed / 0.22
		var wobble: float = float(posmod(int(_scorch_elapsed / 0.03), 3) - 1) if _scorch_elapsed < 0.22 else 0.0
		_bar.position.x = 18.0 + wobble * 2.0
		_metric.position.x = 18.0 + wobble * 2.0
		_bar.queue_redraw()
	elif _bar.scorch > 0.0:
		_bar.scorch = 0.0
		_bar.position.x = 18.0
		_metric.position.x = 18.0
		_bar.queue_redraw()


func _on_state_changed(_revision: int) -> void:
	refresh()


func _on_truth_flags_changed(_flags: Dictionary) -> void:
	refresh()


func _label(at: Vector2, bounds: Vector2) -> Label:
	var label := Label.new()
	label.position = at
	label.size = bounds
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 22)
	_panel.add_child(label)
	return label
