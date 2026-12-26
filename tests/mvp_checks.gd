extends Node

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run_all_tests")


func _run_all_tests() -> void:
	print("=== Hearth & Ember: Milestone 1 & 2 Automated Checks ===")

	_test_autoload_order()
	_test_json_loading_and_consistency()
	_test_cold_start_and_epoch_guards()
	_test_truth_flags_and_ui_disguise()
	_test_maps_spawns_and_root_switching()
	_test_actor_interactable_tiebreak()
	_test_ai_service_dual_mode_and_validation()
	_test_m2_normal_forge_0_hits_and_close_shop()
	_test_m2_normal_forge_3_hits_and_window_boundaries()
	_test_m2_forced_mana_forge_and_curse_ui_toggle()
	_test_m2_scenes_structure()
	_test_audio_and_juice_components()
	_test_shop_inspect_slots_and_misty_forest()
	_test_town_street_and_forest_prerequisites()
	_test_ai_service_martha_v2_and_firewall()
	_test_audio_manager_30x_rapid_replay()
	_test_telemetry_bridge_and_localhost_loopback_policy()
	await _test_e2e_merged_mvp_root_full_flow()

	print("=== Results: %d passed, %d failed ===" % [_passed, _failed])
	if _failed > 0:
		for msg: String in _failures:
			push_error("[FAIL] %s" % msg)
			print("[FAIL] %s" % msg)
	else:
		print("[ALL MVP MERGE, AUDIO, PRESENTATION & E2E CHECKS PASSED]")

	# Restore clean fresh state so editor testing isn't polluted
	GameState._reset_for_tests()

	if DisplayServer.get_name() == "headless":
		get_tree().quit(0 if _failed == 0 else 1)


