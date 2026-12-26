@tool
extends Node2D

const Scenery = preload("res://scripts/scenery_layers.gd")

signal npc_proximity_entered(npc_id: String, map_id: String, radius_px: float)

const DUSK_CLEAR_MODULATE: Color = Color(0.96, 0.82, 0.71, 1.0)
const NIGHT_RAIN_MODULATE: Color = Color(0.53, 0.61, 0.83, 1.0)
const SPLASH_INTERVAL_SEC: float = 0.24

@onready var _ground_layer: TileMapLayer = $GroundLayer
@onready var _building_layer: TileMapLayer = $BuildingLayer
@onready var _weather_modulate: CanvasModulate = $WeatherModulate
@onready var _rain_particles: GPUParticles2D = $RainParticles
@onready var _rain_tint_veil: ColorRect = $RainTintVeil
@onready var _shop_window_glow: PointLight2D = $ShopWindowGlow
@onready var _shop_shutters_rect: ColorRect = $ShopShuttersOverlay
@onready var _puddles_root: Node2D = $PuddleSplashes
@onready var _barton_prox: Area2D = $ProximityTriggers/BartonBarkArea
@onready var _martha_prox: Area2D = $ProximityTriggers/MarthaBarkArea
@onready var _toby_prox: Area2D = $ProximityTriggers/TobyBarkArea

var _is_rain_night: bool = false
var _splash_timer: float = 0.0
var _splash_index: int = 0
var _standalone_camera: Camera2D = null
var _standalone_actor: ActorController = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_street_tilemap()

	if Engine.is_editor_hint():
		apply_weather_state("dusk", "clear")
		return

	_connect_proximity_triggers()

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.connect("state_changed", _on_game_state_changed)
		gs.connect("stage_changed", _on_stage_changed)
		apply_weather_state(str(gs.get("time_of_day")), str(gs.get("weather_id")))
	else:
		apply_weather_state("dusk", "clear")

	if get_parent() == get_tree().root:
		_setup_standalone_preview()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if _is_rain_night and _puddles_root != null:
		var puddles: Array[Node] = _puddles_root.get_children()
		if not puddles.is_empty():
			_splash_timer += delta
			if _splash_timer >= SPLASH_INTERVAL_SEC:
				_splash_timer -= SPLASH_INTERVAL_SEC
				var p_node: Node = puddles[_splash_index % puddles.size()]
				_splash_index = (_splash_index + 1) % puddles.size()
				if p_node is GPUParticles2D:
					(p_node as GPUParticles2D).restart()

	if _standalone_camera != null and _standalone_actor != null and is_instance_valid(_standalone_actor):
		_standalone_camera.position = Vector2(240.0, 135.0)


func apply_weather_state(time_of_day: String, weather_id: String) -> void:
	_is_rain_night = (weather_id == "rain") or (not GameState.act1_active and time_of_day == "night")
	if _weather_modulate != null:
		_weather_modulate.color = NIGHT_RAIN_MODULATE if _is_rain_night else DUSK_CLEAR_MODULATE
		if GameState.act1_active:
			match weather_id:
				"dense_fog":
					_weather_modulate.color = Color("#abbfbe")
				"cold_cloud":
					_weather_modulate.color = Color("#acb7cf") if time_of_day == "night" else Color("#d6d9e1")
				"storm_cloud":
					_weather_modulate.color = Color("#aaa78e")
				"red_mist":
					_weather_modulate.color = Color("#c29197")
	if _rain_particles != null:
		_rain_particles.emitting = _is_rain_night
		_rain_particles.visible = _is_rain_night
	if _rain_tint_veil != null:
		_rain_tint_veil.visible = _is_rain_night
	if _shop_window_glow != null:
		_shop_window_glow.visible = _is_rain_night or (GameState.act1_active and time_of_day == "night")
	if _shop_shutters_rect != null:
		_shop_shutters_rect.visible = false
	$SceneryAtmosphere.refresh_theme()


func is_rain_night_active() -> bool:
	return _is_rain_night


func _connect_proximity_triggers() -> void:
	if _barton_prox != null:
		_barton_prox.body_entered.connect(_on_npc_proximity_body_entered.bind("barton"))
	if _martha_prox != null:
		_martha_prox.body_entered.connect(_on_npc_proximity_body_entered.bind("martha"))
	if _toby_prox != null:
		_toby_prox.body_entered.connect(_on_npc_proximity_body_entered.bind("toby"))


func _on_npc_proximity_body_entered(body: Node, npc_id: String) -> void:
	if not (body is ActorController):
		return
	var actor: ActorController = body as ActorController
	if actor.actor_id != "noah":
		return
	# Single-authority ambient barks are owned by PresentationDirector (radius/cooldown/suppression).
	npc_proximity_entered.emit(npc_id, "town_street", 36.0)


func _on_game_state_changed(_revision: int) -> void:
	if not is_inside_tree():
		return
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and (not bool(gs.get("act1_active")) or bool(gs.get("map_ready"))):
		apply_weather_state(str(gs.get("time_of_day")), str(gs.get("weather_id")))


func _on_stage_changed(_prev: String, _next: String) -> void:
	_on_game_state_changed(0)


func _setup_standalone_preview() -> void:
	var noah_packed: PackedScene = load("res://scenes/actors/noah.tscn") as PackedScene
	if noah_packed != null:
		var noah: ActorController = noah_packed.instantiate() as ActorController
		noah.name = "PreviewNoah"
		var spawn: Node2D = get_node_or_null("Spawns/noah_at_square") as Node2D
		noah.global_position = spawn.global_position if spawn != null else Vector2(210.0, 152.0)
		add_child(noah)
		_standalone_actor = noah
		var zones: Array[InteractableZone] = []
		var inter_root: Node = get_node_or_null("Interactables")
		if inter_root != null:
			for c: Node in inter_root.get_children():
				if c is InteractableZone:
					zones.append(c as InteractableZone)
		noah.set_interactables(zones)

	var cam := Camera2D.new()
	cam.position = Vector2(240.0, 135.0)
	cam.zoom = Vector2(4.0, 4.0)
	add_child(cam)
	_standalone_camera = cam


func _build_street_tilemap() -> void:
	Scenery.paint_tile_layers(_ground_layer, _building_layer, Scenery.STREET_ART, 12)
