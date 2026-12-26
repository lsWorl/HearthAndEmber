@tool
extends Node2D

const TILE_SIZE := Vector2i(16, 9)
const GLOW = preload("res://assets/props/hearth_glow_light.png")
const SHOP_ART = preload("res://assets/scenery/shop_layers.png")
const STREET_ART = preload("res://assets/scenery/street_layers.png")
const FOREST_ART = preload("res://assets/scenery/forest_layers.png")

@export_enum("shop", "street", "forest") var map_style: String = "shop"

var _timer: float = 0.0
var _sample: int = -1
var _night: bool = false
var _street_rain: bool = false
var _act1_weather: String = ""
var _act1_stage: String = ""
var _lamps: Array[PointLight2D] = []
var _ore: CanvasItem
var _herb: CanvasItem


static func paint_tile_layers(ground: TileMapLayer, back: TileMapLayer, art: Texture2D, split_row: int) -> void:
	var tileset := TileSet.new()
	tileset.tile_size = TILE_SIZE
	var atlas := TileSetAtlasSource.new()
	atlas.texture = art
	atlas.texture_region_size = TILE_SIZE
	var source: int = tileset.add_source(atlas)
	ground.tile_set = tileset
	back.tile_set = tileset
	ground.clear()
	back.clear()
	for y in range(floori(float(art.get_height()) / TILE_SIZE.y)):
		for x in range(floori(float(art.get_width()) / TILE_SIZE.x)):
			var coordinate := Vector2i(x, y)
			atlas.create_tile(coordinate)
			var target: TileMapLayer = back if y < split_row else ground
			target.set_cell(coordinate, source, coordinate)


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	match map_style:
		"shop":
			_lamp(Vector2(251, 131), Color("ffc181"), 0.48, 0.95)
			_lamp(Vector2(366, 133), Color("ffac71"), 0.47, 1.16)
			_lamp(Vector2(352, 77), Color("ffdea3"), 0.45, 1.38)
		"street":
			for point: Vector2 in [Vector2(53, 73), Vector2(151, 81), Vector2(344, 90), Vector2(410, 165)]:
				_lamp(point, Color("ffc46d"), 0.65, 1.18)
		"forest":
			_ore = get_node_or_null("../Interactables/forest_ore") as CanvasItem
			_herb = get_node_or_null("../Interactables/forest_herb") as CanvasItem
			_lamp(Vector2(178, 97), Color("b4e9eb"), 0.26, 0.55)
			_lamp(Vector2(296, 197), Color("a9ee91"), 0.21, 0.57)
			_lamp(Vector2(438, 127), Color("e45a4b"), 0.22, 1.1)
	refresh_theme()


func refresh_theme() -> void:
	if not is_inside_tree():
		return
	var state: Node = get_node_or_null("/root/GameState")
	var act1: bool = state != null and bool(state.get("act1_active"))
	_act1_weather = str(state.get("weather_id")) if act1 else ""
	_act1_stage = str(state.get("stage_id")) if act1 else ""
	_night = state != null and (str(state.get("weather_id")) == "rain" or str(state.get("time_of_day")) == "night")
	var street: Node = get_parent()
	if map_style == "street" and street.has_method("is_rain_night_active"):
		_street_rain = bool(street.call("is_rain_night_active"))
		if not act1:
			_night = _street_rain
	if map_style == "shop" and _lamps.size() == 3:
		_lamps[2].color = Color("88a8f0") if _night else Color("ffdea3")
	if map_style == "street":
		for lamp: PointLight2D in _lamps:
			lamp.energy = 0.78 if _night else 0.22
	queue_redraw()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_timer += delta
	var sample: int = int(_timer * 24.0)
	if sample == _sample:
		return
	_sample = sample
	if map_style == "forest" and _lamps.size() == 3:
		_lamps[0].enabled = is_instance_valid(_ore) and _ore.visible
		_lamps[1].enabled = is_instance_valid(_herb) and _herb.visible
		_lamps[2].energy = roundf((0.23 + 0.07 * sin(_timer * 1.55)) * 32.0) / 32.0
	queue_redraw()


func _draw() -> void:
	match map_style:
		"shop":
			_draw_shop()
		"street":
			_draw_street()
		"forest":
			_draw_forest()


