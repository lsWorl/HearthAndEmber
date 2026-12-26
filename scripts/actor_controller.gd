class_name ActorController
extends CharacterBody2D

signal highlighted_interactable_changed(interact_id: String, display_label: String)
signal enemy_struck(enemy: Node, damage: int, knockback_dir: Vector2)

const MOVE_SPEED: float = 88.0
const INTERACT_RADIUS: float = 24.0
const DODGE_SPEED: float = 160.0
const DODGE_DURATION_SEC: float = 0.20
const DODGE_COOLDOWN_SEC: float = 0.80
const ATTACK_COOLDOWN_SEC: float = 0.45
const ATTACK_ANIM_SEC: float = 0.22
const ATTACK_RANGE_PX: float = 26.0
const ATTACK_COS_HALF_ANGLE: float = 0.70710678 # cos(45 deg)
const ATTACK_DAMAGE: int = 10
const FOOTSTEP_INTERVAL_SEC: float = 0.28

@export var actor_id: String = "erin"
@export var body_color: Color = Color(0.86, 0.48, 0.28, 1.0)
@export var sprite_placeholder_path: String = "res://assets/sprites/erin_walk.png"
@export var walk_texture_path: String = ""
@export var attack_texture_path: String = ""
@export var combat_enabled: bool = false

var can_move: bool = true
var facing_direction: Vector2 = Vector2.DOWN

var _current_interactable: InteractableZone = null
var _interactables: Array[InteractableZone] = []
var _facing_name: String = "down"
var _anim_player: AnimationPlayer = null
var _sprite: Sprite2D = null
var _pixel_sprite_offset: Vector2 = Vector2.ZERO
var _ghost_trail: GhostTrail = null
var _bark_label: Label = null
var _bark_timer: float = 0.0

var _footstep_timer: float = 0.0
var _dodge_remaining_sec: float = 0.0
var _dodge_cooldown_sec: float = 0.0
var _dodge_dir: Vector2 = Vector2.DOWN
var _attack_remaining_sec: float = 0.0
var _attack_cooldown_sec: float = 0.0
var _walk_tex: Texture2D = null
var _attack_tex: Texture2D = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	_anim_player = get_node_or_null("AnimationPlayer") as AnimationPlayer
	_sprite = get_node_or_null("Sprite2D") as Sprite2D
	_ghost_trail = get_node_or_null("GhostTrail") as GhostTrail
	_bark_label = get_node_or_null("BarkLabel") as Label
	if _bark_label != null:
		_bark_label.visible = false

	if _sprite != null and _sprite.texture != null:
		_walk_tex = _sprite.texture
	elif not walk_texture_path.is_empty() and ResourceLoader.exists(walk_texture_path):
		_walk_tex = load(walk_texture_path) as Texture2D

	if not attack_texture_path.is_empty() and ResourceLoader.exists(attack_texture_path):
		_attack_tex = load(attack_texture_path) as Texture2D

	_update_visual_state(false)


func set_interactables(zones: Array[InteractableZone]) -> void:
	_clear_highlight()
	_interactables.clear()
	for zone: InteractableZone in zones:
		if is_instance_valid(zone):
			_interactables.append(zone)
	_refresh_nearest_interactable()


func get_highlighted_interactable() -> InteractableZone:
	if _current_interactable != null and is_instance_valid(_current_interactable):
		return _current_interactable
	return null


func is_dodging() -> bool:
	return _dodge_remaining_sec > 0.0


func show_bark(text: String, duration_sec: float = 2.6) -> void:
	if _bark_label == null:
		return
	if text.is_empty():
		_bark_label.visible = false
		_bark_timer = 0.0
		return
	_bark_label.text = text
	_bark_label.visible = true
	_bark_timer = duration_sec