func _assert_true(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		_failures.append(label)
		print("[FAIL] %s" % label)


func _assert_eq(actual: Variant, expected: Variant, label: String) -> void:
	if actual == expected:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		var detail: String = "%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)]
		_failures.append(detail)
		print("[FAIL] %s" % detail)


func _test_autoload_order() -> void:
	var root: Window = get_tree().root
	var expected_order: Array[String] = ["WorldMemory", "LoopManager", "GameState", "AIService"]
	var found_order: Array[String] = []
	for child: Node in root.get_children():
		if expected_order.has(child.name):
			found_order.append(child.name)
	_assert_eq(found_order, expected_order, "Autoload registration order matches architecture contract")


func _test_json_loading_and_consistency() -> void:
	var report: Dictionary = ContentDataLoader.load_all()
	_assert_true(bool(report.get("ok", false)), "All 4 JSON files load and pass cross-file consistency validation")
	var errors: Array = report.get("errors", []) as Array
	_assert_eq(errors.size(), 0, "JSON validator reports zero errors")
	var summary: Dictionary = report.get("summary", {}) as Dictionary
	_assert_eq(int(summary.get("beats", 0)), 17, "story_beats.json contains 17 MVP beats")
	_assert_eq(int(summary.get("maps", 0)), 3, "mvp_content.json defines 3 MVP maps")


func _test_cold_start_and_epoch_guards() -> void:
	GameState._reset_for_tests()
	_assert_eq(GameState.stage_id, "", "Pre-start stage_id is empty")
	_assert_eq(GameState.map_ready, false, "Pre-start map_ready is false")

	var start_res: Dictionary = GameState.start_new_game()
	_assert_true(bool(start_res.get("ok", false)), "start_new_game succeeds on cold start")
	_assert_eq(GameState.stage_id, "erin_forge", "Initial stage is erin_forge")
	_assert_eq(GameState.protagonist_id, "erin", "Initial protagonist is erin")
	_assert_eq(GameState.map_id, "hearth_shop", "Initial map is hearth_shop")
	_assert_eq(GameState.spawn_id, "erin_at_counter", "Initial spawn is erin_at_counter")
	_assert_eq(GameState.scene_epoch, 1, "Initial scene_epoch is 1")
	_assert_eq(GameState.map_ready, false, "map_ready remains false prior to acknowledge_map")

	var dup_start: Dictionary = GameState.start_new_game()
	_assert_eq(str(dup_start.get("error_code", "")), "already_done", "Duplicate start_new_game rejected with already_done")

	# Actions before map ready must be rejected with zero mutation
	var rev_before: int = GameState.revision
	var early_action: Dictionary = GameState.dispatch_action("start_forge", {"forge_mode": "normal"}, 1)
	_assert_eq(str(early_action.get("error_code", "")), "stale_scene", "Action before acknowledge_map rejected")
	_assert_eq(GameState.revision, rev_before, "Rejected action does not increment revision")

	# Wrong epoch ack rejected
	var bad_ack: Dictionary = GameState.acknowledge_map(999)
	_assert_eq(str(bad_ack.get("error_code", "")), "stale_scene", "acknowledge_map rejects wrong scene_epoch")
	_assert_eq(GameState.map_ready, false, "Wrong ack leaves map_ready false")

	# Valid ack succeeds
	var good_ack: Dictionary = GameState.acknowledge_map(1)
	_assert_true(bool(good_ack.get("ok", false)), "acknowledge_map(1) succeeds")
	_assert_eq(GameState.map_ready, true, "map_ready becomes true after valid ack")

	# Stale epoch action rejected with zero mutation
	var rev_after_ack: int = GameState.revision
	var stale_action: Dictionary = GameState.dispatch_action("start_forge", {"forge_mode": "normal"}, 0)
	_assert_eq(str(stale_action.get("error_code", "")), "stale_scene", "Stale scene_epoch action rejected")
	_assert_eq(GameState.revision, rev_after_ack, "Stale action causes no state mutation")


func _test_truth_flags_and_ui_disguise() -> void:
	GameState._reset_for_tests()
	GameState.start_new_game()
	GameState.acknowledge_map(GameState.scene_epoch)

	var lm_flags: Dictionary = LoopManager.truth_flags
	var gs_flags: Dictionary = GameState.truth_flags
	_assert_eq(bool(lm_flags.get("knows_time_loop", true)), false, "LoopManager.truth_flags.knows_time_loop defaults to false")
	_assert_eq(bool(lm_flags.get("knows_curse_truth", true)), false, "LoopManager.truth_flags.knows_curse_truth defaults to false")
	_assert_eq(bool(lm_flags.get("knows_bloodline", true)), false, "LoopManager.truth_flags.knows_bloodline defaults to false")
	_assert_eq(gs_flags, lm_flags, "GameState.truth_flags mirrors LoopManager.truth_flags")

	# Verify deep-copy protection
	gs_flags["knows_curse_truth"] = true
	_assert_eq(bool(GameState.truth_flags.get("knows_curse_truth", true)), false, "Mutating truth_flags copy does not mutate singleton")

	# Verify cold-start dual-layer UI projection (locked)
	var metrics: Dictionary = GameState.get_display_metrics()
	_assert_true(metrics.has("day_index"), "Cold start display metrics include day_index")
	_assert_true(metrics.has("curse_erosion"), "Cold start Erin metrics include curse_erosion")
	_assert_true(metrics.has("shop_gold"), "Cold start Erin metrics include shop_gold")
	_assert_true(metrics.has("shop_materials"), "Cold start Erin metrics include shop_materials")
	_assert_true(not metrics.has("loop_count"), "Cold start hides loop_count")
	_assert_true(not metrics.has("loop_memory_score"), "Cold start hides loop_memory_score")
	_assert_true(not metrics.has("death_count"), "Display metrics never expose death_count")
	_assert_eq(GameState.get_display_metric_label("loop_count"), "", "get_display_metric_label('loop_count') is empty when locked")

	var erin_meter: Dictionary = metrics["curse_erosion"] as Dictionary
	_assert_eq(str(erin_meter.get("label", "")), "炉火疲惫", "Locked Erin meter displays '炉火疲惫'")
	_assert_eq(str(erin_meter.get("style_id", "")), "warm_stamina", "Locked Erin meter uses warm_stamina style")
	_assert_eq(int(erin_meter.get("value", -1)), 12, "Initial curse_erosion value is 12")
	_assert_eq(int(erin_meter.get("floor_value", -1)), 12, "Initial curse_erosion_floor is 12")

	# Verify public non-spoiler profiles
	var erin_profile: Dictionary = GameState.get_public_profile("erin")
	var noah_profile: Dictionary = GameState.get_public_profile("noah")
	_assert_eq(str(erin_profile.get("display_name", "")), "武器铺老板艾琳", "Public Erin profile name matches GDD")
	_assert_eq(str(noah_profile.get("display_name", "")), "流浪冒险者诺亚", "Public Noah profile name matches GDD")

	# Verify unlocked dual-layer switch via internal test fixture (values unchanged)
	LoopManager._apply_truth_flag_for_test_fixture("knows_curse_truth", true)
	var unlocked_meter: Dictionary = (GameState.get_display_metrics()["curse_erosion"]) as Dictionary
	_assert_eq(str(unlocked_meter.get("label", "")), "余烬侵蚀", "Unlocked Erin meter switches to '余烬侵蚀'")
	_assert_eq(str(unlocked_meter.get("style_id", "")), "ember_erosion", "Unlocked Erin meter switches to ember_erosion")
	_assert_eq(int(unlocked_meter.get("value", -1)), 12, "Unlocking truth preserves underlying value")
	_assert_eq(int(unlocked_meter.get("floor_value", -1)), 12, "Unlocking truth preserves floor_value")

	# Verify knows_time_loop unlocks loop_count
	LoopManager._apply_truth_flag_for_test_fixture("knows_time_loop", true)
	_assert_eq(GameState.get_display_metric_label("loop_count"), "周目", "Unlocking knows_time_loop reveals '周目'")


func _test_maps_spawns_and_root_switching() -> void:
	GameState._reset_for_tests()
	var root_packed: PackedScene = load("res://scenes/mvp_root.tscn") as PackedScene
	_assert_true(root_packed != null, "mvp_root.tscn loads cleanly")
	if root_packed == null:
		return

	var root_inst: Node2D = root_packed.instantiate() as Node2D
	add_child(root_inst)

	var title_layer: CanvasLayer = root_inst.call("get_title_screen") as CanvasLayer
	_assert_true(title_layer != null and bool(title_layer.call("is_open")), "mvp_root boots on TitleScreen cleanly")

	var pres: Node = root_inst.call("get_presentation") as Node
	root_inst.call("start_play_from_title")
	_step_until_unlocked(root_inst, pres, 80, 0.1)

	_assert_eq(int(root_inst.call("get_active_map_count")), 1, "mvp_root mounts exactly 1 active map after boot_to_shop")
	_assert_eq(GameState.map_ready, true, "mvp_root acknowledges initial map after boot_to_shop")

	# Verify all 3 maps & all 5 spawn points can load while keeping strictly 1 active map
	var transitions: Array[Dictionary] = [
		{"map_id": "hearth_shop", "spawn_id": "noah_at_shop_door", "protagonist_id": "noah"},
		{"map_id": "town_street", "spawn_id": "noah_at_square", "protagonist_id": "noah"},
		{"map_id": "town_street", "spawn_id": "noah_at_street_gate", "protagonist_id": "noah"},
		{"map_id": "graywood", "spawn_id": "noah_at_forest_gate", "protagonist_id": "noah"},
		{"map_id": "hearth_shop", "spawn_id": "erin_at_counter", "protagonist_id": "erin"},
	]
	for tr: Dictionary in transitions:
		var m_id: String = str(tr["map_id"])
		var s_id: String = str(tr["spawn_id"])
		var p_id: String = str(tr["protagonist_id"])
		var req: Dictionary = GameState._request_map_for_verification(m_id, s_id, p_id)
		_assert_true(bool(req.get("ok", false)), "Map transition request succeeds: %s / %s" % [m_id, s_id])
		_step_until_unlocked(root_inst, pres, 80, 0.1)
		_assert_eq(int(root_inst.call("get_active_map_count")), 1, "Single active map maintained after loading %s" % m_id)
		var map_node: Node2D = root_inst.call("get_active_map_node") as Node2D
		var spawn_node: Node = map_node.get_node_or_null("Spawns/%s" % s_id) if map_node != null else null
		_assert_true(spawn_node != null, "Spawn marker '%s' exists on map '%s'" % [s_id, m_id])

	remove_child(root_inst)
	root_inst.queue_free()


func _test_actor_interactable_tiebreak() -> void:
	var erin_packed: PackedScene = load("res://scenes/actors/erin.tscn") as PackedScene
	var actor: ActorController = erin_packed.instantiate() as ActorController
	actor.global_position = Vector2(100.0, 100.0)
	add_child(actor)

	var zone_b := InteractableZone.new()
	zone_b.interact_id = "z_target"
	zone_b.display_label = "目标Z"
	zone_b.global_position = Vector2(116.0, 100.0) # distance 16 <= 24

	var zone_a := InteractableZone.new()
	zone_a.interact_id = "a_target"
	zone_a.display_label = "目标A"
	zone_a.global_position = Vector2(84.0, 100.0) # distance 16 <= 24 (equidistant)

	var zone_far := InteractableZone.new()
	zone_far.interact_id = "0_too_far"
	zone_far.display_label = "过远"
	zone_far.global_position = Vector2(130.0, 100.0) # distance 30 > 24

	add_child(zone_b)
	add_child(zone_a)
	add_child(zone_far)

	var zones: Array[InteractableZone] = [zone_b, zone_a, zone_far]
	actor.set_interactables(zones)
	var selected: InteractableZone = actor.get_highlighted_interactable()
	_assert_true(selected != null and selected.interact_id == "a_target", "Equidistant interactables within 24px tie-break lexicographically")

	actor.queue_free()
	zone_b.queue_free()
	zone_a.queue_free()
	zone_far.queue_free()


func _test_ai_service_dual_mode_and_validation() -> void:
	GameState._reset_for_tests()
	GameState.start_new_game()
	GameState.acknowledge_map(GameState.scene_epoch)

	_assert_eq(AIService.protocol_version, 1, "AIService.protocol_version == 1")
	_assert_eq(AIService.timeout_ms, 2500, "AIService.timeout_ms == 2500")
	_assert_eq(AIService.adapter_id, "local", "AIService defaults to local / MOCK_FALLBACK mode")
	_assert_eq(AIService.service_mode, AIService.ServiceMode.MOCK_FALLBACK, "AIService.service_mode defaults to MOCK_FALLBACK")

	# Verify npcs.json mock fallback loading
	var fb_hearth: Dictionary = AIService.get_mock_fallback_for_npc("martha", 2, "ask_about_hearth")
	var fb_quiet: Dictionary = AIService.get_mock_fallback_for_npc("martha", 2, "ask_for_quiet")
	_assert_true(not fb_hearth.is_empty(), "AIService loads Martha ask_about_hearth fallback from data/npcs.json")
	_assert_true(not fb_quiet.is_empty(), "AIService loads Martha ask_for_quiet fallback from data/npcs.json")

	# Reject request in wrong stage
	var wrong_stage: Dictionary = AIService.request_turn("martha", "ask_about_hearth", GameState.scene_epoch)
	_assert_eq(str(wrong_stage.get("error_code", "")), "invalid_stage", "AIService rejects request_turn during erin_forge")

	# Verify schema & spoiler whitelist validation
	var ctx: Dictionary = AIService.build_request_context("martha", "ask_about_hearth")
	var valid_resp: Dictionary = (fb_hearth.get("response", {}) as Dictionary).duplicate(true)
	var ok_check: Dictionary = AIService.validate_response_payload(valid_resp, ctx)
	_assert_true(bool(ok_check.get("ok", false)), "AIService validator accepts whitelisted mock response")

	var spoiler_resp: Dictionary = valid_resp.duplicate(true)
	spoiler_resp["dialogue"] = "其实艾琳是你亲姐姐，她替你挡下了魔王诅咒。"
	var spoiler_check: Dictionary = AIService.validate_response_payload(spoiler_resp, ctx)
	_assert_eq(str(spoiler_check.get("reason_code", "")), "content_disallowed", "AIService spoiler firewall rejects unauthorized spoiler line with content_disallowed")

	var bad_schema: Dictionary = {"dialogue": "测试"}
	var schema_check: Dictionary = AIService.validate_response_payload(bad_schema, ctx)
	_assert_eq(str(schema_check.get("reason_code", "")), "schema_invalid", "AIService validator rejects incomplete JSON shape with schema_invalid")


func _test_m2_normal_forge_0_hits_and_close_shop() -> void:
	GameState._reset_for_tests()
	GameState.start_new_game()
	GameState.acknowledge_map(GameState.scene_epoch)

	var start_f: Dictionary = GameState.dispatch_action("start_forge", {"forge_mode": "normal"}, GameState.scene_epoch)
	_assert_true(bool(start_f.get("ok", false)), "M2: normal start_forge succeeds")
	# Advance straight to 3.65s with 0 strikes -> quality 0, iron_ore 3->1
	GameState.advance_gameplay(3.65, false)
	_assert_eq(GameState.stage_id, "erin_sell", "M2: normal forge auto-completes to erin_sell at 3.65s")
	_assert_eq(int(GameState.shop_materials.get("iron_ore", -1)), 1, "M2: forge consumes 2 iron_ore (3->1)")
	_assert_eq(GameState.sword_owner_id, "shop", "M2: crafted hearth_sword owned by shop")
	_assert_eq(GameState.sword_quality, 0, "M2: 0 hits normal forge produces quality 0")

	var sell_res: Dictionary = GameState.dispatch_action("sell_sword", {}, GameState.scene_epoch)
	_assert_true(bool(sell_res.get("ok", false)), "M2: sell_sword succeeds once")
	_assert_eq(GameState.shop_gold, 22, "M2: quality 0 sword sells for +12 gold (10->22)")
	_assert_eq(GameState.sword_owner_id, "barton", "M2: sold sword transfers to barton")
	_assert_true(WorldMemory.has_world_event("sword_sold_to_barton"), "M2: WorldMemory records sword_sold_to_barton")
	_assert_eq(GameState.stage_id, "erin_close", "M2: stage advances to erin_close")

	var dup_sell: Dictionary = GameState.dispatch_action("sell_sword", {}, GameState.scene_epoch)
	_assert_eq(str(dup_sell.get("error_code", "")), "invalid_stage", "M2: duplicate sell_sword rejected")

	var close_res: Dictionary = GameState.dispatch_action("close_shop", {}, GameState.scene_epoch)
	_assert_true(bool(close_res.get("ok", false)), "M2: close_shop succeeds")
	_assert_eq(GameState.day_index, 2, "M2: close_shop advances day_index 1->2")
	_assert_eq(GameState.curse_erosion_floor, 15, "M2: normal close_shop raises floor 12->15")
	_assert_eq(GameState.curse_erosion, 15, "M2: normal path curse_erosion displays 15")

	var dup_close: Dictionary = GameState.dispatch_action("close_shop", {}, GameState.scene_epoch)
	_assert_eq(str(dup_close.get("error_code", "")), "already_done", "M2: duplicate close_shop rejected without raising floor")
	_assert_eq(GameState.curse_erosion_floor, 15, "M2: floor stays 15 after duplicate close_shop")

	# Hold Erin HUD for 0.74s (still in erin_close), then reach 0.75s -> switch to Noah in town_street
	GameState.advance_gameplay(0.74, false)
	_assert_eq(GameState.protagonist_id, "erin", "M2: Erin HUD stays visible before 0.75s")
	GameState.advance_gameplay(0.02, false)
	_assert_eq(GameState.protagonist_id, "noah", "M2: protagonist switches to noah after 0.75s")
	_assert_eq(GameState.stage_id, "noah_barton", "M2: stage switches to noah_barton")
	_assert_eq(GameState.map_id, "town_street", "M2: map requests town_street")
	_assert_eq(GameState.spawn_id, "noah_at_square", "M2: spawn is noah_at_square")


func _test_m2_normal_forge_3_hits_and_window_boundaries() -> void:
	GameState._reset_for_tests()
	GameState.start_new_game()
	GameState.acknowledge_map(GameState.scene_epoch)

	GameState.dispatch_action("start_forge", {"forge_mode": "normal"}, GameState.scene_epoch)
	# Window 1: [0.75, 1.25). Start boundary 0.75 scores, duplicate in same window ignored, end boundary 1.25 ignored
	GameState.advance_gameplay(0.75, false)
	GameState.dispatch_action("forge_strike", {}, GameState.scene_epoch)
	GameState.dispatch_action("forge_strike", {}, GameState.scene_epoch)
	_assert_eq((GameState.forge_state.get("hit_window_ids", []) as Array).size(), 1, "M2: start boundary 0.75 scores once and blocks duplicate hit")

	GameState.advance_gameplay(0.50, false) # elapsed = 1.25 (exclusive end)
	GameState.dispatch_action("forge_strike", {}, GameState.scene_epoch)
	_assert_eq((GameState.forge_state.get("hit_window_ids", []) as Array).size(), 1, "M2: end boundary 1.25 does not score")

	# Pause simulation: 0.0 delta keeps window intact
	GameState.advance_gameplay(0.0, false)

	# Window 2: 2.20
	GameState.advance_gameplay(0.95, false) # elapsed = 2.20
	GameState.dispatch_action("forge_strike", {}, GameState.scene_epoch)
	# Window 3: 3.40
	GameState.advance_gameplay(1.20, false) # elapsed = 3.40
	GameState.dispatch_action("forge_strike", {}, GameState.scene_epoch)
	GameState.advance_gameplay(0.25, false) # elapsed = 3.65 -> complete

	_assert_eq(GameState.sword_quality, 3, "M2: 3 valid hits produce quality 3")
	GameState.dispatch_action("sell_sword", {}, GameState.scene_epoch)
	_assert_eq(GameState.shop_gold, 28, "M2: quality 3 sword sells for +18 gold (10->28)")


func _test_m2_forced_mana_forge_and_curse_ui_toggle() -> void:
	GameState._reset_for_tests()
	GameState.start_new_game()
	GameState.acknowledge_map(GameState.scene_epoch)

	GameState.dispatch_action("start_forge", {"forge_mode": "forced_mana"}, GameState.scene_epoch)
	GameState.advance_gameplay(3.65, false) # 0 hits + forced_mana (+1) = quality 1, erosion 12+8=20
	_assert_eq(GameState.sword_quality, 1, "M2: forced_mana 0 hits yields quality 1")
	_assert_eq(GameState.curse_erosion, 20, "M2: forced_mana adds +8 erosion on completion (12->20)")
	_assert_eq(GameState.curse_erosion_floor, 12, "M2: floor stays 12 before close_shop")

	GameState.dispatch_action("sell_sword", {}, GameState.scene_epoch)
	_assert_eq(GameState.shop_gold, 24, "M2: quality 1 sword sells for +14 gold (10->24)")
	GameState.dispatch_action("close_shop", {}, GameState.scene_epoch)
	_assert_eq(GameState.curse_erosion_floor, 15, "M2: forced_mana close_shop floor becomes 15")
	_assert_eq(GameState.curse_erosion, 23, "M2: forced_mana close_shop value becomes 23")

	# Verify locked vs unlocked UI projection at exact fixed value 23 / floor 15
	var locked_m: Dictionary = (GameState.get_display_metrics()["curse_erosion"]) as Dictionary
	_assert_eq(str(locked_m["label"]), "炉火疲惫", "M2: locked UI shows '炉火疲惫'")
	_assert_eq(str(locked_m["style_id"]), "warm_stamina", "M2: locked UI uses warm_stamina")
	LoopManager._apply_truth_flag_for_test_fixture("knows_curse_truth", true)
	var unlocked_m: Dictionary = (GameState.get_display_metrics()["curse_erosion"]) as Dictionary
	_assert_eq(str(unlocked_m["label"]), "余烬侵蚀", "M2: unlocked UI switches to '余烬侵蚀'")
	_assert_eq(str(unlocked_m["style_id"]), "ember_erosion", "M2: unlocked UI switches to ember_erosion")
	_assert_eq(int(unlocked_m["value"]), 23, "M2: toggle preserves value 23")
	_assert_eq(int(unlocked_m["floor_value"]), 15, "M2: toggle preserves floor 15")
	_assert_eq(GameState.shop_gold, 24, "M2: toggle preserves shop_gold 24")


func _test_m2_scenes_structure() -> void:
	var shop_packed: PackedScene = load("res://scenes/shop/WeaponShop.tscn") as PackedScene
	_assert_true(shop_packed != null, "M2: WeaponShop.tscn loads cleanly")
	if shop_packed != null:
		var shop: Node2D = shop_packed.instantiate() as Node2D
		add_child(shop)
		_assert_true(shop.get_node_or_null("FloorLayer") is TileMapLayer, "M2: WeaponShop has FloorLayer TileMapLayer")
		_assert_true(shop.get_node_or_null("WallLayer") is TileMapLayer, "M2: WeaponShop has WallLayer TileMapLayer")
		_assert_true(shop.get_node_or_null("HearthGlowLight") is PointLight2D, "M2: WeaponShop has warm PointLight2D hearth light")
		_assert_true(shop.get_node_or_null("Spawns/erin_at_counter") != null, "M2: WeaponShop has erin_at_counter spawn")
		_assert_true(shop.get_node_or_null("Interactables/forge_anvil") != null, "M2: WeaponShop has forge_anvil")
		_assert_true(shop.get_node_or_null("Interactables/shop_counter") != null, "M2: WeaponShop has shop_counter")
		_assert_true(shop.get_node_or_null("Interactables/shop_door_latch") != null, "M2: WeaponShop has shop_door_latch")
		remove_child(shop)
		shop.queue_free()

	var elina_packed: PackedScene = load("res://scenes/entities/PlayerElina.tscn") as PackedScene
	_assert_true(elina_packed != null, "M2: PlayerElina.tscn loads cleanly")
	if elina_packed != null:
		var elina: Node2D = elina_packed.instantiate() as Node2D
		add_child(elina)
		_assert_true(elina.get_node_or_null("Sprite2D") is Sprite2D, "M2: PlayerElina has Sprite2D")
		var anim: AnimationPlayer = elina.get_node_or_null("AnimationPlayer") as AnimationPlayer
		_assert_true(anim != null and anim.has_animation("walk_down") and anim.has_animation("idle_up"), "M2: PlayerElina has AnimationPlayer with 4-dir animations")
		remove_child(elina)
		elina.queue_free()

	for path: String in [
		"res://scenes/shop/ForgeMinigame.tscn",
		"res://scenes/ui/ShopHUD.tscn",
		"res://scenes/ui/PixelDialogueBox.tscn",
		"res://scenes/shop/NightTransition.tscn",
	]:
		var ps: PackedScene = load(path) as PackedScene
		_assert_true(ps != null, "M2: %s loads cleanly" % path)


func _test_audio_and_juice_components() -> void:
	var am: Node = get_node_or_null("/root/AudioManager")
	_assert_true(am != null, "Audio: AudioManager autoload registered")
	if am != null:
		_assert_eq(int(am.call("get_sfx_pool_size")), 24, "Audio: SFX concurrency pool expanded to 24 slots per AUDIO_SYSTEM_SPEC")

	for sfx_file: String in [
		"sfx_forge_perfect.wav",
		"sfx_forge_miss.wav",
		"sfx_type_female.wav",
		"sfx_type_male.wav",
		"sfx_sword_swing.wav",
		"sfx_sword_hit.wav",
		"sfx_noah_dodge.wav",
		"sfx_rewind_heartbeat.wav",
		"sfx_rewind_hammer_echo.wav",
		"sfx_door_chime.wav",
		"sfx_rain_loop.wav",
		"sfx_hearth_loop.wav",
	]:
		_assert_true(ResourceLoader.exists("res://assets/audio/sfx/%s" % sfx_file), "Audio: Standard spec WAV exists %s" % sfx_file)

	for bgm_file: String in ["bgm_title.ogg", "bgm_shop_warm.ogg", "bgm_forest_mist.ogg", "bgm_rainy_reunion.ogg"]:
		_assert_true(ResourceLoader.exists("res://assets/audio/bgm/%s" % bgm_file), "Audio: Manifest BGM exists %s" % bgm_file)

	# Verify 100% coverage of all story_beats_v2.json cue_ids via cue_alias_map
	if am != null and FileAccess.file_exists("res://data/story_beats_v2.json"):
		var v2_res: Dictionary = ContentDataLoader.load_json_file("res://data/story_beats_v2.json")
		if bool(v2_res.get("ok", false)):
			var missing_cues: Array[String] = []
			var seen: Dictionary = {}
			_collect_all_v2_cues(v2_res["data"], seen)
			for cue_key: Variant in seen.keys():
				var cid: StringName = StringName(str(cue_key))
				if not bool(am.call("has_cue_or_alias", cid)):
					missing_cues.append(str(cue_key))
			_assert_eq(missing_cues.size(), 0, "Audio: 100% of story_beats_v2.json cue_ids covered by manifest or cue_alias_map")

	var hm: Node = get_node_or_null("/root/HitstopManager")
	_assert_true(hm != null, "Juice: HitstopManager autoload registered")
	if hm != null:
		hm.call("trigger_hitstop", 40.0)
		_assert_true(bool(hm.call("is_hitstop_active")), "Juice: HitstopManager activates")
		hm.call("cancel_hitstop")
		_assert_eq(Engine.time_scale, 1.0, "Juice: HitstopManager restores Engine.time_scale to 1.0")

	_assert_true(ResourceLoader.exists("res://scenes/components/CameraShake.gd"), "Juice: CameraShake.gd exists")
	_assert_true(ResourceLoader.exists("res://scenes/components/HitFlash.gdshader"), "Juice: HitFlash.gdshader exists")
	_assert_true(ResourceLoader.exists("res://scenes/components/GhostTrail.gd"), "Juice: GhostTrail.gd exists")


func _collect_all_v2_cues(node: Variant, out_set: Dictionary) -> void:
	if node is Dictionary:
		var d: Dictionary = node as Dictionary
		if d.has("cue_id") and typeof(d["cue_id"]) == TYPE_STRING:
			out_set[str(d["cue_id"])] = true
		if d.has("audio_cue_id") and typeof(d["audio_cue_id"]) == TYPE_STRING:
			out_set[str(d["audio_cue_id"])] = true
		if d.has("audio_cue_ids") and d["audio_cue_ids"] is Array:
			for c: Variant in (d["audio_cue_ids"] as Array):
				out_set[str(c)] = true
		for v: Variant in d.values():
			_collect_all_v2_cues(v, out_set)
	elif node is Array:
		for v: Variant in (node as Array):
			_collect_all_v2_cues(v, out_set)


func _test_shop_inspect_slots_and_misty_forest() -> void:
	var shop_packed: PackedScene = load("res://scenes/shop/WeaponShop.tscn") as PackedScene
	if shop_packed != null:
		var shop: Node2D = shop_packed.instantiate() as Node2D
		add_child(shop)
		_assert_true(shop.get_node_or_null("HearthSparks") is GPUParticles2D, "Atmosphere: WeaponShop has HearthSparks GPUParticles2D")
		var anvil: Sprite2D = shop.get_node_or_null("Props/ForgeAnvil") as Sprite2D
		_assert_true(anvil != null and anvil.material is ShaderMaterial, "Juice: ForgeAnvil has HitFlash ShaderMaterial")
		var new_slots: Array[String] = [
			"inspect_counter_bread",
			"inspect_hearth_fire",
			"inspect_old_smith_photo",
			"inspect_blue_check_hammer",
		]
		for slot_id: String in new_slots:
			_assert_true(shop.get_node_or_null("Interactables/%s" % slot_id) != null, "Slot: WeaponShop aligned to v2 ID %s" % slot_id)
		# Verify non-overlapping separation from shop_counter & hearth_bench
		var counter: Node2D = shop.get_node_or_null("Interactables/shop_counter") as Node2D
		var bread: Node2D = shop.get_node_or_null("Interactables/inspect_counter_bread") as Node2D
		var bench: Node2D = shop.get_node_or_null("Interactables/hearth_bench") as Node2D
		var hearth: Node2D = shop.get_node_or_null("Interactables/inspect_hearth_fire") as Node2D
		_assert_true(counter != null and bread != null and counter.position.distance_to(bread.position) >= 48.0, "Slot: inspect_counter_bread does not overlap shop_counter")
		_assert_true(bench != null and hearth != null and bench.position.distance_to(hearth.position) >= 48.0, "Slot: inspect_hearth_fire does not overlap hearth_bench")
		remove_child(shop)
		shop.queue_free()

	var elina_packed: PackedScene = load("res://scenes/entities/PlayerElina.tscn") as PackedScene
	if elina_packed != null:
		var elina: Node2D = elina_packed.instantiate() as Node2D
		add_child(elina)
		_assert_true(elina.get_node_or_null("BarkLabel") is Label, "Slot: PlayerElina has overhead BarkLabel")
		remove_child(elina)
		elina.queue_free()

	var noah_packed: PackedScene = load("res://scenes/actors/noah.tscn") as PackedScene
	if noah_packed != null:
		var noah: Node2D = noah_packed.instantiate() as Node2D
		add_child(noah)
		_assert_true(noah.get_node_or_null("GhostTrail") is GhostTrail, "Juice: Noah has GhostTrail component")
		_assert_true(noah.get_node_or_null("BarkLabel") is Label, "Slot: Noah has overhead BarkLabel")
		remove_child(noah)
		noah.queue_free()

	var forest_packed: PackedScene = load("res://scenes/dungeon/MistyForest.tscn") as PackedScene
	_assert_true(forest_packed != null, "M3: MistyForest.tscn loads cleanly")
	if forest_packed != null:
		var forest: Node2D = forest_packed.instantiate() as Node2D
		add_child(forest)
		_assert_true(forest.get_node_or_null("GroundLayer") is TileMapLayer, "M3: MistyForest has GroundLayer TileMapLayer")
		_assert_true(forest.get_node_or_null("ForestLayer") is TileMapLayer, "M3: MistyForest has ForestLayer TileMapLayer")
		_assert_true(forest.get_node_or_null("ColdMistModulate") is CanvasModulate, "M3: MistyForest has ColdMistModulate")
		_assert_true(forest.get_node_or_null("MistParticles") is GPUParticles2D, "M3: MistyForest has MistParticles")
		var enemy: BasicEnemy = forest.get_node_or_null("BasicEnemy") as BasicEnemy
		_assert_true(enemy != null, "M3: MistyForest has BasicEnemy")
		if enemy != null:
			enemy.take_hit(10, Vector2.RIGHT)
			_assert_eq(enemy.hp, 20, "M3: BasicEnemy take_hit reduces HP 30->20")
		remove_child(forest)
		forest.queue_free()


func _test_town_street_and_forest_prerequisites() -> void:
	# 1. TownStreet weather toggle & 36px ambient_barks proximity areas
	var street_packed: PackedScene = load("res://scenes/town/TownStreet.tscn") as PackedScene
	_assert_true(street_packed != null, "M3: TownStreet.tscn loads cleanly")
	if street_packed != null:
		var street: Node2D = street_packed.instantiate() as Node2D
		add_child(street)
		street.call("apply_weather_state", "dusk", "clear")
		_assert_eq(bool(street.call("is_rain_night_active")), false, "M3: TownStreet dusk+clear disables rain")
		street.call("apply_weather_state", "night", "rain")
		_assert_eq(bool(street.call("is_rain_night_active")), true, "M3: TownStreet night+rain enables rain FX")
		for npc_area: String in ["BartonBarkArea", "MarthaBarkArea", "TobyBarkArea"]:
			var area: Area2D = street.get_node_or_null("ProximityTriggers/%s" % npc_area) as Area2D
			_assert_true(area != null, "M3: TownStreet has %s" % npc_area)
			if area != null:
				var shape_node: CollisionShape2D = area.get_node_or_null("Shape") as CollisionShape2D
				var circle: CircleShape2D = shape_node.shape as CircleShape2D if shape_node != null else null
				_assert_true(circle != null and absf(circle.radius - 36.0) < 0.01, "M3: %s has exact 36px radius" % npc_area)
		remove_child(street)
		street.queue_free()

	# 2. Forest harvest + enemy defeat + enter_elite prerequisite gate
	GameState._reset_for_tests()
	GameState.start_new_game()
	GameState.acknowledge_map(GameState.scene_epoch)
	# Fast-forward through Loop 1 shop -> town -> forest
	GameState.dispatch_action("start_forge", {"forge_mode": "normal"}, GameState.scene_epoch)
	GameState.advance_gameplay(3.65, false)
	GameState.dispatch_action("sell_sword", {}, GameState.scene_epoch)
	GameState.dispatch_action("close_shop", {}, GameState.scene_epoch)
	GameState.advance_gameplay(0.80, false)
	GameState.acknowledge_map(GameState.scene_epoch)
	GameState.dispatch_action("talk_barton", {}, GameState.scene_epoch)
	var enter_forest: Dictionary = GameState.dispatch_action("use_exit", {"exit_id": "street_to_graywood"}, GameState.scene_epoch)
	_assert_true(bool(enter_forest.get("ok", false)), "M3: street_to_graywood transitions to graywood")
	GameState.acknowledge_map(GameState.scene_epoch)

	# Premature enter_elite must be rejected before enemy defeated & both harvests complete
	var early_elite: Dictionary = GameState.dispatch_action("enter_elite", {}, GameState.scene_epoch)
	_assert_eq(str(early_elite.get("error_code", "")), "invalid_stage", "M3: enter_elite blocked before prerequisites")

	# Harvest ore (+2) and herb (+1); duplicate harvest rejected
	var h_ore: Dictionary = GameState.dispatch_action("harvest", {"node_id": "forest_ore"}, GameState.scene_epoch)
	_assert_true(bool(h_ore.get("ok", false)), "M3: harvest forest_ore succeeds")
	var dup_ore: Dictionary = GameState.dispatch_action("harvest", {"node_id": "forest_ore"}, GameState.scene_epoch)
	_assert_eq(str(dup_ore.get("error_code", "")), "already_done", "M3: duplicate harvest forest_ore blocked")
	var h_herb: Dictionary = GameState.dispatch_action("harvest", {"node_id": "forest_herb"}, GameState.scene_epoch)
	_assert_true(bool(h_herb.get("ok", false)), "M3: harvest forest_herb succeeds")

	# Still blocked while basic enemy HP > 0
	var pre_kill_elite: Dictionary = GameState.dispatch_action("enter_elite", {}, GameState.scene_epoch)
	_assert_eq(str(pre_kill_elite.get("error_code", "")), "invalid_stage", "M3: enter_elite blocked while basic_enemy_hp > 0")

	# 3 hits kill basic enemy (30 -> 20 -> 10 -> 0)
	GameState.dispatch_action("hit_basic", {}, GameState.scene_epoch)
	GameState.dispatch_action("hit_basic", {}, GameState.scene_epoch)
	GameState.dispatch_action("hit_basic", {}, GameState.scene_epoch)
	_assert_eq(GameState.basic_enemy_hp, 0, "M3: 3 melee hits reduce basic_enemy_hp to 0")

	# Now enter_elite succeeds -> noah_elite
	var ok_elite: Dictionary = GameState.dispatch_action("enter_elite", {}, GameState.scene_epoch)
	_assert_true(bool(ok_elite.get("ok", false)), "M3: enter_elite succeeds once enemy dead & ore+herb harvested")
	_assert_eq(GameState.stage_id, "noah_elite", "M3: stage advances to noah_elite")


func _test_ai_service_martha_v2_and_firewall() -> void:
	# Continue from noah_elite -> first death -> rewind -> Loop 2 -> noah_martha
	GameState.advance_gameplay(1.25, false) # noah_awakening
	GameState.advance_gameplay(1.55, false) # complete_rewind -> loop 2 erin_forge
	GameState.acknowledge_map(GameState.scene_epoch)
	GameState.dispatch_action("start_forge", {"forge_mode": "normal"}, GameState.scene_epoch)
	GameState.advance_gameplay(3.65, false)
	GameState.dispatch_action("sell_sword", {}, GameState.scene_epoch)
	GameState.dispatch_action("close_shop", {}, GameState.scene_epoch)
	GameState.advance_gameplay(0.80, false)
	GameState.acknowledge_map(GameState.scene_epoch)
	GameState.dispatch_action("talk_barton", {}, GameState.scene_epoch)
	GameState.dispatch_action("talk_toby", {}, GameState.scene_epoch)
	GameState.acknowledge_map(GameState.scene_epoch)
	GameState.advance_gameplay(2.05, false)
	GameState.dispatch_action("finish_meeting", {}, GameState.scene_epoch)
	_assert_eq(GameState.stage_id, "noah_martha", "AI: Reached loop 2 noah_martha cleanly")

	# Verify context truth_flags injection (true, false, false) & allowed_hint_ids
	var ctx_hearth: Dictionary = AIService.build_request_context("martha", "ask_about_hearth")
	var tf: Dictionary = ctx_hearth.get("truth_flags", {}) as Dictionary
	_assert_eq(bool(tf.get("knows_time_loop", false)), true, "AI: context injects knows_time_loop == true")
	_assert_eq(bool(tf.get("knows_curse_truth", true)), false, "AI: context injects knows_curse_truth == false")
	_assert_eq(bool(tf.get("knows_bloodline", true)), false, "AI: context injects knows_bloodline == false")
	_assert_true((ctx_hearth.get("allowed_hint_ids", []) as Array).has("martha_old_injury"), "AI: ask_about_hearth allows martha_old_injury after first_meeting_seen")

	var ctx_quiet: Dictionary = AIService.build_request_context("martha", "ask_for_quiet")
	_assert_eq((ctx_quiet.get("allowed_hint_ids", []) as Array).size(), 0, "AI: ask_for_quiet keeps allowed_hint_ids empty")

	# Verify remote body parser rejects markdown fences, missing keys, and spoilers
	var fenced: Dictionary = AIService.evaluate_remote_body_text("```json\n{\"dialogue\":\"x\"}\n```", ctx_hearth)
	_assert_eq(str(fenced.get("reason_code", "")), "invalid_json", "AI: markdown-fenced JSON rejected with invalid_json")

	var missing_sa: Dictionary = AIService.evaluate_remote_body_text("{\"dialogue\":\"当然能坐。把手伸过来烤烤，从指尖开始就好。\",\"emotion\":\"calm\",\"affection_delta\":1,\"unlock_clue_id\":\"clue_hearth_refuge\"}", ctx_hearth)
	_assert_eq(str(missing_sa.get("reason_code", "")), "schema_invalid", "AI: missing shop_action rejected with schema_invalid")

	var spoiler_body: Dictionary = AIService.evaluate_remote_body_text("{\"dialogue\":\"这段日子你已经轮回过，镇上的人都记得。\",\"emotion\":\"calm\",\"affection_delta\":1,\"unlock_clue_id\":\"clue_hearth_refuge\",\"shop_action\":null}", ctx_hearth)
	_assert_eq(str(spoiler_body.get("reason_code", "")), "content_disallowed", "AI: spoiler dialogue rejected with content_disallowed")

	# Verify both fallback responses pass strict validator with valid emotion
	for choice_id: String in ["ask_about_hearth", "ask_for_quiet"]:
		var ctx: Dictionary = AIService.build_request_context("martha", choice_id)
		var fb: Dictionary = AIService.get_martha_fallback_response(choice_id)
		var v: Dictionary = AIService.validate_response_payload(fb, ctx)
		_assert_true(bool(v.get("ok", false)), "AI: MOCK_FALLBACK for %s passes strict schema + whitelist validation" % choice_id)
		var emo: String = str(fb.get("emotion", ""))
		_assert_true(emo in ["warm", "calm", "concerned"], "AI: MOCK_FALLBACK for %s returns legal emotion (%s)" % [choice_id, emo])

	# Verify request_turn accepts valid request and returns positive request_id
	AIService.set_service_mode(AIService.ServiceMode.MOCK_FALLBACK)
	var req_res: Dictionary = AIService.request_turn("martha", "ask_about_hearth", GameState.scene_epoch)
	_assert_true(bool(req_res.get("ok", false)) and int(req_res.get("request_id", 0)) > 0, "AI: request_turn returns ok and positive request_id")
	# Cancel cleanly so deferred mock callback doesn't fire after test reset
	AIService._cancel_active_request_internal("stale_context")


func _test_audio_manager_30x_rapid_replay() -> void:
	var am: Node = get_node_or_null("/root/AudioManager")
	_assert_true(am != null, "Merge: AudioManager autoload is present")
	if am == null:
		return

	var cues: Array[StringName] = [
		&"sfx_forge_perfect",
		&"sfx_ui_click",
		&"sfx_sword_swing",
		&"sfx_hit_light",
		&"sfx_door_chime",
	]
	for i: int in range(30):
		var cue: StringName = cues[i % cues.size()]
		am.call("play_sfx", cue, -6.0, 0)

	var max_conns: int = int(am.call("get_max_voice_finished_connections"))
	_assert_true(max_conns <= 1, "Merge: 30x rapid SFX replay keeps <= 1 finished connection per slot (max=%d)" % max_conns)

	# Verify user volume controls & pause round-trip cleanly
	am.call("set_user_volume_percent", &"bgm", 60.0)
	_assert_eq(int(roundf(float(am.call("get_user_volume_percent", &"bgm")))), 60, "Merge: AudioManager stores user BGM volume percent")
	am.call("set_user_volume_percent", &"bgm", 100.0)
	am.call("set_playback_paused", true)
	_assert_eq(bool(am.call("is_playback_paused")), true, "Merge: AudioManager playback pause activates")
	am.call("set_playback_paused", false)
	_assert_eq(bool(am.call("is_playback_paused")), false, "Merge: AudioManager playback pause resumes")


func _test_telemetry_bridge_and_localhost_loopback_policy() -> void:
	# 1. Verify AIService debug loopback HTTP policy (strict localhost-only in debug, HTTPS always allowed)
	var prev_allow: bool = AIService.allow_insecure_localhost_in_debug
	AIService.set_allow_insecure_localhost_in_debug(true)
	_assert_eq(AIService.is_endpoint_url_allowed("https://api.example.com/v1/chat/completions"), true, "AI: HTTPS endpoint always allowed")
	_assert_eq(AIService.is_endpoint_url_allowed("http://127.0.0.1:8088/v1/chat/completions"), OS.is_debug_build(), "AI: 127.0.0.1 HTTP allowed only in debug build")
	_assert_eq(AIService.is_endpoint_url_allowed("http://localhost:8088/v1/chat/completions"), OS.is_debug_build(), "AI: localhost HTTP allowed only in debug build")
	_assert_eq(AIService.is_endpoint_url_allowed("http://localhost.evil.com/v1/chat/completions"), false, "AI: spoofed localhost.evil.com HTTP rejected")
	_assert_eq(AIService.is_endpoint_url_allowed("http://192.168.1.10:8088/v1/chat/completions"), false, "AI: non-loopback LAN HTTP rejected")
	AIService.set_allow_insecure_localhost_in_debug(false)
	_assert_eq(AIService.is_endpoint_url_allowed("http://127.0.0.1:8088/v1/chat/completions"), false, "AI: 127.0.0.1 HTTP rejected when debug loopback flag disabled")
	AIService.set_allow_insecure_localhost_in_debug(prev_allow)

	# 2. Verify TelemetryBridge & PlaytestLogger write valid JSONL session log
	var bridges: Array[Node] = get_tree().get_nodes_in_group("telemetry_bridge")
	_assert_true(not bridges.is_empty(), "Telemetry: TelemetryBridge auto-bootstrapped without modifying project.godot")
	if not bridges.is_empty():
		var bridge: Node = bridges[0]
		bridge.call("start_fresh_session", "user://playtest_logs")
		var log_path: String = str(bridge.call("finish_active_session"))
		_assert_true(not log_path.is_empty() and FileAccess.file_exists(log_path), "Telemetry: PlaytestLogger writes session JSONL file")


func _make_confirm_event() -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = "confirm"
	ev.pressed = true
	return ev


func _step_until_unlocked(root_inst: Node2D, pres: Node, max_steps: int = 120, dt: float = 0.1) -> bool:
	var confirm_ev: InputEventAction = _make_confirm_event()
	for _i: int in range(max_steps):
		root_inst.call("_process", dt)
		if bool(pres.call("is_input_locked")):
			pres.call("handle_input", confirm_ev)
		else:
			return true
	return not bool(pres.call("is_input_locked"))


func _test_e2e_merged_mvp_root_full_flow() -> void:
	GameState._reset_for_tests()
	AIService.set_service_mode(AIService.ServiceMode.MOCK_FALLBACK)

	var root_packed: PackedScene = load("res://scenes/mvp_root.tscn") as PackedScene
	_assert_true(root_packed != null, "E2E: mvp_root.tscn loads for full merge run")
	if root_packed == null:
		return

	var root_inst: Node2D = root_packed.instantiate() as Node2D
	add_child(root_inst)

	var pres: Node = root_inst.call("get_presentation") as Node
	var overlay: Node = root_inst.call("get_presentation_overlay") as Node
	var dlg: Node = root_inst.call("get_presentation_dialogue") as Node
	var title_layer: CanvasLayer = root_inst.call("get_title_screen") as CanvasLayer
	var pause_layer: CanvasLayer = root_inst.call("get_pause_overlay") as CanvasLayer

	_assert_true(pres != null and overlay != null and dlg != null, "E2E: PresentationDirector, TransitionOverlay & PixelDialogueUI wired")
	_assert_true(title_layer != null and bool(title_layer.call("is_open")), "E2E: Boot opens TitleScreen")

	# 1. Start from TitleScreen -> boot_to_shop -> Loop 1 erin_forge unlocked
	root_inst.call("start_play_from_title")
	var unlocked_shop: bool = _step_until_unlocked(root_inst, pres, 80, 0.1)
	_assert_true(unlocked_shop, "E2E: boot_to_shop & loop_1_shop_open finish and unlock Erin")
	_assert_eq(GameState.stage_id, "erin_forge", "E2E: Stage is erin_forge in Loop 1")
	_assert_eq(GameState.map_id, "hearth_shop", "E2E: Active map is hearth_shop")

	# Verify single-authority v2 inspectable plays once per loop & protagonist
	var first_inspect: bool = bool(pres.call("try_interact", "inspect_counter_bread"))
	_assert_true(first_inspect and bool(dlg.call("is_open")), "E2E: inspect_counter_bread opens v2 inspect dialogue")
	_assert_true(_step_until_unlocked(root_inst, pres, 30, 0.1), "E2E: inspect_counter_bread closes cleanly")
	pres.call("try_interact", "inspect_counter_bread")
	_assert_eq(bool(dlg.call("is_open")), false, "E2E: repeat inspect_counter_bread suppressed in same loop")

	# 2. Loop 1 Forge -> Sell -> Close Shop
	GameState.dispatch_action("start_forge", {"forge_mode": "normal"}, GameState.scene_epoch)
	for _f: int in range(40):
		root_inst.call("_process", 0.1)
	_assert_eq(GameState.stage_id, "erin_sell", "E2E: Loop 1 forge advances to erin_sell")

	_assert_true(bool(pres.call("try_interact", "shop_counter")), "E2E: Loop 1 shop_counter triggers sell beat")
	_assert_true(_step_until_unlocked(root_inst, pres, 40, 0.1), "E2E: Loop 1 sell dialogue finishes")
	_assert_eq(GameState.stage_id, "erin_close", "E2E: Loop 1 sell_sword advances to erin_close")

	_assert_true(bool(pres.call("try_interact", "shop_door_latch")), "E2E: Loop 1 shop_door_latch closes shop")
	_assert_true(_step_until_unlocked(root_inst, pres, 80, 0.1), "E2E: shop_to_street_dusk completes & unlocks Noah")
	_assert_eq(GameState.map_id, "town_street", "E2E: Transitioned to town_street")
	_assert_eq(GameState.stage_id, "noah_barton", "E2E: Stage is noah_barton in Loop 1")

	# 3. Street Barton loan -> Forest patrol -> Harvest + Enemy -> Elite
	_assert_true(bool(pres.call("try_interact", "npc_barton")), "E2E: Loop 1 npc_barton triggers loan dialogue")
	_assert_true(_step_until_unlocked(root_inst, pres, 40, 0.1), "E2E: Barton loan completes")
	_assert_eq(GameState.stage_id, "noah_patrol", "E2E: Stage is noah_patrol")

	_assert_true(bool(pres.call("try_interact", "street_to_graywood")), "E2E: street_to_graywood enters MistyForest")
	_assert_true(_step_until_unlocked(root_inst, pres, 100, 0.1), "E2E: graywood mounts & forest entry finishes")
	_assert_eq(GameState.map_id, "graywood", "E2E: Active map is graywood")

	GameState.dispatch_action("harvest", {"node_id": "forest_ore"}, GameState.scene_epoch)
	GameState.dispatch_action("harvest", {"node_id": "forest_herb"}, GameState.scene_epoch)
	GameState.dispatch_action("hit_basic", {}, GameState.scene_epoch)
	GameState.dispatch_action("hit_basic", {}, GameState.scene_epoch)
	GameState.dispatch_action("hit_basic", {}, GameState.scene_epoch)
	var elite_res: Dictionary = GameState.dispatch_action("enter_elite", {}, GameState.scene_epoch)
	_assert_true(bool(elite_res.get("ok", false)), "E2E: enter_elite succeeds after forest prerequisites")
	_assert_eq(GameState.stage_id, "noah_elite", "E2E: Stage is noah_elite")

	# 4. Elite 1.2s -> First death -> 1.5s 4-beat rewind (verify Pause preserves rewind timer!)
	for _e: int in range(15):
		root_inst.call("_process", 0.1)
		if GameState.stage_id == "noah_awakening":
			break
	_assert_eq(GameState.stage_id, "noah_awakening", "E2E: First death enters noah_awakening (no Game Over)")

	# Advance 0.5s into rewind, pause, tick 0.5s, verify frozen
	for _r1: int in range(5):
		root_inst.call("_process", 0.1)
	var elapsed_before_pause: float = GameState.story_elapsed_sec
	root_inst.call("set_paused_for_test", true)
	_assert_true(pause_layer != null and bool(pause_layer.call("is_open")), "E2E: PauseOverlay opens during rewind")
	for _p: int in range(5):
		root_inst.call("_process", 0.1)
	_assert_true(absf(GameState.story_elapsed_sec - elapsed_before_pause) < 0.001, "E2E: Rewind clock stays frozen while paused")
	root_inst.call("set_paused_for_test", false)

	# Finish remaining rewind -> Loop 2 erin_forge + waking_cutaway (4.5s) + waking_to_forge + shop_open
	var unlocked_l2: bool = _step_until_unlocked(root_inst, pres, 160, 0.1)
	_assert_true(unlocked_l2, "E2E: Rewind + waking_cutaway + Loop 2 shop_open complete without softlock")
	_assert_eq(LoopManager.loop_index, 2, "E2E: LoopManager advanced to Loop 2")
	_assert_eq(GameState.stage_id, "erin_forge", "E2E: Loop 2 resumes at Day 1 erin_forge")
	_assert_eq(bool(GameState.truth_flags.get("knows_time_loop", false)), true, "E2E: knows_time_loop unlocked after rewind")
	_assert_eq(bool(GameState.truth_flags.get("knows_curse_truth", true)), false, "E2E: knows_curse_truth stays false")
	_assert_eq(bool(GameState.truth_flags.get("knows_bloodline", true)), false, "E2E: knows_bloodline stays false")

	# 5. Loop 2 Forge -> Sell -> Rain Close -> Barton mark -> Toby invite -> pixel_cg_01 meeting
	GameState.dispatch_action("start_forge", {"forge_mode": "normal"}, GameState.scene_epoch)
	for _f2: int in range(40):
		root_inst.call("_process", 0.1)
	_assert_true(bool(pres.call("try_interact", "shop_counter")), "E2E: Loop 2 shop_counter sells sword")
	_assert_true(_step_until_unlocked(root_inst, pres, 40, 0.1), "E2E: Loop 2 sell completes")
	_assert_true(bool(pres.call("try_interact", "shop_door_latch")), "E2E: Loop 2 shop_door_latch closes shop into rain")
	_assert_true(_step_until_unlocked(root_inst, pres, 80, 0.1), "E2E: Loop 2 rain town_street mounts")
	_assert_eq(GameState.weather_id, "rain", "E2E: Loop 2 town_street has rain weather")

	_assert_true(bool(pres.call("try_interact", "npc_barton")), "E2E: Loop 2 Barton recognizes mark")
	_assert_true(_step_until_unlocked(root_inst, pres, 40, 0.1), "E2E: Loop 2 Barton completes")
	_assert_eq(GameState.stage_id, "noah_toby", "E2E: Stage advances to noah_toby")

	_assert_true(bool(pres.call("try_interact", "npc_toby")), "E2E: Loop 2 Toby invites Noah to hearth shop")
	_assert_true(_step_until_unlocked(root_inst, pres, 140, 0.1), "E2E: pixel_cg_01 meeting (>=2.0s) completes into noah_martha")
	_assert_eq(GameState.map_id, "hearth_shop", "E2E: Noah entered hearth_shop")
	_assert_eq(GameState.stage_id, "noah_martha", "E2E: Stage is noah_martha")

	# 6. Loop 2 Martha AI Turn (MOCK_FALLBACK) -> confirm_ai_line -> noah_hearth
	_assert_true(bool(pres.call("try_interact", "npc_martha")), "E2E: npc_martha opens choice menu")
	pres.call("handle_input", _make_confirm_event()) # selects choice 0 (ask_about_hearth)
	await get_tree().process_frame
	_assert_eq(GameState.stage_id, "noah_ai_line", "E2E: Martha AI turn resolved into noah_ai_line")
	_assert_true(_step_until_unlocked(root_inst, pres, 50, 0.1), "E2E: Martha AI line confirmed into noah_hearth")
	_assert_eq(GameState.stage_id, "noah_hearth", "E2E: Stage is noah_hearth")

	# 7. Hearth bench 3s rest -> loop_fatigue == 0 -> mvp_complete -> end_card
	_assert_true(bool(pres.call("try_interact", "hearth_bench")), "E2E: hearth_bench opens rest choices")
	pres.call("handle_input", _make_confirm_event()) # selects rest choice 0
	for _rest: int in range(120):
		root_inst.call("_process", 0.1)
		if GameState.stage_id == "mvp_complete":
			break
	_assert_eq(GameState.stage_id, "mvp_complete", "E2E: 3s hearth rest advances to mvp_complete")
	_assert_eq(GameState.loop_fatigue, 0, "E2E: Hearth rest clears loop_fatigue to 0")

	# Advance ending lines + fade_to_end_card
	for _end: int in range(120):
		root_inst.call("_process", 0.1)
	var end_rect: CanvasItem = overlay.get("_end") as CanvasItem
	_assert_true(end_rect != null and end_rect.visible, "E2E: End card fades in and stays visible on mvp_complete")
	_assert_eq(GameState.loop_count, 2, "E2E: Final loop_count == 2")
	_assert_eq(GameState.death_count, 1, "E2E: Final death_count == 1")
	_assert_eq(GameState.loop_memory_score, 3, "E2E: Final loop_memory_score == 3")

	# 8. Return to Title resets cleanly
	root_inst.call("return_to_title")
	_assert_eq(GameState.stage_id, "", "E2E: return_to_title resets GameState")
	_assert_eq(int(root_inst.call("get_active_map_count")), 0, "E2E: return_to_title unloads active map")
	_assert_true(bool(title_layer.call("is_open")), "E2E: return_to_title re-opens TitleScreen")

	remove_child(root_inst)
	root_inst.queue_free()
