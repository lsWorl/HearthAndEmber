extends Node

signal turn_requested(request_id: int, npc_id: String, choice_id: String)
signal turn_resolved(request_id: int, npc_id: String, response: Dictionary, source_id: String, reason_code: String)
signal turn_cancelled(request_id: int, reason_code: String)

enum ServiceMode {
	MOCK_FALLBACK,
	OPENAI_COMPATIBLE_API,
}

const PROTOCOL_VERSION: int = 1
const DEFAULT_TIMEOUT_MS: int = 2500
const MAX_RESPONSE_BYTES: int = 4096
const VALID_MARTHA_CHOICES: Array[String] = ["ask_about_hearth", "ask_for_quiet"]
const VALID_EMOTIONS: Array[String] = ["warm", "calm", "concerned"]
const REQUIRED_RESPONSE_KEYS: Array[String] = [
	"dialogue",
	"emotion",
	"affection_delta",
	"unlock_clue_id",
	"shop_action",
]

@export var allow_insecure_localhost_in_debug: bool = true

var _service_mode: ServiceMode = ServiceMode.MOCK_FALLBACK
var _timeout_ms: int = DEFAULT_TIMEOUT_MS
var _active_request_id: int = 0
var _next_request_id: int = 1
var _api_endpoint_url: String = ""
var _api_model: String = "gpt-4o-mini"
var _tls_ca_cert_path: String = ""

var _pending_request: Dictionary = {}
var _http_request: HTTPRequest = null
var _npcs_cache: Dictionary = {}
var _v2_martha_choices: Dictionary = {}

# Read-only contract properties per ARCHITECTURE_CONTRACT §3.4
var protocol_version: int:
	get: return PROTOCOL_VERSION

var adapter_id: String:
	get: return "http" if _service_mode == ServiceMode.OPENAI_COMPATIBLE_API else "local"

var service_mode: ServiceMode:
	get: return _service_mode

var timeout_ms: int:
	get: return _timeout_ms

var active_request_id: int:
	get: return _active_request_id


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_npcs_data()
	_load_v2_martha_choices()
	_http_request = HTTPRequest.new()
	_http_request.name = "OpenAICompatibleTransport"
	_http_request.max_redirects = 0
	_http_request.body_size_limit = MAX_RESPONSE_BYTES
	_http_request.request_completed.connect(_on_http_request_completed)
	add_child(_http_request)
	_load_provider_config_if_present()


func _process(_delta: float) -> void:
	if _active_request_id == 0 or _pending_request.is_empty():
		return
	if _is_pending_context_stale():
		_cancel_active_request_internal("stale_context")
		return
	var now_ms: int = Time.get_ticks_msec()
	var deadline_ms: int = int(_pending_request.get("deadline_ms", 0))
	if now_ms >= deadline_ms:
		_resolve_with_fallback(int(_pending_request["request_id"]), "timeout")


func set_service_mode(mode: ServiceMode) -> void:
	_service_mode = mode


func configure_openai_endpoint(endpoint_url: String, model_name: String = "") -> void:
	_api_endpoint_url = endpoint_url.strip_edges()
	if not model_name.strip_edges().is_empty():
		_api_model = model_name.strip_edges()


func set_allow_insecure_localhost_in_debug(enabled: bool) -> void:
	allow_insecure_localhost_in_debug = enabled


func configure_tls_ca_cert(cert_path: String) -> bool:
	_tls_ca_cert_path = cert_path.strip_edges()
	if _http_request == null:
		return false
	if _tls_ca_cert_path.is_empty():
		_http_request.set_tls_options(null)
		return true
	if not FileAccess.file_exists(_tls_ca_cert_path):
		push_warning("AIService TLS CA cert not found: %s" % _tls_ca_cert_path)
		return false
	var cert := X509Certificate.new()
	if cert.load(_tls_ca_cert_path) != OK:
		push_warning("AIService failed to load TLS CA cert: %s" % _tls_ca_cert_path)
		return false
	_http_request.set_tls_options(TLSOptions.client(cert))
	return true