func _physics_process(delta: float) -> void:
	_tick_timers(delta)

	if not can_move:
		velocity = Vector2.ZERO
		_update_visual_state(false)
		_refresh_nearest_interactable()
		return

	var input_vec: Vector2 = Input.get_vector("move_left", "move_right", "move_up", "move_down")

	# Combat / Dodge actions (Noah prototype)
	if combat_enabled:
		if Input.is_action_just_pressed("dodge") and _dodge_cooldown_sec <= 0.0 and _dodge_remaining_sec <= 0.0:
			_start_dodge(input_vec)
		elif Input.is_action_just_pressed("attack") and _attack_cooldown_sec <= 0.0 and _dodge_remaining_sec <= 0.0:
			_start_attack()

	if _dodge_remaining_sec > 0.0:
		velocity = _dodge_dir * DODGE_SPEED
		move_and_slide()
		_snap_sprite_to_world_pixel()
		_refresh_nearest_interactable()
		return

	var is_moving: bool = input_vec.length_squared() > 0.0
	if is_moving:
		var dir: Vector2 = input_vec.normalized()
		facing_direction = dir
		_facing_name = _dir_to_name(dir)
		var speed_mult: float = 0.45 if _attack_remaining_sec > 0.0 else 1.0
		velocity = dir * MOVE_SPEED * speed_mult
		_footstep_timer -= delta
		if _footstep_timer <= 0.0 and _attack_remaining_sec <= 0.0:
			_footstep_timer = FOOTSTEP_INTERVAL_SEC
			var am: Node = get_node_or_null("/root/AudioManager")
			if am != null:
				am.call("play_sfx", &"footstep", -4.0, 0)
	else:
		velocity = Vector2.ZERO
		_footstep_timer = 0.06

	move_and_slide()
	_snap_sprite_to_world_pixel()
	_update_visual_state(is_moving)
	_refresh_nearest_interactable()


func _snap_sprite_to_world_pixel() -> void:
	if _sprite != null:
		var offset: Vector2 = global_position.round() - global_position
		_sprite.position += offset - _pixel_sprite_offset
		_pixel_sprite_offset = offset


func _tick_timers(delta: float) -> void:
	if _bark_timer > 0.0:
		_bark_timer = maxf(0.0, _bark_timer - delta)
		if _bark_timer <= 0.0 and _bark_label != null:
			_bark_label.visible = false

	if _dodge_cooldown_sec > 0.0:
		_dodge_cooldown_sec = maxf(0.0, _dodge_cooldown_sec - delta)
	if _dodge_remaining_sec > 0.0:
		_dodge_remaining_sec = maxf(0.0, _dodge_remaining_sec - delta)

	if _attack_cooldown_sec > 0.0:
		_attack_cooldown_sec = maxf(0.0, _attack_cooldown_sec - delta)
	if _attack_remaining_sec > 0.0:
		_attack_remaining_sec = maxf(0.0, _attack_remaining_sec - delta)
		if _attack_remaining_sec <= 0.0:
			_restore_walk_texture()


func _start_dodge(input_vec: Vector2) -> void:
	_dodge_dir = input_vec.normalized() if input_vec.length_squared() > 0.0 else facing_direction.normalized()
	facing_direction = _dodge_dir
	_facing_name = _dir_to_name(_dodge_dir)
	_dodge_remaining_sec = DODGE_DURATION_SEC
	_dodge_cooldown_sec = DODGE_COOLDOWN_SEC
	if _ghost_trail != null:
		_ghost_trail.start_trail(DODGE_DURATION_SEC, 0.04, Color(0.55, 0.88, 1.0, 0.62))
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null:
		am.call("play_sfx", &"sfx_noah_dodge", 0.0, 0)
	if get_tree() != null:
		get_tree().call_group("playtest_logger", "record_combat_action", &"dodge")


func _start_attack() -> void:
	_attack_remaining_sec = ATTACK_ANIM_SEC
	_attack_cooldown_sec = ATTACK_COOLDOWN_SEC
	if _sprite != null and _attack_tex != null:
		_sprite.texture = _attack_tex
		var row: int = _facing_name_to_row(_facing_name)
		_sprite.frame = row * 3 + 1

	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null:
		am.call("play_sfx", &"sfx_sword_swing", 0.0, 0)
	if get_tree() != null:
		get_tree().call_group("playtest_logger", "record_combat_action", &"swing")

	# Cone melee hit check (26px, +-45 deg around facing_direction)
	var forward: Vector2 = facing_direction.normalized()
	var enemies: Array[Node] = get_tree().get_nodes_in_group("enemies")
	var hit_any: bool = false
	for enemy_node: Node in enemies:
		if not (enemy_node is Node2D) or not is_instance_valid(enemy_node):
			continue
		var enemy_2d: Node2D = enemy_node as Node2D
		if not enemy_2d.visible:
			continue
		var to_enemy: Vector2 = enemy_2d.global_position - global_position
		var dist: float = to_enemy.length()
		if dist > ATTACK_RANGE_PX:
			continue
		var dir_to_enemy: Vector2 = to_enemy / dist if dist > 0.001 else forward
		if forward.dot(dir_to_enemy) >= ATTACK_COS_HALF_ANGLE or dist <= 10.0:
			hit_any = true
			if enemy_2d.has_method("take_hit"):
				enemy_2d.call("take_hit", ATTACK_DAMAGE, dir_to_enemy)
			enemy_struck.emit(enemy_2d, ATTACK_DAMAGE, dir_to_enemy)

	if hit_any:
		var hm: Node = get_node_or_null("/root/HitstopManager")
		if hm != null:
			hm.call("trigger_hitstop", 45.0)
		var cam_shake: CameraShake = _find_camera_shake()
		if cam_shake != null:
			cam_shake.shake_light()


