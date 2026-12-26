class_name BasicEnemy
extends CharacterBody2D

signal enemy_defeated(enemy_node: BasicEnemy)

const MAX_HP: int = 30
const CHASE_SPEED: float = 42.0
const AGGRO_RADIUS: float = 96.0
const ATTACK_RADIUS: float = 13.0
const WINDUP_SEC: float = 0.40
const ATTACK_COOLDOWN_SEC: float = 1.20
const KNOCKBACK_SPEED: float = 135.0
const KNOCKBACK_DURATION: float = 0.14

@onready var _sprite: Sprite2D = $Sprite2D
@onready var _hp_fill: ColorRect = $HpTrack/HpFill

var hp: int = MAX_HP
var _knockback_velocity: Vector2 = Vector2.ZERO
var _knockback_timer: float = 0.0
var _windup_timer: float = 0.0
var _attack_cd_timer: float = 0.0
var _flash_tween: Tween = null
var _bob_time: float = 0.0
var _alive: bool = true


func _ready() -> void:
	add_to_group("enemies")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	_update_hp_bar()


func take_hit(damage: int, knockback_dir: Vector2) -> void:
	if not _alive:
		return
	hp = maxi(0, hp - damage)
	_update_hp_bar()
	_trigger_hit_flash(0.10)

	var dir: Vector2 = knockback_dir.normalized() if knockback_dir.length_squared() > 0.001 else Vector2.RIGHT
	_knockback_velocity = dir * KNOCKBACK_SPEED
	_knockback_timer = KNOCKBACK_DURATION
	_windup_timer = 0.0

	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null:
		am.call("play_sfx", &"sfx_sword_hit", 0.0, 0)

	if hp <= 0:
		_alive = false
		enemy_defeated.emit(self)
		var death_tween: Tween = create_tween()
		death_tween.tween_property(self, "modulate:a", 0.0, 0.22)
		death_tween.tween_callback(queue_free)


func _physics_process(delta: float) -> void:
	if not _alive:
		return

	_bob_time += delta
	if _sprite != null:
		_sprite.position.y = -6.0 + sin(_bob_time * 4.5) * 1.2

	if _knockback_timer > 0.0:
		_knockback_timer = maxf(0.0, _knockback_timer - delta)
		velocity = _knockback_velocity * (_knockback_timer / KNOCKBACK_DURATION)
		move_and_slide()
		return

	if _attack_cd_timer > 0.0:
		_attack_cd_timer = maxf(0.0, _attack_cd_timer - delta)

	var target: ActorController = _find_player_target()
	if target == null:
		velocity = Vector2.ZERO
		return

	var to_target: Vector2 = target.global_position - global_position
	var dist: float = to_target.length()

	if _windup_timer > 0.0:
		velocity = Vector2.ZERO
		_windup_timer -= delta
		if _sprite != null:
			_sprite.modulate = Color(1.0, 0.62, 0.56, 1.0)
		if _windup_timer <= 0.0:
			if _sprite != null:
				_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
			_attack_cd_timer = ATTACK_COOLDOWN_SEC
			if dist <= ATTACK_RADIUS + 2.0 and not target.is_dodging():
				var am: Node = get_node_or_null("/root/AudioManager")
				if am != null:
					am.call("play_sfx", &"sfx_sword_hit", -2.0, 0)
				if GameState.stage_id in ["noah_patrol", "act1_clear_route"] and GameState.map_id == "graywood":
					GameState.dispatch_action("take_basic_hit", {}, GameState.scene_epoch)
		return

	if dist <= ATTACK_RADIUS and _attack_cd_timer <= 0.0:
		_windup_timer = WINDUP_SEC
		velocity = Vector2.ZERO
		return

	if dist <= AGGRO_RADIUS and dist > ATTACK_RADIUS * 0.8:
		velocity = (to_target / dist) * CHASE_SPEED
		if _sprite != null and absf(velocity.x) > 1.0:
			_sprite.flip_h = velocity.x < 0.0
		move_and_slide()
	else:
		velocity = Vector2.ZERO


func _trigger_hit_flash(duration_sec: float) -> void:
	if _sprite == null or _sprite.material == null:
		return
	var mat: ShaderMaterial = _sprite.material as ShaderMaterial
	if mat == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	mat.set_shader_parameter("flash_amount", 1.0)
	_flash_tween = create_tween()
	_flash_tween.tween_method(
		func(v: float) -> void: mat.set_shader_parameter("flash_amount", v),
		1.0,
		0.0,
		duration_sec
	)


func _update_hp_bar() -> void:
	if _hp_fill == null:
		return
	var ratio: float = clampf(float(hp) / float(MAX_HP), 0.0, 1.0)
	_hp_fill.size.x = roundf(18.0 * ratio)


func _find_player_target() -> ActorController:
	var parent_node: Node = get_parent()
	if parent_node != null:
		var local_noah: ActorController = parent_node.get_node_or_null("PreviewNoah") as ActorController
		if local_noah != null and is_instance_valid(local_noah):
			return local_noah
	var root_scene: Node = get_tree().current_scene
	if root_scene != null and root_scene.has_method("get_active_actor"):
		var active: Variant = root_scene.call("get_active_actor")
		if active is ActorController and is_instance_valid(active):
			return active as ActorController
	return null