func is_endpoint_url_allowed(endpoint_url: String) -> bool:
	var url: String = endpoint_url.strip_edges()
	if url.is_empty():
		return false
	if url.begins_with("https://"):
		var after_https: String = url.substr(8)
		return not after_https.is_empty() and not after_https.begins_with("/")
	if allow_insecure_localhost_in_debug and OS.is_debug_build():
		return _is_loopback_http_url(url)
	return false


func _is_loopback_http_url(url: String) -> bool:
	if not url.begins_with("http://"):
		return false
	var rest: String = url.substr(7)
	var slash_idx: int = rest.find("/")
	var authority: String = rest if slash_idx < 0 else rest.substr(0, slash_idx)
	if authority.is_empty() or authority.contains("@"):
		return false
	var host: String = ""
	if authority.begins_with("["):
		var close_idx: int = authority.find("]")
		if close_idx < 0:
			return false
		host = authority.substr(0, close_idx + 1).to_lower()
	else:
		var colon_idx: int = authority.find(":")
		host = (authority if colon_idx < 0 else authority.substr(0, colon_idx)).to_lower()
	return host == "127.0.0.1" or host == "localhost" or host == "[::1]"


func reload_npcs_data() -> void:
	_load_npcs_data()


func get_mock_fallback_for_npc(npc_id: String, loop_index: int, choice_id: String = "") -> Dictionary:
	if _npcs_cache.is_empty():
		_load_npcs_data()
	if not _npcs_cache.has(npc_id):
		return {}
	var npc_data: Dictionary = _npcs_cache[npc_id] as Dictionary
	var fb_list: Array = npc_data.get("fallback_dialogues", []) as Array
	for loop_group_var: Variant in fb_list:
		if not (loop_group_var is Dictionary):
			continue
		var loop_group: Dictionary = loop_group_var as Dictionary
		if int(loop_group.get("loop_index", 0)) != loop_index:
			continue
		var dialogues: Array = loop_group.get("dialogues", []) as Array
		for dlg_var: Variant in dialogues:
			if not (dlg_var is Dictionary):
				continue
			var dlg: Dictionary = dlg_var as Dictionary
			if choice_id.is_empty():
				return dlg.duplicate(true)
			if str(dlg.get("choice_id", "")) == choice_id:
				return dlg.duplicate(true)
	return {}


func get_mock_dialogue_by_id(npc_id: String, loop_index: int, dialogue_id: String) -> Dictionary:
	if _npcs_cache.is_empty():
		_load_npcs_data()
	if not _npcs_cache.has(npc_id):
		return {}
	var npc_data: Dictionary = _npcs_cache[npc_id] as Dictionary
	var fb_list: Array = npc_data.get("fallback_dialogues", []) as Array
	for loop_group_var: Variant in fb_list:
		if not (loop_group_var is Dictionary):
			continue
		var loop_group: Dictionary = loop_group_var as Dictionary
		if int(loop_group.get("loop_index", 0)) != loop_index:
			continue
		var dialogues: Array = loop_group.get("dialogues", []) as Array
		for dlg_var: Variant in dialogues:
			if not (dlg_var is Dictionary):
				continue
			var dlg: Dictionary = dlg_var as Dictionary
			if str(dlg.get("dialogue_id", "")) == dialogue_id:
				return dlg.duplicate(true)
	return {}


