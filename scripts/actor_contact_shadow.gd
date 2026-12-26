extends Node2D


func _draw() -> void:
	draw_colored_polygon(PackedVector2Array([
		Vector2(-8, -1), Vector2(-5, -3), Vector2(5, -3), Vector2(8, -1),
		Vector2(8, 1), Vector2(4, 3), Vector2(-5, 3), Vector2(-8, 1),
	]), Color(0.06, 0.055, 0.095, 0.38))
	draw_rect(Rect2(-4, 0, 8, 2), Color(0.05, 0.04, 0.07, 0.21))
