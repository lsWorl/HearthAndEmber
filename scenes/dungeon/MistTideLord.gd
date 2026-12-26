extends Node2D

enum State { APPROACH, SLAM_WINDUP, LUNGE_WINDUP, LUNGE, RECOVERY, SACRIFICE }

const BARTON_TEXTURE: Texture2D = preload("res://assets/props/barton_npc.png")
const BODY_PATH: String = "res://assets/act1/mist_tide_lord.png"
const ARENA: Rect2 = Rect2(250, 74, 180, 141)
const SLAM_RADIUS: float = 44.0
const LUNGE_LENGTH: float = 83.0
const LUNGE_WIDTH: float = 28.0
const COLD_INK: Color = Color("#141c25")
const RED_EDGE: Color = Color("#fd746c")

var hp: int = 100
var _config: Dictionary = {}
var _target: ActorController
var _epoch: int = -1
var _state: State = State.APPROACH
var _clock: float = 0.0
var _flash: float = 0.0
var _world_time: float = 0.0
var _origin: Vector2
var _direction: Vector2 = Vector2.LEFT
var _distance: float = LUNGE_LENGTH
var _swing_count: int = 0
var _damaged_this_attack: bool = false
var _guard_position: Vector2
var _guard_start: Vector2
var _barton_position: Vector2 = Vector2(417, 172)
var _body: Texture2D


func setup(target: ActorController, epoch: int, config: Dictionary) -> void:
	_target = target
	_epoch = epoch
	_config = config
	hp = int(config["max_hp"])


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_to_group("enemies")
	if ResourceLoader.exists(BODY_PATH):
		_body = load(BODY_PATH) as Texture2D


func take_hit(damage: int, _knockback_direction: Vector2) -> void:
	if damage <= 0 or _state == State.SACRIFICE or GameState.stage_id != "act1_boss" or GameState.scene_epoch != _epoch:
		return
	var threshold: int = int(_config["phase_two_hp"])
	hp = maxi(threshold, hp - damage)
	_flash = 0.095
	AudioManager.play_sfx(&"sfx_sword_hit")
	_check_phase_change()


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_target) or GameState.scene_epoch != _epoch:
		return
	if _state == State.SACRIFICE:
		_draw_cutscene_movement()
		queue_redraw()
		return
	if GameState.stage_id != "act1_boss" or not _target.can_move:
		return
	_world_time += delta
	_flash = maxf(0.0, _flash - delta)
	_clock += delta
	match _state:
		State.APPROACH:
			_approach(delta)
		State.SLAM_WINDUP:
			if _clock >= float(_config["slam_windup_sec"]):
				_strike_in_area(_target.global_position.distance_to(_origin) <= SLAM_RADIUS, int(_config["slam_damage"]))
				_finish_attack()
		State.LUNGE_WINDUP:
			if _clock >= float(_config["lunge_windup_sec"]):
				_change(State.LUNGE)
		State.LUNGE:
			var traveled: float = minf(1.0, _clock / 0.22) * _distance
			global_position = _origin + _direction * traveled
			var offset: Vector2 = _target.global_position - _origin
			var along: float = offset.dot(_direction)
			_strike_in_area(along >= -5.0 and along <= traveled + 5.0 and absf(offset.cross(_direction)) <= LUNGE_WIDTH * 0.5, int(_config["lunge_damage"]))
			if _clock >= 0.22:
				_finish_attack()
		State.RECOVERY:
			if _clock >= float(_config["recovery_sec"]):
				_change(State.APPROACH)
	queue_redraw()


func _approach(delta: float) -> void:
	if _target.global_position.x < 205.0:
		return
	var to_target: Vector2 = _target.global_position - global_position
	if to_target.length() > 65.0 and _clock < 2.0:
		global_position = _clamp_arena(global_position.move_toward(_target.global_position, 36.0 * delta))
		return
	_origin = global_position
	_direction = to_target.normalized() if to_target.length_squared() > 0.01 else Vector2.LEFT
	var edge: Vector2 = _clamp_arena(_origin + _direction * LUNGE_LENGTH)
	_distance = _origin.distance_to(edge)
	if _distance > 0.1:
		_direction = _origin.direction_to(edge)
	_damaged_this_attack = false
	_change(State.SLAM_WINDUP if _swing_count % 2 == 0 else State.LUNGE_WINDUP)


func _strike_in_area(inside: bool, damage: int) -> void:
	if not inside or _damaged_this_attack or _target.is_dodging():
		return
	_damaged_this_attack = true
	if GameState.apply_act1_boss_hit(damage, _epoch):
		AudioManager.play_sfx(&"sfx_sword_hit")
		HitstopManager.trigger_hitstop(55.0)
		var camera: Node = get_tree().get_first_node_in_group("camera_shake")
		if camera is CameraShake:
			(camera as CameraShake).shake_medium()


func _finish_attack() -> void:
	_swing_count += 1
	_change(State.RECOVERY)
	_check_phase_change()


func _check_phase_change() -> void:
	if hp > int(_config["phase_two_hp"]) or _swing_count < 2 or GameState.scene_epoch != _epoch:
		return
	_change(State.SACRIFICE)
	_guard_position = _barton_position.move_toward(global_position, 20.0)
	_guard_start = _target.global_position
	_target.can_move = false
	GameState.begin_act1_sacrifice(_epoch)


func _draw_cutscene_movement() -> void:
	if GameState.stage_id != "act1_sacrifice":
		return
	var elapsed: float = GameState.story_elapsed_sec
	_target.global_position = _guard_start.lerp(_guard_position, smoothstep(0.44, 1.25, elapsed)).round()
	_target.facing_direction = _target.global_position.direction_to(global_position)