func request_turn(npc_id: String, choice_id: String, expected_scene_epoch: int) -> Dictionary:
	if expected_scene_epoch != GameState.scene_epoch or not GameState.map_ready:
		return {"ok": false, "error_code": "stale_scene"}
	if npc_id != "martha":
		return {"ok": false, "error_code": "invalid_target"}
	if not VALID_MARTHA_CHOICES.has(choice_id):
		return {"ok": false, "error_code": "invalid_payload"}
	if GameState.stage_id != "noah_martha" or GameState.map_id != "hearth_shop" or LoopManager.loop_index != 2:
		return {"ok": false, "error_code": "invalid_stage"}
	if WorldMemory.has_world_event("martha_turn_resolved"):
		return {"ok": false, "error_code": "already_done"}

	if _active_request_id != 0 and not _pending_request.is_empty():
		if str(_pending_request.get("npc_id", "")) == npc_id and str(_pending_request.get("choice_id", "")) == choice_id:
			return {"ok": true, "error_code": "", "request_id": _active_request_id}
		return {"ok": false, "error_code": "busy"}

	var req_id: int = _next_request_id
	_next_request_id += 1
	_active_request_id = req_id

	var context: Dictionary = build_request_context(npc_id, choice_id)
	var now_ms: int = Time.get_ticks_msec()
	_pending_request = {
		"request_id": req_id,
		"npc_id": npc_id,
		"choice_id": choice_id,
		"loop_index": LoopManager.loop_index,
		"scene_epoch": expected_scene_epoch,
		"truth_flags": LoopManager.truth_flags,
		"context": context,
		"accepted_at_ms": now_ms,
		"deadline_ms": now_ms + _timeout_ms,
	}

	turn_requested.emit(req_id, npc_id, choice_id)

	if _service_mode == ServiceMode.MOCK_FALLBACK:
		call_deferred("_resolve_mock_deferred", req_id)
	else:
		_dispatch_openai_compatible_http(req_id, context)

	return {"ok": true, "error_code": "", "request_id": req_id}


func build_request_context(npc_id: String, choice_id: String) -> Dictionary:
	var flags: Dictionary = LoopManager.truth_flags
	var filtered_events: Array[String] = []
	if WorldMemory.has_world_event("first_meeting_seen"):
		filtered_events.append("first_meeting_seen")

	var allowed_hints: Array[String] = []
	if npc_id == "martha" and GameState.stage_id == "noah_martha" and choice_id == "ask_about_hearth" and filtered_events.has("first_meeting_seen"):
		allowed_hints.append("martha_old_injury")

	var martha_mem: Dictionary = WorldMemory.get_npc_memory("martha")
	var filtered_npc_tags: Array[String] = []
	var raw_tags: Array = martha_mem.get("memory_tags", []) as Array
	if raw_tags.has("offered_hearth_rest"):
		filtered_npc_tags.append("offered_hearth_rest")

	var options_data: Dictionary = _build_response_options(choice_id, allowed_hints)

	return {
		"loop_index": LoopManager.loop_index,
		"truth_flags": flags,
		"world_event_tags": filtered_events,
		"allowed_hint_ids": allowed_hints,
		"scene": {
			"map_id": GameState.map_id,
			"time_of_day": GameState.time_of_day,
			"weather_id": GameState.weather_id,
		},
		"npc": {
			"npc_id": npc_id,
			"affection": int(martha_mem.get("affection", 0)),
			"memory_tags": filtered_npc_tags,
		},
		"player_choice": {
			"choice_id": choice_id,
			"utterance": str(options_data.get("utterance", "")),
		},
		"response_options": (options_data.get("response_options", {}) as Dictionary).duplicate(true),
	}


