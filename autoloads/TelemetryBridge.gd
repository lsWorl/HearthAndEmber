extends Node

## Non-intrusive PlaytestLogger lifecycle bridge.
## Can be registered as an Autoload or attached automatically by GameState without editing project.godot or mvp_root.gd.

const PlaytestLoggerScript = preload("res://scripts/telemetry/PlaytestLogger.gd")
const DEFAULT_OUTPUT_DIR := "user://playtest_logs"

@export var enabled: bool = true
@export_dir var output_directory: String = DEFAULT_OUTPUT_DIR

var _logger: PlaytestLogger = null
var _last_session_path: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("telemetry_bridge")
	if not enabled:
		return
	ensure_active_logger()
	if GameState != null and not GameState.stage_changed.is_connected(_on_stage_changed):
		GameState.stage_changed.connect(_on_stage_changed)


func ensure_active_logger() -> PlaytestLogger:
	if not enabled:
		return null
	# Reuse existing logger if already attached by another root/autoload.
	var existing: Array[Node] = get_tree().get_nodes_in_group("playtest_logger")
	for node: Node in existing:
		if node is PlaytestLogger and is_instance_valid(node) and not bool(node.get("_finished")):
			_logger = node as PlaytestLogger
			return _logger
	return start_fresh_session(output_directory)


func start_fresh_session(custom_output_dir: String = "") -> PlaytestLogger:
	if _logger != null and is_instance_valid(_logger):
		_logger.finish_session()
		if _logger.get_parent() == self:
			remove_child(_logger)
		_logger.queue_free()
		_logger = null

	var target_dir: String = custom_output_dir if not custom_output_dir.is_empty() else output_directory
	var inst: PlaytestLogger = PlaytestLoggerScript.new()
	inst.name = "PlaytestLogger"
	inst.enabled = enabled
	inst.output_directory = target_dir
	add_child(inst)
	_logger = inst
	var sid: String = str(inst.get("_session_id"))
	if not sid.is_empty():
		_last_session_path = ProjectSettings.globalize_path(target_dir.path_join("session_%s.jsonl" % sid))
	return _logger


func finish_active_session() -> String:
	if _logger != null and is_instance_valid(_logger):
		var sid: String = str(_logger.get("_session_id"))
		var out_dir: String = str(_logger.output_directory)
		if not sid.is_empty():
			_last_session_path = ProjectSettings.globalize_path(out_dir.path_join("session_%s.jsonl" % sid))
		_logger.finish_session()
	return _last_session_path


func get_active_logger() -> PlaytestLogger:
	return _logger


func get_last_session_path() -> String:
	return _last_session_path


func record_inspect(canonical_inspectable_id: String) -> void:
	if _logger != null and is_instance_valid(_logger):
		_logger.record_inspect(canonical_inspectable_id)


func _on_stage_changed(previous_stage_id: String, next_stage_id: String) -> void:
	if not enabled:
		return
	# When a fresh playtest begins after a completed/finished session, rotate to a new JSONL file.
	if previous_stage_id.is_empty() and next_stage_id == "erin_forge":
		if _logger == null or not is_instance_valid(_logger) or bool(_logger.get("_finished")):
			start_fresh_session(output_directory)