func _change(next: State) -> void:
	_state = next
	_clock = 0.0


func _clamp_arena(point: Vector2) -> Vector2:
	return point.clamp(ARENA.position, ARENA.end)


func _draw() -> void:
	if not is_instance_valid(_target):
		return
	if _state == State.SLAM_WINDUP:
		var windup: float = float(_config["slam_windup_sec"])
		var ratio: float = minf(1.0, _clock / windup)
		draw_circle(Vector2.ZERO, SLAM_RADIUS, Color(0.9, 0.15, 0.15, 0.12 + 0.14 * ratio))
		draw_arc(Vector2.ZERO, SLAM_RADIUS, 0.0, TAU, 32, RED_EDGE, 2.0)
		draw_arc(Vector2.ZERO, SLAM_RADIUS - 4.0, -PI * 0.5, -PI * 0.5 + TAU * ratio, 32, RED_EDGE, 1.0)
	elif _state in [State.LUNGE_WINDUP, State.LUNGE]:
		var normal: Vector2 = _direction.orthogonal() * (LUNGE_WIDTH * 0.5)
		var start: Vector2 = to_local(_origin)
		var end: Vector2 = start + _direction * _distance
		var hull: PackedVector2Array = PackedVector2Array([start + normal, end + normal, end - normal, start - normal])
		draw_colored_polygon(hull, Color(0.9, 0.15, 0.15, 0.23))
		hull.append(start + normal)
		draw_polyline(hull, RED_EDGE, 2.0)
	elif _state == State.RECOVERY and _clock < 0.22 and _swing_count % 2 == 1:
		draw_arc(Vector2.ZERO, lerpf(14.0, SLAM_RADIUS, _clock / 0.22), 0, TAU, 32, Color(RED_EDGE, 1.0 - _clock / 0.22), 2.0)

	var flash: bool = _flash > 0
	var color: Color = Color.WHITE if flash else Color("#526265")
	var armor: Color = Color.WHITE if flash else Color("#8e9d98")
	var eyes: Color = Color("#ff7b64") if hp <= int(_config["phase_two_hp"]) else Color("#ffbc83")
	draw_rect(Rect2(-22, 2, 44, 6), Color(0.08, 0.09, 0.13, 0.85))
	if _body != null:
		draw_texture_rect(_body, Rect2(-48, -67, 96, 72), false, Color(1.55, 1.55, 1.55) if flash else Color.WHITE)
	else:
		draw_colored_polygon(PackedVector2Array([
			Vector2(-27, -5), Vector2(-23, -28), Vector2(-11, -42), Vector2(-7, -31),
			Vector2(7, -31), Vector2(11, -42), Vector2(23, -28), Vector2(27, -5),
			Vector2(15, 5), Vector2(6, -1), Vector2(-6, -1), Vector2(-15, 5)
		]), color)
		draw_rect(Rect2(-17, -26, 34, 11), armor)
		draw_rect(Rect2(-12, -17, 24, 11), COLD_INK if not flash else Color.WHITE)
		draw_rect(Rect2(-12, -19, 5, 2), eyes)
		draw_rect(Rect2(7, -19, 5, 2), eyes)
	if _state != State.SACRIFICE:
		draw_texture_rect(BARTON_TEXTURE, Rect2(to_local(_barton_position) + Vector2(-12, -24), Vector2(24, 24)), false)
		draw_rect(Rect2(-26, -53, 52, 5), COLD_INK)
		draw_rect(Rect2(-25, -52, floorf(50.0 * float(hp) / float(_config["max_hp"])), 3), eyes)
		draw_rect(Rect2(-5, -53, 1, 5), Color("#f4ddbc"))
	else:
		_draw_sacrifice()


func _draw_sacrifice() -> void:
	var elapsed: float = GameState.story_elapsed_sec
	if GameState.stage_id == "noah_awakening":
		elapsed = float(_config["sacrifice_sec"])
	var barton: Vector2 = to_local(_barton_position) + Vector2(0, roundf(clampf(elapsed * 12.0, 0.0, 8.0)))
	draw_set_transform(barton, lerpf(0.0, 1.36, clampf(elapsed / 0.6, 0.0, 1.0)))
	draw_texture_rect(BARTON_TEXTURE, Rect2(-12, -24, 24, 24), false)
	draw_set_transform(Vector2.ZERO)
	if elapsed >= 0.72 and elapsed <= 1.84:
		var edge: Vector2 = to_local(_guard_position) + Vector2(0, -10)
		var attack_ratio: float = smoothstep(0.72, 1.55, elapsed)
		var opacity: float = (1.0 - smoothstep(1.55, 1.84, elapsed)) * (0.22 + attack_ratio * 0.58)
		draw_line(Vector2(0, -26), Vector2(0, -26).lerp(edge, attack_ratio), Color(RED_EDGE, opacity), 3.0)
	if elapsed >= 1.55:
		var blade: Vector2 = to_local(_guard_position) + Vector2(0, -12)
		var separation: float = minf(18.0, (elapsed - 1.55) * 46.0)
		draw_line(blade + Vector2(-4 - separation, 5), blade + Vector2(-1 - separation, 0), Color("#eadacd"), 2.0)
		draw_line(blade + Vector2(3 + separation, -2), blade + Vector2(9 + separation, -9), Color("#fff9de"), 2.0)
		for i: int in range(16):
			var drift: float = maxf(0.0, elapsed - 1.55) * (21.0 + i * 3.0)
			var leaf: Vector2 = blade + (Vector2.from_angle(i * 2.4) * drift + Vector2(0, elapsed * 3)).round()
			draw_rect(Rect2(leaf, Vector2(2, 1)), Color("#c88262") if i % 3 == 0 else Color("#56694d"))