func validate_response_payload(response: Dictionary, context: Dictionary) -> Dictionary:
	# 1. Exact key check (additionalProperties: false, all 5 required)
	if response.size() != REQUIRED_RESPONSE_KEYS.size():
		return {"ok": false, "reason_code": "schema_invalid"}
	for key: String in REQUIRED_RESPONSE_KEYS:
		if not response.has(key):
			return {"ok": false, "reason_code": "schema_invalid"}

	# 2. Schema types & bounds
	if typeof(response["dialogue"]) != TYPE_STRING:
		return {"ok": false, "reason_code": "schema_invalid"}
	var dialogue_text: String = str(response["dialogue"])
	if dialogue_text.length() < 1 or dialogue_text.length() > 90:
		return {"ok": false, "reason_code": "schema_invalid"}

	if typeof(response["emotion"]) != TYPE_STRING or not VALID_EMOTIONS.has(str(response["emotion"])):
		return {"ok": false, "reason_code": "schema_invalid"}

	var aff_var: Variant = response["affection_delta"]
	var aff_int: int = 0
	if typeof(aff_var) == TYPE_INT:
		aff_int = int(aff_var)
	elif typeof(aff_var) == TYPE_FLOAT:
		var aff_float: float = float(aff_var)
		if is_nan(aff_float) or is_inf(aff_float) or floorf(aff_float) != aff_float:
			return {"ok": false, "reason_code": "schema_invalid"}
		aff_int = int(aff_float)
	else:
		return {"ok": false, "reason_code": "schema_invalid"}
	if aff_int < -1 or aff_int > 1:
		return {"ok": false, "reason_code": "schema_invalid"}

	var clue_var: Variant = response["unlock_clue_id"]
	if clue_var != null and (typeof(clue_var) != TYPE_STRING or str(clue_var) != "clue_hearth_refuge"):
		return {"ok": false, "reason_code": "schema_invalid"}

	var shop_action_var: Variant = response["shop_action"]
	var normalized_shop_action: Variant = null
	if shop_action_var != null:
		if not (shop_action_var is Dictionary):
			return {"ok": false, "reason_code": "schema_invalid"}
		var sa: Dictionary = shop_action_var as Dictionary
		if sa.size() != 1 or not sa.has("action_id") or typeof(sa["action_id"]) != TYPE_STRING or str(sa["action_id"]) != "suggest_hearth_rest":
			return {"ok": false, "reason_code": "schema_invalid"}
		normalized_shop_action = {"action_id": "suggest_hearth_rest"}

	# 3. Semantic whitelist & spoiler firewall check
	var resp_opts: Dictionary = context.get("response_options", {}) as Dictionary
	var allowed_dialogues: Array = resp_opts.get("dialogue", []) as Array
	var allowed_emotions: Array = resp_opts.get("emotion", []) as Array
	var allowed_deltas: Array = resp_opts.get("affection_delta", []) as Array

	if not allowed_dialogues.has(dialogue_text):
		return {"ok": false, "reason_code": "content_disallowed"}
	if not allowed_emotions.has(str(response["emotion"])):
		return {"ok": false, "reason_code": "content_disallowed"}
	if not allowed_deltas.has(aff_int):
		return {"ok": false, "reason_code": "content_disallowed"}
	if clue_var == null or str(clue_var) != "clue_hearth_refuge":
		return {"ok": false, "reason_code": "content_disallowed"}

	return {
		"ok": true,
		"reason_code": "",
		"normalized": {
			"dialogue": dialogue_text,
			"emotion": str(response["emotion"]),
			"affection_delta": aff_int,
			"unlock_clue_id": "clue_hearth_refuge",
			"shop_action": normalized_shop_action,
		},
	}


# --- Internal transport & lifecycle helpers ---

func _resolve_mock_deferred(req_id: int) -> void:
	if _active_request_id != req_id or _pending_request.is_empty():
		return
	if _is_pending_context_stale():
		_cancel_active_request_internal("stale_context")
		return
	_resolve_with_fallback(req_id, "provider_disabled")


func _dispatch_openai_compatible_http(req_id: int, context: Dictionary) -> void:
	if not is_endpoint_url_allowed(_api_endpoint_url):
		call_deferred("_resolve_with_fallback", req_id, "provider_disabled")
		return

	var headers: PackedStringArray = PackedStringArray([
		"Content-Type: application/json",
	])
	var token: String = OS.get_environment("HEARTH_EMBER_AI_TOKEN").strip_edges()
	if not token.is_empty():
		headers.append("Authorization: Bearer %s" % token)

	var system_prompt: String = _get_npc_system_prompt("martha")
	var payload: Dictionary = {
		"model": _api_model,
		"protocol_version": PROTOCOL_VERSION,
		"stream": false,
		"context": context,
		"messages": [
			{"role": "system", "content": system_prompt},
			{"role": "user", "content": JSON.stringify(context)},
		],
		"response_format": {"type": "json_object"},
		"temperature": 0.2,
	}

	var err: Error = _http_request.request(_api_endpoint_url, headers, HTTPClient.METHOD_POST, JSON.stringify(payload))
	if err != OK:
		call_deferred("_resolve_with_fallback", req_id, "transport_error")