func _draw_shop() -> void:
	var light: Color = Color(0.37, 0.56, 1.0, 0.041) if _night else Color(1.0, 0.75, 0.42, 0.057)
	_beam(Vector2(339, 68), Vector2(384, 68), Vector2(331, 177), Vector2(251, 174), light)
	_beam(Vector2(369, 68), Vector2(389, 68), Vector2(388, 149), Vector2(322, 157), Color(light, light.a * 0.65))
	for index in range(23):
		var travel: float = fposmod(_timer * (3.0 + index % 4) + index * 6.13, 86.0)
		var x: float = 280.0 + float(posmod(index * 29, 115)) - travel * 0.25
		var y: float = 165.0 - travel
		var opacity: float = sin(travel / 86.0 * PI) * (0.16 if _night else 0.25)
		draw_rect(Rect2(Vector2(floorf(x), floorf(y)), Vector2.ONE), Color(1.0, 0.78, 0.51, opacity))


func _draw_street() -> void:
	_waypost(Vector2(442, 161), true)
	if _act1_weather in ["dense_fog", "red_mist", "storm_cloud"]:
		var fog: Color = Color(0.81, 0.42, 0.44, 0.16) if _act1_weather == "red_mist" else Color(0.74, 0.88, 0.87, 0.19)
		var band_count: int = 5 if _act1_weather != "storm_cloud" else 2
		for index: int in range(band_count):
			var x: float = floorf(fposmod(index * 108.0 + _timer * 9.0, 620.0) - 92.0)
			draw_texture_rect(GLOW, Rect2(x, 88.0 + index * 17.0, 240.0, 34.0), false, fog)
		return
	if not _night:
		_beam(Vector2(235, 32), Vector2(310, 32), Vector2.ZERO + Vector2(174, 240), Vector2(15, 217), Color(1.0, 0.61, 0.29, 0.075))
		_beam(Vector2(438, 24), Vector2(480, 34), Vector2(433, 225), Vector2(281, 237), Color(1.0, 0.74, 0.46, 0.052))
		for index in range(36):
			var x: float = floorf(fposmod(index * 71.0 - _timer * (3.0 + index % 5), 480.0))
			var y: float = floorf(99.0 + fposmod(index * 23.0 + _timer * 4.0, 130.0))
			draw_rect(Rect2(x, y, 1, 1), Color(1.0, 0.77, 0.47, 0.22 + 0.1 * sin(_timer + index)))
		return
	if not _street_rain:
		return
	for index in range(4):
		var origin: Vector2 = [Vector2(132, 168), Vector2(246, 182), Vector2(328, 152), Vector2(388, 178)][index]
		_wet_reflection(origin, index)
	for band in range(2):
		for index in range(36):
			var speed: float = 110.0 + band * 76.0 + index % 3 * 18.0
			var x: float = floorf(fposmod(index * 73.0 + band * 9.0 - _timer * speed * 0.30, 495.0))
			var y: float = floorf(fposmod(index * 61.0 + _timer * speed, 280.0))
			var length: float = 4.0 + band * 3.0
			draw_line(Vector2(x, y), Vector2(x - 2.0 - band, y + length), Color(0.55, 0.73, 0.95, 0.14 + band * 0.12), 1.0)


func _wet_reflection(origin: Vector2, index: int) -> void:
	var x: float = origin.x
	var y: float = origin.y
	var grade := Color(0.43, 0.56, 0.75, 0.27)
	draw_colored_polygon(PackedVector2Array([Vector2(x - 19, y - 1), Vector2(x - 10, y - 4), Vector2(x + 11, y - 4), Vector2(x + 22, y), Vector2(x + 15, y + 4), Vector2(x - 21, y + 3)]), Color(0.13, 0.24, 0.36, 0.50))
	for row in range(6):
		var jitter: float = roundf(sin(_timer * 4.0 + index + row) * 3.0)
		var width: float = 30.0 - float(row) * 4.0
		draw_rect(Rect2(x - width * 0.5 + jitter, y - 3 + row, width, 1), grade)
	draw_rect(Rect2(x - 5 + roundf(sin(_timer * 3.0) * 2.0), y + 1, 10.0, 1.0), Color(1.0, 0.73, 0.42, 0.32))
	var ripple: float = fposmod(_timer * 1.8 + index * 0.26, 1.0)
	var radius: float = floorf(2.0 + ripple * 12.0)
	var ring := Color(0.70, 0.83, 1.0, 0.45 * (1.0 - ripple))
	draw_line(Vector2(x - radius, y), Vector2(x - radius + 3, y - 1), ring, 1.0)
	draw_line(Vector2(x + radius, y), Vector2(x + radius - 3, y + 1), ring, 1.0)


