extends Node

# Global hitstop utility (30~60ms tactile freeze-frame on impacts/strikes).
# Registered as Autoload `HitstopManager` from res://scenes/components/HitstopManager.gd.

const DEFAULT_DURATION_MS: float = 45.0
const MIN_TIME_SCALE: float = 0.04

var _active: bool = false
var _end_ticks_msec: int = 0
var _saved_time_scale: float = 1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func trigger_hitstop(duration_ms: float = DEFAULT_DURATION_MS, freeze_scale: float = MIN_TIME_SCALE) -> void:
	var clamped_ms: float = clampf(duration_ms, 10.0, 180.0)
	var now_ms: int = Time.get_ticks_msec()
	var target_end: int = now_ms + int(roundf(clamped_ms))

	if not _active:
		_saved_time_scale = Engine.time_scale if Engine.time_scale > 0.1 else 1.0
		_active = true
		Engine.time_scale = clampf(freeze_scale, 0.01, 0.25)

	if target_end > _end_ticks_msec:
		_end_ticks_msec = target_end


func is_hitstop_active() -> bool:
	return _active


func cancel_hitstop() -> void:
	if not _active:
		return
	_active = false
	_end_ticks_msec = 0
	Engine.time_scale = _saved_time_scale


func _process(_delta: float) -> void:
	if not _active:
		return
	if Time.get_ticks_msec() >= _end_ticks_msec:
		cancel_hitstop()


func _exit_tree() -> void:
	cancel_hitstop()
