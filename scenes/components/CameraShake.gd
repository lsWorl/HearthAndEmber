class_name CameraShake
extends Node

enum ShakePreset {
	LIGHT,
	MEDIUM,
	HEAVY,
}

@export var target_camera: Camera2D = null
@export var pixel_snap: bool = true

var _remaining_sec: float = 0.0
var _duration_sec: float = 0.0
var _intensity_px: float = 0.0
var _sample_elapsed_sec: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	if target_camera == null and get_parent() is Camera2D:
		target_camera = get_parent() as Camera2D


func shake_preset(preset: ShakePreset) -> void:
	match preset:
		ShakePreset.LIGHT:
			shake(2.0, 0.12)
		ShakePreset.MEDIUM:
			shake(4.0, 0.20)
		ShakePreset.HEAVY:
			shake(7.0, 0.34)


func shake_light() -> void:
	shake_preset(ShakePreset.LIGHT)


func shake_medium() -> void:
	shake_preset(ShakePreset.MEDIUM)


func shake_heavy() -> void:
	shake_preset(ShakePreset.HEAVY)


func shake(intensity_px: float, duration_sec: float) -> void:
	if intensity_px <= 0.0 or duration_sec <= 0.0:
		return
	# Keep strongest active shake if overlapping
	if intensity_px >= _intensity_px or _remaining_sec <= 0.0:
		_intensity_px = intensity_px
		_duration_sec = duration_sec
		_remaining_sec = duration_sec
		_sample_elapsed_sec = 1.0 / 30.0
	else:
		_remaining_sec = maxf(_remaining_sec, duration_sec)


func stop_shake() -> void:
	_remaining_sec = 0.0
	_intensity_px = 0.0
	if target_camera != null and is_instance_valid(target_camera):
		target_camera.offset = Vector2.ZERO


func _process(delta: float) -> void:
	if target_camera == null or not is_instance_valid(target_camera):
		return
	if _remaining_sec <= 0.0:
		if target_camera.offset != Vector2.ZERO:
			target_camera.offset = Vector2.ZERO
		return

	_remaining_sec = maxf(0.0, _remaining_sec - delta)
	_sample_elapsed_sec += delta
	if _remaining_sec > 0.0 and _sample_elapsed_sec < 1.0 / 30.0:
		return
	_sample_elapsed_sec = fposmod(_sample_elapsed_sec, 1.0 / 30.0)
	var ratio: float = (_remaining_sec / _duration_sec) if _duration_sec > 0.0 else 0.0
	var current_mag: float = _intensity_px * ratio
	var ox: float = _rng.randf_range(-current_mag, current_mag)
	var oy: float = _rng.randf_range(-current_mag, current_mag)
	if pixel_snap:
		# Offset is in world pixels, so every sample moves the entire 4x lattice.
		ox = roundf(ox)
		oy = roundf(oy)
	target_camera.offset = Vector2(ox, oy)

	if _remaining_sec <= 0.0:
		target_camera.offset = Vector2.ZERO
		_intensity_px = 0.0
