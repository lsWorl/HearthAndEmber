@tool
extends Node2D

const Scenery = preload("res://scripts/scenery_layers.gd")

@onready var _floor_layer: TileMapLayer = $FloorLayer
@onready var _wall_layer: TileMapLayer = $WallLayer
@onready var _ambient_modulate: CanvasModulate = $AmbientModulate
@onready var _hearth_anchor: Marker2D = $hearth_light_anchor
@onready var _hearth_light: PointLight2D = $HearthGlowLight
@onready var _hearth_core_light: PointLight2D = $HearthCoreLight
@onready var _hearth_sparks: GPUParticles2D = $HearthSparks
@onready var _anvil_sprite: Sprite2D = $Props/ForgeAnvil
@onready var _barton_sprite: Sprite2D = $Props/BartonVisitor
@onready var _martha_zone: InteractableZone = $Interactables/npc_martha

const MORNING_MODULATE: Color = Color(0.91, 0.79, 0.72, 1.0)
const RAIN_NIGHT_MODULATE: Color = Color(0.68, 0.62, 0.69, 1.0)

var _flicker_time: float = 0.0
var _anvil_flash_tween: Tween = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_shop_tilemap()
	if _hearth_sparks != null:
		_hearth_sparks.emitting = true
	if not Engine.is_editor_hint():
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null:
			gs.connect("state_changed", _on_state_changed)
			gs.connect("stage_changed", _on_stage_changed)
		_sync_shop_actors()


func _process(delta: float) -> void:
	_flicker_time += delta
	# Quantized 20Hz hearth glow sampling per POLISH_SPEC §2
	var t: float = floorf(_flicker_time * 20.0) / 20.0
	if _hearth_light != null:
		var base_pos: Vector2 = _hearth_anchor.position if _hearth_anchor != null else Vector2(106.0, 88.0)
		var energy_raw: float = 0.74 + 0.065 * sin(TAU * 1.47 * t) + 0.035 * sin(TAU * 3.10 * t + 0.8)
		_hearth_light.energy = clampf(roundf(energy_raw * 32.0) / 32.0, 0.625, 0.875)
		_hearth_light.position = base_pos + Vector2(
			roundf(sin(TAU * 0.77 * t)),
			roundf(sin(TAU * 1.13 * t + 0.7))
		)
	if _hearth_core_light != null:
		_hearth_core_light.energy = 0.68 + 0.09 * cos(TAU * 1.1 * t)


func flash_anvil(duration_sec: float = 0.10) -> void:
	if _anvil_sprite == null or _anvil_sprite.material == null:
		return
	var mat: ShaderMaterial = _anvil_sprite.material as ShaderMaterial
	if mat == null:
		return
	if _anvil_flash_tween != null and _anvil_flash_tween.is_valid():
		_anvil_flash_tween.kill()
	mat.set_shader_parameter("flash_amount", 1.0)
	_anvil_flash_tween = create_tween()
	_anvil_flash_tween.tween_method(
		func(v: float) -> void: mat.set_shader_parameter("flash_amount", v),
		1.0,
		0.0,
		duration_sec
	)


func _build_shop_tilemap() -> void:
	Scenery.paint_tile_layers(_floor_layer, _wall_layer, Scenery.SHOP_ART, 9)


func _sync_shop_actors() -> void:
	if not is_inside_tree():
		return
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return
	var protag: String = str(gs.get("protagonist_id"))
	var stage: String = str(gs.get("stage_id"))
	var loop_cnt: int = int(gs.get("loop_count"))
	var weather: String = str(gs.get("weather_id"))

	if _ambient_modulate != null:
		_ambient_modulate.color = RAIN_NIGHT_MODULATE if weather == "rain" else MORNING_MODULATE
		if bool(gs.get("act1_active")) and weather == "cold_cloud":
			_ambient_modulate.color = Color("#9ba5b9")

	if _barton_sprite != null:
		var show_barton: bool = (protag == "erin") and (stage == "erin_forge" or stage == "erin_sell")
		_barton_sprite.visible = show_barton

	if _martha_zone != null:
		var show_martha: bool = (protag == "noah") and (loop_cnt >= 2)
		_martha_zone.visible = show_martha
		_martha_zone.interaction_enabled = show_martha
	$SceneryAtmosphere.refresh_theme()


func _on_state_changed(_revision: int) -> void:
	if not GameState.act1_active or GameState.map_ready:
		_sync_shop_actors()


func _on_stage_changed(_prev: String, _next: String) -> void:
	_on_state_changed(0)