func _restore_walk_texture() -> void:
	if _sprite != null and _walk_tex != null:
		_sprite.texture = _walk_tex


func _find_camera_shake() -> CameraShake:
	var shakes: Array[Node] = get_tree().get_nodes_in_group("camera_shake")
	if not shakes.is_empty() and shakes[0] is CameraShake:
		return shakes[0] as CameraShake
	return null


func _facing_name_to_row(name_str: String) -> int:
	match name_str:
		"up": return 1
		"left": return 2
		"right": return 3
		_: return 0


func _dir_to_name(dir: Vector2) -> String:
	if absf(dir.x) > absf(dir.y):
		return "right" if dir.x > 0.0 else "left"
	return "down" if dir.y >= 0.0 else "up"


func _update_visual_state(is_moving: bool) -> void:
	if _attack_remaining_sec > 0.0 and _sprite != null and _attack_tex != null:
		var row: int = _facing_name_to_row(_facing_name)
		var progress: float = 1.0 - (_attack_remaining_sec / ATTACK_ANIM_SEC)
		var col: int = 0 if progress < 0.25 else (1 if progress < 0.72 else 2)
		_sprite.frame = row * 3 + col
		return

	var indicator: ColorRect = get_node_or_null("FacingMarker") as ColorRect
	if indicator != null:
		var offset: Vector2 = facing_direction.normalized() * 6.0
		indicator.position = Vector2(-2.0, -9.0) + offset

	if _anim_player != null:
		var anim_name: String = "%s_%s" % ["walk" if is_moving else "idle", _facing_name]
		if _anim_player.has_animation(anim_name) and _anim_player.current_animation != anim_name:
			_anim_player.play(anim_name)


func _refresh_nearest_interactable() -> void:
	var best_zone: InteractableZone = null
	var best_dist_sq: float = INTERACT_RADIUS * INTERACT_RADIUS
	const EPSILON: float = 0.0001

	for zone: InteractableZone in _interactables:
		if not is_instance_valid(zone) or not zone.visible or not zone.interaction_enabled:
			continue
		var dist_sq: float = global_position.distance_squared_to(zone.get_interaction_center())
		if dist_sq > (INTERACT_RADIUS * INTERACT_RADIUS) + EPSILON:
			continue
		if best_zone == null:
			best_zone = zone
			best_dist_sq = dist_sq
		elif dist_sq < best_dist_sq - EPSILON:
			best_zone = zone
			best_dist_sq = dist_sq
		elif absf(dist_sq - best_dist_sq) <= EPSILON:
			if zone.interact_id < best_zone.interact_id:
				best_zone = zone
				best_dist_sq = dist_sq

	if best_zone != _current_interactable:
		if _current_interactable != null and is_instance_valid(_current_interactable):
			_current_interactable.set_highlighted(false)
		_current_interactable = best_zone
		if _current_interactable != null:
			_current_interactable.set_highlighted(true)
			highlighted_interactable_changed.emit(_current_interactable.interact_id, _current_interactable.display_label)
		else:
			highlighted_interactable_changed.emit("", "")


func _clear_highlight() -> void:
	if _current_interactable != null and is_instance_valid(_current_interactable):
		_current_interactable.set_highlighted(false)
	_current_interactable = null
	highlighted_interactable_changed.emit("", "")