func _on_http_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _active_request_id == 0 or _pending_request.is_empty():
		return
	var req_id: int = int(_pending_request["request_id"])
	if _is_pending_context_stale():
		_cancel_active_request_internal("stale_context")
		return

	var now_ms: int = Time.get_ticks_msec()
	if now_ms >= int(_pending_request.get("deadline_ms", 0)):
		_resolve_with_fallback(req_id, "timeout")
		return

	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300 or body.size() > MAX_RESPONSE_BYTES:
		_resolve_with_fallback(req_id, "transport_error")
		return

	var body_text: String = body.get_string_from_utf8()
	var eval_res: Dictionary = evaluate_remote_body_text(body_text, _pending_request["context"] as Dictionary)
	if not bool(eval_res.get("ok", false)):
		_resolve_with_fallback(req_id, str(eval_res.get("reason_code", "schema_invalid")))
		return

	_commit_and_emit_resolution(req_id, eval_res["normalized"] as Dictionary, "remote", "")


func evaluate_remote_body_text(body_text: String, context: Dictionary) -> Dictionary:
	var stripped: String = body_text.strip_edges()
	# Strictly reject markdown code fences or non-object top-level JSON per AI_NPC_PROTOCOL §5
	if stripped.begins_with("```") or not stripped.begins_with("{") or not stripped.ends_with("}"):
		return {"ok": false, "reason_code": "invalid_json"}

	var json := JSON.new()
	if json.parse(stripped) != OK or not (json.data is Dictionary):
		return {"ok": false, "reason_code": "invalid_json"}

	var response_obj: Dictionary = json.data as Dictionary
	# Unwrap OpenAI Chat Completions envelope if present: choices[0].message.content
	if response_obj.has("choices") and response_obj["choices"] is Array and not (response_obj["choices"] as Array).is_empty():
		var first_choice: Variant = (response_obj["choices"] as Array)[0]
		if first_choice is Dictionary and (first_choice as Dictionary).has("message"):
			var msg: Variant = (first_choice as Dictionary)["message"]
			if msg is Dictionary and (msg as Dictionary).has("content"):
				var inner_text: String = str((msg as Dictionary)["content"]).strip_edges()
				if inner_text.begins_with("```") or not inner_text.begins_with("{"):
					return {"ok": false, "reason_code": "invalid_json"}
				var inner_json := JSON.new()
				if inner_json.parse(inner_text) != OK or not (inner_json.data is Dictionary):
					return {"ok": false, "reason_code": "invalid_json"}
				response_obj = inner_json.data as Dictionary

	return validate_response_payload(response_obj, context)


func get_martha_fallback_response(choice_id: String) -> Dictionary:
	# Prefer story_beats_v2.json compliant fallback text when present, else data/npcs.json
	if _v2_martha_choices.is_empty():
		_load_v2_martha_choices()
	if _v2_martha_choices.has(choice_id):
		var v2_choice: Dictionary = _v2_martha_choices[choice_id] as Dictionary
		var fb_text: String = str(v2_choice.get("fallback_text", ""))
		if not fb_text.is_empty():
			return {
				"dialogue": fb_text,
				"emotion": "warm" if choice_id == "ask_about_hearth" else "calm",
				"affection_delta": 0,
				"unlock_clue_id": "clue_hearth_refuge",
				"shop_action": {"action_id": "suggest_hearth_rest"},
			}
	var fb_entry: Dictionary = get_mock_fallback_for_npc("martha", 2, choice_id)
	return (fb_entry.get("response", {}) as Dictionary).duplicate(true)


func _resolve_with_fallback(req_id: int, reason_code: String) -> void:
	if _active_request_id != req_id or _pending_request.is_empty():
		return
	if _is_pending_context_stale():
		_cancel_active_request_internal("stale_context")
		return

	var choice_id: String = str(_pending_request["choice_id"])
	var context: Dictionary = _pending_request["context"] as Dictionary
	var fb_response: Dictionary = get_martha_fallback_response(choice_id)
	var check: Dictionary = validate_response_payload(fb_response, context)
	if not bool(check.get("ok", false)):
		_cancel_active_request_internal("content_disallowed")
		return

	_commit_and_emit_resolution(req_id, check["normalized"] as Dictionary, "local", reason_code)


