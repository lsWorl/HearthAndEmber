extends Node

signal world_event_added(event_tag: String, loop_index: int)
signal clue_unlocked(clue_id: String, first_seen_loop_index: int)
signal npc_memory_changed(npc_id: String, affection: int)

const SCORED_CLUE_IDS: Array[String] = [
	"clue_first_rewind",
	"clue_barton_mark",
	"clue_hearth_refuge",
]

const NPC_MEMORY_WHITELIST: Dictionary = {
	"barton": ["loaned_sword", "recognized_sword_mark"],
	"toby": ["invited_noah_inside"],
	"martha": ["offered_hearth_rest"],
}

var _world_event_tags: Array[String] = []
var _clues_by_id: Dictionary = {}
var _clue_order: Array[String] = []
var _npc_memory_by_id: Dictionary = {}

var world_event_tags: Array[String]:
	get:
		var copy: Array[String] = []
		copy.assign(_world_event_tags)
		return copy

var clues_by_id: Dictionary:
	get:
		return _clues_by_id.duplicate(true)

var npc_memory_by_id: Dictionary:
	get:
		return _npc_memory_by_id.duplicate(true)

var loop_memory_score: int:
	get:
		var score: int = 0
		for clue_id: String in SCORED_CLUE_IDS:
			if _clues_by_id.has(clue_id):
				score += 1
		return score


func _ready() -> void:
	_init_npc_memory()


func has_world_event(event_tag: String) -> bool:
	return _world_event_tags.has(event_tag)


func get_trade_route_unit_price(blocked_price: int, reopened_price: int) -> int:
	return reopened_price if has_world_event("trade_route_cleared") else blocked_price


func has_clue(clue_id: String) -> bool:
	return _clues_by_id.has(clue_id)


func get_npc_memory(npc_id: String) -> Dictionary:
	if not _npc_memory_by_id.has(npc_id):
		return {}
	return (_npc_memory_by_id[npc_id] as Dictionary).duplicate(true)


func _init_npc_memory() -> void:
	var barton_tags: Array[String] = []
	var martha_tags: Array[String] = []
	var toby_tags: Array[String] = []
	_npc_memory_by_id = {
		"barton": {"affection": 0, "memory_tags": barton_tags},
		"martha": {"affection": 0, "memory_tags": martha_tags},
		"toby": {"affection": 0, "memory_tags": toby_tags},
	}


func _reset_for_new_game() -> void:
	_world_event_tags.clear()
	_clues_by_id.clear()
	_clue_order.clear()
	_init_npc_memory()


func _reset_for_loop_rewind() -> void:
	# Per ARCHITECTURE_CONTRACT §5: clear per-loop world events & NPC affection/tags; keep cross-loop clues.
	_world_event_tags.clear()
	_init_npc_memory()


func _get_clue_order() -> Array[String]:
	var copy: Array[String] = []
	copy.assign(_clue_order)
	return copy


func _write_world_event(event_tag: String, loop_index: int) -> Dictionary:
	if event_tag.is_empty() or _world_event_tags.has(event_tag):
		return {}
	_world_event_tags.append(event_tag)
	return {"type": "world_event", "event_tag": event_tag, "loop_index": loop_index}


func _write_clue(clue_id: String, first_seen_loop_index: int) -> Dictionary:
	if clue_id.is_empty() or _clues_by_id.has(clue_id):
		return {}
	_clues_by_id[clue_id] = {"first_seen_loop_index": first_seen_loop_index}
	_clue_order.append(clue_id)
	return {"type": "clue", "clue_id": clue_id, "first_seen_loop_index": first_seen_loop_index}


func _write_npc_memory(npc_id: String, affection_delta: int, memory_tag: String = "") -> Dictionary:
	if not _npc_memory_by_id.has(npc_id):
		return {}
	var entry: Dictionary = _npc_memory_by_id[npc_id] as Dictionary
	var changed: bool = false

	var old_affection: int = int(entry.get("affection", 0))
	var new_affection: int = clampi(old_affection + affection_delta, -100, 100)
	if new_affection != old_affection:
		entry["affection"] = new_affection
		changed = true

	if not memory_tag.is_empty():
		var allowed_tags: Array = NPC_MEMORY_WHITELIST.get(npc_id, []) as Array
		if allowed_tags.has(memory_tag):
			var tags: Array = entry["memory_tags"] as Array
			if not tags.has(memory_tag):
				tags.append(memory_tag)
				changed = true

	if not changed:
		return {}
	return {"type": "npc_memory", "npc_id": npc_id, "affection": new_affection}


func _emit_pending_events(events: Array) -> void:
	for ev_var: Variant in events:
		if not (ev_var is Dictionary):
			continue
		var ev: Dictionary = ev_var as Dictionary
		var ev_type: String = str(ev.get("type", ""))
		match ev_type:
			"world_event":
				world_event_added.emit(str(ev["event_tag"]), int(ev["loop_index"]))
			"clue":
				clue_unlocked.emit(str(ev["clue_id"]), int(ev["first_seen_loop_index"]))
			"npc_memory":
				npc_memory_changed.emit(str(ev["npc_id"]), int(ev["affection"]))
