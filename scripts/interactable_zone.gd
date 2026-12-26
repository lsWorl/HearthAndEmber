class_name InteractableZone
extends Node2D

@export var interact_id: String = ""
@export var display_label: String = ""
@export var placeholder_color: Color = Color(0.75, 0.58, 0.35, 1.0)
@export var placeholder_size: Vector2 = Vector2(20.0, 16.0)
@export var interaction_enabled: bool = true
@export var draw_placeholder_box: bool = true

var _highlighted: bool = false


func _ready() -> void:
	add_to_group("interactables")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	queue_redraw()


func set_highlighted(enabled: bool) -> void:
	if _highlighted == enabled:
		return
	_highlighted = enabled
	queue_redraw()


func is_highlighted() -> bool:
	return _highlighted


func get_interaction_center() -> Vector2:
	return global_position


func _draw() -> void:
	var half: Vector2 = placeholder_size * 0.5
	var rect := Rect2(-half, placeholder_size)
	if draw_placeholder_box:
		draw_rect(rect, placeholder_color, true)
		var border_color: Color = Color(1.0, 0.94, 0.55, 1.0) if _highlighted else Color(0.18, 0.14, 0.12, 1.0)
		draw_rect(rect, border_color, false, 1.0)
	if _highlighted:
		var outer := Rect2(-half - Vector2(2.0, 2.0), placeholder_size + Vector2(4.0, 4.0))
		draw_rect(outer, Color(1.0, 0.88, 0.38, 0.95), false, 1.0)
		# Crisp pixel caret indicator above highlighted object
		var top_y: float = -half.y - 6.0
		draw_rect(Rect2(-2.0, top_y, 4.0, 2.0), Color(1.0, 0.92, 0.45, 1.0), true)
		draw_rect(Rect2(-1.0, top_y + 2.0, 2.0, 1.0), Color(1.0, 0.92, 0.45, 1.0), true)
