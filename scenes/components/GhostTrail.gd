class_name GhostTrail
extends Node

@export var target_sprite: Sprite2D = null
@export var default_tint: Color = Color(0.56, 0.86, 1.0, 0.62)
@export var ghost_lifetime_sec: float = 0.22
@export var default_spawn_interval_sec: float = 0.04

var _trail_remaining_sec: float = 0.0
var _spawn_cooldown_sec: float = 0.0
var _active_interval_sec: float = 0.04
var _active_tint: Color = Color(0.56, 0.86, 1.0, 0.62)


func _ready() -> void:
	if target_sprite == null and get_parent() != null:
		target_sprite = get_parent().get_node_or_null("Sprite2D") as Sprite2D


func start_trail(duration_sec: float = 0.20, interval_sec: float = -1.0, tint: Color = Color(-1.0, 0.0, 0.0, 0.0)) -> void:
	_trail_remaining_sec = maxf(_trail_remaining_sec, duration_sec)
	_active_interval_sec = interval_sec if interval_sec > 0.0 else default_spawn_interval_sec
	_active_tint = tint if tint.r >= 0.0 else default_tint
	_spawn_cooldown_sec = 0.0
	emit_ghost()


func stop_trail() -> void:
	_trail_remaining_sec = 0.0


func emit_ghost() -> void:
	if target_sprite == null or not is_instance_valid(target_sprite) or target_sprite.texture == null:
		return
	var host_parent: Node = get_parent().get_parent() if get_parent() != null else null
	if host_parent == null:
		host_parent = get_tree().current_scene
	if host_parent == null:
		return

	var ghost := Sprite2D.new()
	ghost.texture = target_sprite.texture
	ghost.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ghost.hframes = target_sprite.hframes
	ghost.vframes = target_sprite.vframes
	ghost.frame = target_sprite.frame
	ghost.flip_h = target_sprite.flip_h
	ghost.flip_v = target_sprite.flip_v
	ghost.offset = target_sprite.offset
	ghost.centered = target_sprite.centered
	ghost.global_position = Vector2(roundf(target_sprite.global_position.x), roundf(target_sprite.global_position.y))
	ghost.global_scale = target_sprite.global_scale
	ghost.z_index = target_sprite.z_index - 1
	ghost.modulate = _active_tint

	host_parent.add_child(ghost)

	var tween: Tween = ghost.create_tween()
	tween.tween_property(ghost, "modulate:a", 0.0, ghost_lifetime_sec)
	tween.tween_callback(ghost.queue_free)


func _process(delta: float) -> void:
	if _trail_remaining_sec <= 0.0:
		return
	_trail_remaining_sec = maxf(0.0, _trail_remaining_sec - delta)
	_spawn_cooldown_sec -= delta
	if _spawn_cooldown_sec <= 0.0:
		_spawn_cooldown_sec = _active_interval_sec
		emit_ghost()