func _draw_forest() -> void:
	if _act1_weather not in ["red_mist", "storm_cloud"]:
		_beam(Vector2(134, 15), Vector2(179, 19), Vector2(220, 194), Vector2(171, 191), Color(0.73, 0.94, 0.80, 0.078))
		_beam(Vector2(209, 32), Vector2(226, 30), Vector2(308, 180), Vector2(276, 175), Color(0.65, 0.91, 0.91, 0.058))
	for band in range(3):
		for index in range(6):
			var x: float = floorf(fposmod(index * 103.0 + band * 30.0 + _timer * (5.0 + band * 2.0), 626.0)) - 75.0
			var y: float = 80.0 + band * 48.0 + floorf(sin(_timer * 0.55 + index) * 8.0)
			var size := Vector2(118.0 + index % 3 * 16.0, 11.0 + band * 3.0)
			var fog_tint: Color = Color(0.62, 0.88, 0.83, 0.085 + band * 0.015)
			if _act1_weather == "red_mist":
				fog_tint = Color(0.88, 0.36, 0.42, 0.16 + band * 0.025)
			elif _act1_weather == "dense_fog":
				fog_tint.a *= 2.0
			draw_texture_rect(GLOW, Rect2(Vector2(x, y), size), false, fog_tint)
	if _act1_stage in ["act1_ruin", "act1_sanctuary"]:
		_draw_act1_ruin()
	if is_instance_valid(_ore) and _ore.visible:
		_draw_glimmer(Vector2(173, 91))
	if is_instance_valid(_herb) and _herb.visible:
		_draw_glimmer(Vector2(299, 190))
	_waypost(Vector2(38, 154), false)
	var pulse: float = 0.34 + 0.22 * sin(_timer * 1.55)
	for side: float in [416.0, 458.0]:
		draw_rect(Rect2(side, 125, 2, 3), Color(0.55, 0.27, 0.20, 0.72))
		draw_rect(Rect2(side, 123, 2, 2), Color(0.94, 0.42, 0.27, pulse))


func _draw_act1_ruin() -> void:
	var cold_stone: Color = Color("#798782")
	var wet_stone: Color = Color("#444d4e")
	draw_rect(Rect2(351, 81, 44, 15), wet_stone)
	draw_rect(Rect2(352, 78, 42, 5), cold_stone)
	draw_rect(Rect2(362, 86, 20, 4), Color("#252d32"))
	draw_line(Vector2(353, 94), Vector2(390, 94), Color("#536149"), 2)
	for stair: int in range(4):
		draw_rect(Rect2(334 - stair * 2, 184 + stair * 3, 32 + stair * 4, 2), cold_stone.darkened(stair * 0.08))
	draw_rect(Rect2(328, 167, 43, 17), wet_stone)
	draw_rect(Rect2(337, 170, 25, 14), Color("#222932"))


func _draw_glimmer(point: Vector2) -> void:
	var glimmer: float = 0.18 + 0.43 * pow(maxf(0.0, sin(_timer * 2.1 + point.x)), 6.0)
	draw_rect(Rect2(point, Vector2.ONE), Color(0.83, 1.0, 0.85, glimmer))


func _waypost(at: Vector2, points_right: bool) -> void:
	draw_rect(Rect2(at + Vector2(-1, -11), Vector2(3, 16)), Color("442f36"))
	draw_rect(Rect2(at + Vector2(0, -10), Vector2(1, 14)), Color("9b7959"))
	var sign: PackedVector2Array
	if points_right:
		sign = PackedVector2Array([at + Vector2(-6, -14), at + Vector2(4, -14), at + Vector2(8, -11), at + Vector2(4, -8), at + Vector2(-6, -8)])
	else:
		sign = PackedVector2Array([at + Vector2(6, -14), at + Vector2(-4, -14), at + Vector2(-8, -11), at + Vector2(-4, -8), at + Vector2(6, -8)])
	draw_colored_polygon(sign, Color("84624e"))
	draw_line(at + Vector2(-4, -14), at + Vector2(4, -14), Color("b48b62"), 1.0)


func _beam(a: Vector2, b: Vector2, c: Vector2, d: Vector2, tint: Color) -> void:
	for strip in range(5):
		var k: float = float(strip) * 0.08
		var polygon := PackedVector2Array([a.lerp(b, k).round(), b.lerp(a, k).round(), c.lerp(d, k).round(), d.lerp(c, k).round()])
		draw_colored_polygon(polygon, tint)


func _lamp(at: Vector2, tint: Color, intensity: float, scale_factor: float) -> void:
	var lamp := PointLight2D.new()
	lamp.texture = GLOW
	lamp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	lamp.position = at
	lamp.color = tint
	lamp.texture_scale = scale_factor
	lamp.energy = intensity
	add_child(lamp)
	_lamps.append(lamp)
