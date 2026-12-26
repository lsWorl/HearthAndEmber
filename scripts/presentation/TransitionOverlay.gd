extends CanvasLayer

const SCREEN_SIZE := Vector2(1920, 1080)
const WORLD_TO_UI := 4.0
const BLACK := Color("0c0a12")
const WHITE := Color("fff5df")

class Paint extends Control:
	var style_id: String = "fade"
	var strength: float = 0.0
	var warm: float = 0.0
	var cover_color: Color = BLACK
	var warm_position: Vector2 = Vector2(212, 142)
	var warm_radius: float = 20.0

	func _draw() -> void:
		if style_id == "vignette":
			for band in range(6):
				var inset: float = float(band) * 20.0
				var bounds := Rect2(Vector2(inset, inset), size - Vector2.ONE * inset * 2.0)
				draw_rect(bounds, Color(0.05, 0.03, 0.08, strength * (0.33 - band * 0.04)), false, 20.0)
		elif strength > 0.0:
			draw_rect(Rect2(Vector2.ZERO, size), Color(cover_color, strength))
		if warm > 0.0:
			for band in range(5):
				var radius: float = warm_radius * (1.0 - band * 0.16)
				var half_size := Vector2(radius, radius * 0.6).round()
				draw_rect(Rect2(warm_position - half_size, half_size * 2.0), Color(1.0, 0.46 + band * 0.08, 0.22, warm * 0.14))


class PixelCard extends Control:
	var waking: bool = false

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("242436"))
		if waking:
			draw_rect(Rect2(36, 0, 150, 117), Color("615369"))
			draw_rect(Rect2(42, 8, 135, 98), Color("bea88e"))
			draw_rect(Rect2(100, 8, 6, 98), Color("615369"))
			draw_rect(Rect2(0, 158, 480, 112), Color("514447"))
			draw_rect(Rect2(170, 128, 45, 42), Color("a57865"))
			draw_rect(Rect2(255, 128, 44, 42), Color("c39778"))
			draw_rect(Rect2(217, 120, 36, 31), Color("d7c1a0"))
			return
		draw_rect(Rect2(0, 0, 165, 180), Color("34465c"))
		draw_rect(Rect2(166, 0, 314, 190), Color("64473e"))
		draw_rect(Rect2(316, 91, 123, 100), Color("47343c"))
		draw_rect(Rect2(337, 124, 78, 54), Color("dd8453"))
		draw_rect(Rect2(362, 143, 34, 30), Color("ffe1a4"))
		draw_rect(Rect2(0, 192, 480, 78), Color("76564a"))
		draw_rect(Rect2(109, 95, 32, 85), Color("516a84"))
		draw_rect(Rect2(229, 91, 38, 90), Color("a97859"))
		draw_rect(Rect2(189, 120, 47, 15), Color("d4bd9b"))


var _art: TextureRect
var _placeholder: PixelCard
var _paint: Paint
var _subtitle: Label
var _end: ColorRect
var _title: Label
var _end_subtitle: Label
var _reverse: TextureRect
var _frames: Array[Texture2D] = []


func _ready() -> void:
	layer = 40
	_placeholder = PixelCard.new()
	_place(_placeholder)
	_placeholder.size = SCREEN_SIZE / WORLD_TO_UI
	_placeholder.scale = Vector2.ONE * WORLD_TO_UI
	_placeholder.hide()
	_art = TextureRect.new()
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_place(_art)
	_art.hide()
	_reverse = TextureRect.new()
	_reverse.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_place(_reverse)
	_reverse.hide()
	_paint = Paint.new()
	_place(_paint)
	_subtitle = _label(Vector2(144, 922), Vector2(1632, 92), 30)
	_subtitle.add_theme_color_override("font_outline_color", BLACK)
	_subtitle.add_theme_constant_override("outline_size", 5)
	add_child(_subtitle)
	_end = ColorRect.new()
	_end.color = BLACK
	_place(_end)
	_title = _label(Vector2(96, 390), Vector2(1728, 100), 64)
	_title.add_theme_color_override("font_color", Color("f4d4a1"))
	_end.add_child(_title)
	_end_subtitle = _label(Vector2(96, 526), Vector2(1728, 72), 28)
	_end.add_child(_end_subtitle)
	_end.hide()


func set_effect(style_id: String, alpha: float, color: Color = BLACK) -> void:
	_paint.style_id = style_id
	_paint.strength = clampf(alpha, 0.0, 1.0)
	_paint.cover_color = color
	_paint.queue_redraw()


func set_warm_light(alpha: float, center: Vector2, radius: float) -> void:
	_paint.warm = clampf(alpha, 0.0, 1.0)
	_paint.warm_position = (center * WORLD_TO_UI).round()
	_paint.warm_radius = radius * WORLD_TO_UI
	_paint.queue_redraw()


func set_subtitle(text: String) -> void:
	_subtitle.text = text


func show_cg(cg_id: String) -> void:
	var path: String = "res://assets/cg/%s.png" % cg_id
	_art.texture = load(path) as Texture2D if cg_id.is_valid_identifier() and ResourceLoader.exists(path, "Texture2D") else null
	_art.modulate.a = 1.0
	_art.visible = _art.texture != null
	_placeholder.waking = false
	_placeholder.modulate.a = 1.0
	_placeholder.visible = not _art.visible
	_placeholder.queue_redraw()


func show_waking(progress: float) -> void:
	_art.hide()
	_placeholder.waking = true
	_placeholder.modulate.a = clampf(progress, 0.0, 1.0)
	_placeholder.show()
	_placeholder.queue_redraw()


func set_art_alpha(alpha: float) -> void:
	_art.modulate.a = alpha
	_placeholder.modulate.a = alpha


func hide_art() -> void:
	_art.hide()
	_placeholder.hide()


func capture_reverse_frame() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var image: Image = get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		return
	image.resize(480, 270, Image.INTERPOLATE_NEAREST)
	if _frames.size() >= 6:
		_frames.pop_front()
	_frames.append(ImageTexture.create_from_image(image))


func show_reverse_frame(progress: float) -> void:
	if _frames.is_empty():
		return
	var index: int = mini(int(clampf(progress, 0.0, 1.0) * _frames.size()), _frames.size() - 1)
	_reverse.texture = _frames[_frames.size() - 1 - index]
	_reverse.show()


func clear_reverse() -> void:
	_reverse.hide()
	_reverse.texture = null
	_frames.clear()


func show_end_card(title: String, subtitle: String, alpha: float) -> void:
	_title.text = title
	_end_subtitle.text = subtitle
	_end.modulate.a = clampf(alpha, 0.0, 1.0)
	_end.show()


func _place(control: Control) -> void:
	control.size = SCREEN_SIZE
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	control.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(control)


func _label(at: Vector2, bounds: Vector2, font_size: int) -> Label:
	var label := Label.new()
	label.position = at
	label.size = bounds
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	label.add_theme_font_size_override("font_size", font_size)
	return label
