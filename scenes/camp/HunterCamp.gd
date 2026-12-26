extends Node2D

const GROUND_PATH: String = "res://assets/act1/hunter_camp_ground.png"
const FOREGROUND_PATH: String = "res://assets/act1/hunter_camp_foreground.png"
const MARTHA: Texture2D = preload("res://assets/props/martha_npc.png")
const BARTON: Texture2D = preload("res://assets/props/barton_npc.png")
const BOUNDS: Rect2 = Rect2(0, 0, 480, 270)
const DAMP_STAGES: Array[String] = ["act1_rain_aid", "act1_rain_aid_push", "act1_tower_sleep"]

@onready var _zones: Node2D = $Interactables
@onready var _foreground: Sprite2D = $Foreground
@onready var _modulate: CanvasModulate = $Weather
var _ground_art: Texture2D
var _is_raining: bool = false
var _clock: float = 0.0
var _scene_epoch: int = -1
var _stage: String = ""


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if ResourceLoader.exists(GROUND_PATH):
		_ground_art = load(GROUND_PATH) as Texture2D
	if ResourceLoader.exists(FOREGROUND_PATH):
		_foreground.texture = load(FOREGROUND_PATH) as Texture2D
	_scene_epoch = GameState.scene_epoch
	GameState.state_changed.connect(_sync_story)
	_sync_story(GameState.revision)


func _sync_story(_revision: int) -> void:
	if not is_inside_tree() or GameState.scene_epoch != _scene_epoch:
		return
	_stage = GameState.stage_id
	_is_raining = GameState.weather_id == "rain"
	_modulate.color = Color("#889ac7") if _is_raining else Color("#fff1d6")
	var target: String = str(GameState.get_act1_beat().get("trigger_id", ""))
	for child: Node in _zones.get_children():
		var zone: InteractableZone = child as InteractableZone
		if zone != null:
			zone.interaction_enabled = target == zone.interact_id and not GameState.act1_finished
	queue_redraw()


func _process(delta: float) -> void:
	_clock += delta
	if _is_raining:
		queue_redraw()


func _draw() -> void:
	if _ground_art != null:
		draw_texture_rect(_ground_art, BOUNDS, false)
	else:
		_draw_camp_ground()
	if _stage == "act1_sword_delivery":
		draw_texture_rect(BARTON, Rect2(209, 116, 24, 29), false)
	if _stage in DAMP_STAGES:
		var cart: Vector2 = Vector2(128, 163) if _stage != "act1_tower_sleep" else Vector2(152, 149)
		draw_rect(Rect2(cart + Vector2(-12, -8), Vector2(25, 11)), Color("#3b2c2a"))
		draw_rect(Rect2(cart + Vector2(-10, -6), Vector2(21, 5)), Color("#89634d"))
		draw_circle(cart + Vector2(7, 3), 5, Color("#1d232b"))
		draw_circle(cart + Vector2(-8, 3), 5, Color("#1d232b"))
		draw_texture_rect(MARTHA, Rect2(cart + Vector2(-21, -20), Vector2(18, 24)), false)
		draw_rect(Rect2(182, 174, 11, 4), Color("#745447"))
	if _is_raining:
		_draw_rain()


func _draw_camp_ground() -> void:
	draw_rect(BOUNDS, Color("#24363b"))
	for i: int in range(70):
		var x: int = posmod(i * 61, 478)
		var y: int = 32 + posmod(i * 27, 196)
		draw_rect(Rect2(x, y, 10 + i % 7, 2), Color("#304343") if i % 2 == 0 else Color("#3a4d48"))
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, 143), Vector2(86, 110), Vector2(166, 121), Vector2(251, 99),
		Vector2(361, 111), Vector2(480, 100), Vector2(480, 204), Vector2(331, 196),
		Vector2(212, 208), Vector2(115, 193), Vector2(0, 206)
	]), Color("#536256"))
	draw_rect(Rect2(26, 137, 75, 45), Color("#302e2f"))
	for i: int in range(15):
		var x: int = 26 + i * 5
		draw_rect(Rect2(x, 138, 4, 42), Color("#896652") if i % 3 == 0 else Color("#715344"))
	draw_rect(Rect2(78, 116, 19, 24), Color("#463326"))
	draw_rect(Rect2(74, 115, 27, 3), Color("#b39568"))
	draw_colored_polygon(PackedVector2Array([
		Vector2(174, 128), Vector2(202, 85), Vector2(233, 128)
	]), Color("#87735c"))
	draw_line(Vector2(202, 87), Vector2(202, 129), Color("#453b36"), 2.0)
	draw_circle(Vector2(246, 143), 11, Color("#594a3e"))
	draw_circle(Vector2(246, 141), 4, Color("#f8a668"))
	draw_circle(Vector2(246, 140), 2, Color("#ffe1a0"))
	_draw_tower()
	draw_rect(Rect2(0, 47, 62, 82), Color("#202b39"))
	for i: int in range(5):
		draw_rect(Rect2(5 + i * 10, 59, 4, 8), Color("#d9a467"))
	for i: int in range(60):
		var x: int = posmod(i * 39, 471)
		var y: int = 188 + posmod(i * 29, 72)
		draw_rect(Rect2(x, y, 3 + i % 4, 1), Color("#647567") if i % 2 == 0 else Color("#192b36"))


func _draw_tower() -> void:
	draw_rect(Rect2(352, 56, 56, 84), Color("#3d3b44"))
	for i: int in range(10):
		draw_rect(Rect2(354 + (i % 2) * 7, 62 + i * 7, 50 - (i % 2) * 7, 2), Color("#626066"))
	draw_colored_polygon(PackedVector2Array([
		Vector2(345, 58), Vector2(380, 35), Vector2(415, 58)
	]), Color("#242838"))
	draw_rect(Rect2(371, 112, 15, 28), Color("#231f29"))
	draw_rect(Rect2(370, 77, 16, 12), Color("#dfa575"))
	draw_rect(Rect2(377, 77, 2, 12), Color("#62443c"))


func _draw_rain() -> void:
	for i: int in range(80):
		var y: float = fposmod(_clock * (130.0 + i % 4 * 13.0) + i * 29.0, 274.0)
		var x: float = fposmod(i * 73.0 - y * 0.29 + 480.0, 480.0)
		draw_line(Vector2(floorf(x), floorf(y)), Vector2(floorf(x - 3), floorf(y + 8)), Color(0.66, 0.76, 1.0, 0.33), 1.0)
	for i: int in range(8):
		var phase: float = fposmod(_clock * 1.85 + i * 0.173, 1.0)
		var center: Vector2 = Vector2(92 + i * 41, 171 + posmod(i * 11, 35))
		draw_arc(center, 1.0 + phase * 5.0, 0.0, TAU, 12, Color(0.65, 0.77, 0.98, (1.0 - phase) * 0.52))

