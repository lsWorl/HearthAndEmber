class_name ContentDataLoader
extends RefCounted

const DATA_PATHS: Dictionary = {
	"mvp_content": "res://data/mvp_content.json",
	"weapons": "res://data/weapons.json",
	"npcs": "res://data/npcs.json",
	"story_beats": "res://data/story_beats.json",
}

const REQUIRED_TRUTH_FLAG_KEYS: Array[String] = [
	"knows_time_loop",
	"knows_curse_truth",
	"knows_bloodline",
]

const FORBIDDEN_LOCKED_TERMS: Array[String] = [
	"诅咒",
	"轮回",
	"周目",
	"姐姐",
	"弟弟",
	"姐弟",
	"血脉",
	"亲人",
]


static func load_json_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "Missing JSON file: %s" % path, "data": {}}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "Unable to open JSON file: %s" % path, "data": {}}
	var raw_text: String = file.get_as_text()
	file.close()
	var json := JSON.new()
	var parse_err: Error = json.parse(raw_text)
	if parse_err != OK:
		return {
			"ok": false,
			"error": "JSON parse error in %s at line %d: %s" % [path, json.get_error_line(), json.get_error_message()],
			"data": {},
		}
	if not (json.data is Dictionary):
		return {"ok": false, "error": "Top-level JSON value must be Object in %s" % path, "data": {}}
	return {"ok": true, "error": "", "data": json.data as Dictionary}


static func load_all() -> Dictionary:
	var errors: Array[String] = []
	var bundle: Dictionary = {}
	for key_variant: Variant in DATA_PATHS.keys():
		var key: String = str(key_variant)
		var path: String = str(DATA_PATHS[key])
		var res: Dictionary = load_json_file(path)
		if not bool(res.get("ok", false)):
			errors.append(str(res.get("error", "Unknown error loading %s" % path)))
		else:
			bundle[key] = res["data"]

	if not errors.is_empty():
		var empty_warnings: Array[String] = []
		return {
			"ok": false,
			"errors": errors,
			"warnings": empty_warnings,
			"data": bundle,
			"summary": {},
		}

	var report: Dictionary = validate_all(bundle)
	report["data"] = bundle
	return report