func _commit_and_emit_resolution(req_id: int, normalized_response: Dictionary, source_id: String, reason_code: String) -> void:
	var npc_id: String = str(_pending_request["npc_id"])
	var choice_id: String = str(_pending_request["choice_id"])

	if _http_request != null:
		_http_request.cancel_request()
	_active_request_id = 0
	_pending_request = {}

	var commit_info: Dictionary = GameState._commit_ai_turn_internal(
		req_id,
		npc_id,
		choice_id,
		source_id,
		normalized_response
	)

	# Strict signal order per ARCHITECTURE_CONTRACT §4
	WorldMemory._emit_pending_events(commit_info["wm_events"] as Array)
	GameState._emit_stage_and_state(str(commit_info["previous_stage"]))
	turn_resolved.emit(req_id, npc_id, normalized_response.duplicate(true), source_id, reason_code)


func _cancel_active_request_internal(reason_code: String) -> void:
	if _active_request_id == 0:
		return
	var cancelled_id: int = _active_request_id
	if _http_request != null:
		_http_request.cancel_request()
	_active_request_id = 0
	_pending_request = {}
	turn_cancelled.emit(cancelled_id, reason_code)


func _is_pending_context_stale() -> bool:
	if _pending_request.is_empty():
		return true
	if LoopManager.loop_index != int(_pending_request.get("loop_index", -1)):
		return true
	if GameState.scene_epoch != int(_pending_request.get("scene_epoch", -1)):
		return true
	if GameState.stage_id != "noah_martha" or not GameState.map_ready:
		return true
	var saved_flags: Dictionary = _pending_request.get("truth_flags", {}) as Dictionary
	var current_flags: Dictionary = LoopManager.truth_flags
	for key: Variant in saved_flags.keys():
		if bool(current_flags.get(key, false)) != bool(saved_flags[key]):
			return true
	return false


func _build_response_options(choice_id: String, allowed_hints: Array[String]) -> Dictionary:
	# Base dialogue options derived from data/npcs.json & AI_NPC_PROTOCOL.md
	var fb_entry: Dictionary = get_mock_fallback_for_npc("martha", 2, choice_id)
	var utterance: String = str(fb_entry.get("utterance", ""))
	var dialogues: Array[String] = []
	var emotions: Array[String] = []
	var deltas: Array[int] = [0, 1]

	if choice_id == "ask_about_hearth":
		if utterance.is_empty():
			utterance = "我能在炉边坐一会儿吗？"
		dialogues = [
			"坐近些，炉火正旺。我给你倒杯热茶。",
			"当然能坐。把手伸过来烤烤，从指尖开始就好。",
		]
		emotions = ["warm", "calm"]
	else:
		if utterance.is_empty():
			utterance = "我想安静一会儿，可以吗？"
		dialogues = [
			"好。今天不用急着开口，听一会儿炉里的响声吧。",
			"我就在这儿。你听你的，等身上暖了再起身。",
		]
		emotions = ["calm", "concerned"]

	# Ensure fallback dialogue line from npcs.json is always included
	var fb_resp: Dictionary = fb_entry.get("response", {}) as Dictionary
	var fb_line: String = str(fb_resp.get("dialogue", ""))
	if not fb_line.is_empty() and not dialogues.has(fb_line):
		dialogues.insert(0, fb_line)

	# Merge authorized lines from story_beats_v2.json loop_2_martha_turn (strictly gating hint_id lines!)
	if _v2_martha_choices.is_empty():
		_load_v2_martha_choices()
	if _v2_martha_choices.has(choice_id):
		var v2_choice: Dictionary = _v2_martha_choices[choice_id] as Dictionary
		var v2_utt: String = str(v2_choice.get("utterance", ""))
		if not v2_utt.is_empty():
			utterance = v2_utt
		var allowed_lines_var: Variant = v2_choice.get("allowed_lines", [])
		if allowed_lines_var is Array:
			for line_var: Variant in (allowed_lines_var as Array):
				if not (line_var is Dictionary):
					continue
				var line_dict: Dictionary = line_var as Dictionary
				var req_hint: String = str(line_dict.get("hint_id", ""))
				if not req_hint.is_empty() and not allowed_hints.has(req_hint):
					continue
				var line_text: String = str(line_dict.get("text", ""))
				if not line_text.is_empty() and not dialogues.has(line_text):
					dialogues.append(line_text)

	# Append authorized hint lines from data/npcs.json clue_unlock_rules
	if _npcs_cache.has("martha") and not allowed_hints.is_empty():
		var martha_data: Dictionary = _npcs_cache["martha"] as Dictionary
		var rules: Array = martha_data.get("clue_unlock_rules", []) as Array
		for rule_var: Variant in rules:
			if not (rule_var is Dictionary):
				continue
			var rule: Dictionary = rule_var as Dictionary
			var hint_id: String = str(rule.get("hint_id", ""))
			var hint_text: String = str(rule.get("hint_text", ""))
			if not hint_id.is_empty() and allowed_hints.has(hint_id) and not hint_text.is_empty():
				if not dialogues.has(hint_text):
					dialogues.append(hint_text)

	return {
		"utterance": utterance,
		"response_options": {
			"dialogue": dialogues,
			"emotion": emotions,
			"affection_delta": deltas,
		},
	}