static func validate_all(bundle: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []

	for key_variant: Variant in DATA_PATHS.keys():
		var key: String = str(key_variant)
		if not bundle.has(key) or not (bundle[key] is Dictionary):
			errors.append("Missing data section: %s" % key)
			continue
		var doc: Dictionary = bundle[key] as Dictionary
		if int(doc.get("schema_version", -1)) != 1:
			errors.append("%s.json schema_version must be 1" % key)

	if not errors.is_empty():
		return {"ok": false, "errors": errors, "warnings": warnings, "summary": {}}

	var mvp_content: Dictionary = bundle["mvp_content"] as Dictionary
	var weapons: Dictionary = bundle["weapons"] as Dictionary
	var npcs_doc: Dictionary = bundle["npcs"] as Dictionary
	var story_beats: Dictionary = bundle["story_beats"] as Dictionary

	# 1. Index weapons & forge marks
	var items_by_id: Dictionary = {}
	var forge_marks: Dictionary = {}
	var raw_items: Variant = weapons.get("items", [])
	if raw_items is Array:
		for item_var: Variant in raw_items:
			if item_var is Dictionary:
				var item: Dictionary = item_var as Dictionary
				var item_id: String = str(item.get("item_id", ""))
				if item_id.is_empty():
					errors.append("weapons.json contains item with empty item_id")
					continue
				if items_by_id.has(item_id):
					errors.append("Duplicate item_id in weapons.json: %s" % item_id)
				items_by_id[item_id] = item
				var mark_id: String = str(item.get("forge_mark_id", ""))
				if not mark_id.is_empty():
					forge_marks[mark_id] = item_id
	else:
		errors.append("weapons.json items must be Array")

	for required_item: String in ["hearth_sword", "iron_ore", "mist_herb"]:
		if not items_by_id.has(required_item):
			errors.append("weapons.json missing required item_id: %s" % required_item)

	var forge_order_var: Variant = weapons.get("mvp_forge_order", {})
	if forge_order_var is Dictionary:
		var forge_order: Dictionary = forge_order_var as Dictionary
		var output_id: String = str(forge_order.get("output_item_id", ""))
		if not items_by_id.has(output_id):
			errors.append("mvp_forge_order.output_item_id not found in items: %s" % output_id)
		var modes_var: Variant = forge_order.get("forge_modes", {})
		if modes_var is Dictionary:
			var modes: Dictionary = modes_var as Dictionary
			for required_mode: String in ["normal", "forced_mana"]:
				if not modes.has(required_mode):
					errors.append("mvp_forge_order.forge_modes missing: %s" % required_mode)
		else:
			errors.append("mvp_forge_order.forge_modes must be Object")
	else:
		errors.append("weapons.json missing mvp_forge_order")

	# 2. Index story portrait_ids & initial truth flags
	var portrait_set: Dictionary = {}
	var raw_portraits: Variant = story_beats.get("portrait_ids", [])
	if raw_portraits is Array:
		for p_var: Variant in raw_portraits:
			portrait_set[str(p_var)] = true
	else:
		errors.append("story_beats.json portrait_ids must be Array")

	var init_flags_var: Variant = story_beats.get("initial_truth_flags", {})
	if init_flags_var is Dictionary:
		var init_flags: Dictionary = init_flags_var as Dictionary
		for flag_key: String in REQUIRED_TRUTH_FLAG_KEYS:
			if not init_flags.has(flag_key):
				errors.append("story_beats.json initial_truth_flags missing key: %s" % flag_key)
			elif typeof(init_flags[flag_key]) != TYPE_BOOL or bool(init_flags[flag_key]) != false:
				errors.append("story_beats.json initial_truth_flags.%s must be false" % flag_key)
	else:
		errors.append("story_beats.json missing initial_truth_flags")

	# 3. Index NPCs and dialogues by (npc_id, loop_index, dialogue_id)
	var npcs_by_id: Dictionary = {}
	var dialogue_index: Dictionary = {}
	var raw_npcs: Variant = npcs_doc.get("npcs", [])
	if raw_npcs is Array:
		for npc_var: Variant in raw_npcs:
			if not (npc_var is Dictionary):
				continue
			var npc: Dictionary = npc_var as Dictionary
			var npc_id: String = str(npc.get("npc_id", ""))
			if npc_id.is_empty():
				errors.append("npcs.json contains entry with empty npc_id")
				continue
			npcs_by_id[npc_id] = npc
			var fb_list: Variant = npc.get("fallback_dialogues", [])
			if fb_list is Array:
				for loop_entry_var: Variant in fb_list:
					if not (loop_entry_var is Dictionary):
						continue
					var loop_entry: Dictionary = loop_entry_var as Dictionary
					var loop_idx: int = int(loop_entry.get("loop_index", 0))
					var dialogues_var: Variant = loop_entry.get("dialogues", [])
					if dialogues_var is Array:
						for dlg_var: Variant in dialogues_var:
							if not (dlg_var is Dictionary):
								continue
							var dlg: Dictionary = dlg_var as Dictionary
							var dlg_id: String = str(dlg.get("dialogue_id", ""))
							var compound_key: String = "%s|%d|%s" % [npc_id, loop_idx, dlg_id]
							dialogue_index[compound_key] = dlg
							var lines_var: Variant = dlg.get("lines", [])
							if lines_var is Array:
								for line_var: Variant in lines_var:
									if line_var is Dictionary:
										var pid: String = str((line_var as Dictionary).get("portrait_id", ""))
										if not pid.is_empty() and not portrait_set.has(pid):
											errors.append("npcs.json dialogue %s references unknown portrait_id: %s" % [dlg_id, pid])
	else:
		errors.append("npcs.json npcs must be Array")

	for required_npc: String in ["barton", "martha", "toby", "erin"]:
		if not npcs_by_id.has(required_npc):
			errors.append("npcs.json missing required npc_id: %s" % required_npc)

	if npcs_by_id.has("martha"):
		var martha: Dictionary = npcs_by_id["martha"] as Dictionary
		if not bool(martha.get("mvp_ai_enabled", false)):
			errors.append("npcs.json martha.mvp_ai_enabled must be true")
		for expected_choice: String in ["martha_about_hearth", "martha_for_quiet"]:
			if not dialogue_index.has("martha|2|%s" % expected_choice):
				errors.append("npcs.json martha loop 2 missing fallback dialogue: %s" % expected_choice)

	# 4. Index maps, spawns, and notebook entries from mvp_content.json
	var maps_dict: Dictionary = mvp_content.get("maps", {}) as Dictionary
	var notebook_dict: Dictionary = mvp_content.get("notebook_entries", {}) as Dictionary
	for required_map: String in ["hearth_shop", "town_street", "graywood"]:
		if not maps_dict.has(required_map):
			errors.append("mvp_content.json missing map definition: %s" % required_map)

	# 5. Cross-validate story_beats.json
	var raw_beats: Variant = story_beats.get("beats", [])
	var beat_count: int = 0
	if raw_beats is Array:
		for beat_var: Variant in raw_beats:
			if not (beat_var is Dictionary):
				continue
			beat_count += 1
			var beat: Dictionary = beat_var as Dictionary
			var beat_id: String = str(beat.get("beat_id", "unknown"))
			var loop_idx: int = int(beat.get("loop_index", 0))

			# Map & spawn checks
			if beat.has("map_id"):
				var mid: String = str(beat["map_id"])
				if not maps_dict.has(mid):
					errors.append("Beat %s references unknown map_id: %s" % [beat_id, mid])
				elif beat.has("spawn_id"):
					var sid: String = str(beat["spawn_id"])
					var map_spawns: Array = (maps_dict[mid] as Dictionary).get("spawns", []) as Array
					if not map_spawns.has(sid):
						errors.append("Beat %s references unknown spawn_id %s on map %s" % [beat_id, sid, mid])

			if beat.has("map_ids") and beat["map_ids"] is Array:
				for mid_var: Variant in (beat["map_ids"] as Array):
					var mid_str: String = str(mid_var)
					if not maps_dict.has(mid_str):
						errors.append("Beat %s references unknown map_ids entry: %s" % [beat_id, mid_str])

			if beat.has("next_map_id"):
				var nmid: String = str(beat["next_map_id"])
				if not maps_dict.has(nmid):
					errors.append("Beat %s references unknown next_map_id: %s" % [beat_id, nmid])
				elif beat.has("next_spawn_id"):
					var nsid: String = str(beat["next_spawn_id"])
					var nmap_spawns: Array = (maps_dict[nmid] as Dictionary).get("spawns", []) as Array
					if not nmap_spawns.has(nsid):
						errors.append("Beat %s references unknown next_spawn_id %s on map %s" % [beat_id, nsid, nmid])

			# Item & forge mark checks
			if beat.has("item_id"):
				var iid: String = str(beat["item_id"])
				if not items_by_id.has(iid):
					errors.append("Beat %s references unknown item_id: %s" % [beat_id, iid])
			if beat.has("forge_mark_id"):
				var fmid: String = str(beat["forge_mark_id"])
				if not forge_marks.has(fmid):
					errors.append("Beat %s references unknown forge_mark_id: %s" % [beat_id, fmid])

			# Dialogue refs & fallback refs
			for ref_field: String in ["dialogue_refs", "fallback_dialogue_refs"]:
				if beat.has(ref_field) and beat[ref_field] is Array:
					for ref_var: Variant in (beat[ref_field] as Array):
						if ref_var is Dictionary:
							var ref_dict: Dictionary = ref_var as Dictionary
							var r_npc: String = str(ref_dict.get("npc_id", ""))
							var r_dlg: String = str(ref_dict.get("dialogue_id", ""))
							var compound: String = "%s|%d|%s" % [r_npc, loop_idx, r_dlg]
							if not dialogue_index.has(compound):
								errors.append("Beat %s %s unresolved: %s" % [beat_id, ref_field, compound])

			# Inline lines portrait check
			if beat.has("lines") and beat["lines"] is Array:
				for line_var: Variant in (beat["lines"] as Array):
					if line_var is Dictionary:
						var pid: String = str((line_var as Dictionary).get("portrait_id", ""))
						if not pid.is_empty() and not portrait_set.has(pid):
							errors.append("Beat %s inline line references unknown portrait_id: %s" % [beat_id, pid])

			# Notebook entries check
			for entry_field: String in ["expected_entry_ids", "preserved_entry_ids"]:
				if beat.has(entry_field) and beat[entry_field] is Array:
					for eid_var: Variant in (beat[entry_field] as Array):
						var eid: String = str(eid_var)
						if not notebook_dict.has(eid):
							errors.append("Beat %s references unknown notebook entry: %s" % [beat_id, eid])
	else:
		errors.append("story_beats.json beats must be Array")

	# 6. Dual-layer spoiler firewall hygiene check on locked UI labels and public profiles
	var profiles_dict: Dictionary = mvp_content.get("public_profiles", {}) as Dictionary
	if str((profiles_dict.get("erin", {}) as Dictionary).get("display_name", "")) != "武器铺老板艾琳":
		errors.append("Public profile for erin must be '武器铺老板艾琳'")
	if str((profiles_dict.get("noah", {}) as Dictionary).get("display_name", "")) != "流浪冒险者诺亚":
		errors.append("Public profile for noah must be '流浪冒险者诺亚'")

	for char_key: Variant in profiles_dict.keys():
		var profile: Dictionary = profiles_dict[char_key] as Dictionary
		_check_no_forbidden_terms("public_profiles.%s.display_name" % str(char_key), str(profile.get("display_name", "")), errors)
		_check_no_forbidden_terms("public_profiles.%s.summary" % str(char_key), str(profile.get("summary", "")), errors)

	var metrics_cfg: Dictionary = mvp_content.get("display_metrics", {}) as Dictionary
	var curse_cfg: Dictionary = metrics_cfg.get("curse_erosion", {}) as Dictionary
	_check_no_forbidden_terms("display_metrics.curse_erosion.locked_label", str(curse_cfg.get("locked_label", "")), errors)
	_check_no_forbidden_terms("display_metrics.curse_erosion.locked_tooltip", str(curse_cfg.get("locked_tooltip", "")), errors)
	var fatigue_cfg: Dictionary = metrics_cfg.get("loop_fatigue", {}) as Dictionary
	_check_no_forbidden_terms("display_metrics.loop_fatigue.locked_label", str(fatigue_cfg.get("locked_label", "")), errors)
	_check_no_forbidden_terms("display_metrics.loop_fatigue.locked_tooltip", str(fatigue_cfg.get("locked_tooltip", "")), errors)

	var loan_entry: Dictionary = notebook_dict.get("note_barton_loan", {}) as Dictionary
	_check_no_forbidden_terms("notebook_entries.note_barton_loan.text", str(loan_entry.get("text", "")), errors)

	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"warnings": warnings,
		"summary": {
			"items": items_by_id.size(),
			"npcs": npcs_by_id.size(),
			"dialogues": dialogue_index.size(),
			"beats": beat_count,
			"maps": maps_dict.size(),
			"portraits": portrait_set.size(),
			"notebook_entries": notebook_dict.size(),
		},
	}


static func _check_no_forbidden_terms(field_name: String, text: String, errors: Array[String]) -> void:
	for term: String in FORBIDDEN_LOCKED_TERMS:
		if text.contains(term):
			errors.append("Spoiler term '%s' leaked in locked/public field %s: %s" % [term, field_name, text])