func _get_npc_system_prompt(npc_id: String) -> String:
	if _npcs_cache.is_empty():
		_load_npcs_data()
	if not _npcs_cache.has(npc_id):
		return ""
	return str((_npcs_cache[npc_id] as Dictionary).get("system_prompt", ""))


func _load_npcs_data() -> void:
	_npcs_cache.clear()
	var res: Dictionary = ContentDataLoader.load_json_file("res://data/npcs.json")
	if not bool(res.get("ok", false)):
		return
	var doc: Dictionary = res["data"] as Dictionary
	var raw_npcs: Variant = doc.get("npcs", [])
	if raw_npcs is Array:
		for npc_var: Variant in raw_npcs:
			if npc_var is Dictionary:
				var npc: Dictionary = npc_var as Dictionary
				var nid: String = str(npc.get("npc_id", ""))
				if not nid.is_empty():
					_npcs_cache[nid] = npc


func _load_v2_martha_choices() -> void:
	_v2_martha_choices.clear()
	var path: String = "res://data/story_beats_v2.json"
	if not FileAccess.file_exists(path):
		return
	var res: Dictionary = ContentDataLoader.load_json_file(path)
	if not bool(res.get("ok", false)):
		return
	var doc: Dictionary = res["data"] as Dictionary
	var beats_var: Variant = doc.get("beats", [])
	if not (beats_var is Array):
		return
	for b_var: Variant in (beats_var as Array):
		if not (b_var is Dictionary):
			continue
		var beat: Dictionary = b_var as Dictionary
		if str(beat.get("beat_id", "")) != "loop_2_martha_turn":
			continue
		var choices_var: Variant = beat.get("npc_choices", [])
		if choices_var is Array:
			for c_var: Variant in (choices_var as Array):
				if c_var is Dictionary:
					var c: Dictionary = c_var as Dictionary
					var cid: String = str(c.get("choice_id", ""))
					if not cid.is_empty():
						_v2_martha_choices[cid] = c
		break


func _load_provider_config_if_present() -> void:
	var config_paths: Array[String] = [
		"res://data/ai/provider_config.json",
		"user://ai_provider.json",
	]
	for path: String in config_paths:
		if not FileAccess.file_exists(path):
			continue
		var res: Dictionary = ContentDataLoader.load_json_file(path)
		if not bool(res.get("ok", false)):
			continue
		var cfg: Dictionary = res["data"] as Dictionary
		var adapter: String = str(cfg.get("adapter_id", "local"))
		var endpoint: String = str(cfg.get("endpoint_url", "")).strip_edges()
		if cfg.has("allow_insecure_localhost_in_debug"):
			allow_insecure_localhost_in_debug = bool(cfg["allow_insecure_localhost_in_debug"])
		if cfg.has("tls_ca_cert_path"):
			configure_tls_ca_cert(str(cfg["tls_ca_cert_path"]))
		if adapter == "http" and is_endpoint_url_allowed(endpoint):
			_service_mode = ServiceMode.OPENAI_COMPATIBLE_API
			_api_endpoint_url = endpoint
		else:
			_service_mode = ServiceMode.MOCK_FALLBACK
			_api_endpoint_url = ""
		if cfg.has("model") and not str(cfg["model"]).strip_edges().is_empty():
			_api_model = str(cfg["model"]).strip_edges()
