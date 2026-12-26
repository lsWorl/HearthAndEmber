extends Node

const RootScene: PackedScene = preload("res://scenes/mvp_root.tscn")
const BossScript = preload("res://scenes/dungeon/MistTideLord.gd")

var _root: Node
var _director: Node
var _dialogue: Node
var _failed: bool = false


func _ready() -> void:
	run.call_deferred()


func run() -> void:
	_root = RootScene.instantiate()
	add_child(_root)
	_director = _root.call("get_presentation") as Node
	_dialogue = _root.call("get_presentation_dialogue") as Node
	var title: Node = _root.call("get_title_screen") as Node
	title.call("close_title")
	title.emit_signal("start_requested")
	var expected_days: Array[int] = [1, 1, 1, 2, 2, 2, 3, 3, 3, 3, 3, 4, 4, 5, 5, 5, 6, 6, 7, 7, 1]
	var stages: Array[String] = [
		"act1_arrival", "act1_inventory", "act1_open_shop", "erin_forge", "erin_sell",
		"act1_sword_delivery", "act1_market_rain", "act1_store_lamp", "act1_rain_aid", "act1_rain_aid_push",
		"act1_tower_sleep", "act1_shortage", "act1_clear_route", "act1_restock",
		"act1_repairs", "act1_ruin", "act1_ramparts", "act1_sanctuary",
		"act1_gate_alarm", "act1_boss", "act1_epilogue"
	]
	for index: int in range(stages.size()):
		var stage: String = stages[index]
		if not await _wait_roam(stage):
			get_tree().quit(1)
			return
		_expect(GameState.day_index == expected_days[index] and GameState.day_index == LoopManager.day_index, "canonical day for " + stage)
		_expect(int(_root.call("get_active_map_count")) == 1, "one mounted map: " + stage)
		var beat: Dictionary = GameState.get_act1_beat()
		var actor: ActorController = _root.call("get_active_actor") as ActorController
		var map: Node = _root.call("get_active_map_node") as Node
		_expect(actor.actor_id == str(beat["protagonist_id"]), "protagonist for " + stage)
		_expect(map.has_node("Spawns/" + str(beat["spawn_id"])), "authored marker for " + stage)
		_expect(not bool(GameState.truth_flags["knows_curse_truth"]) and not bool(GameState.truth_flags["knows_bloodline"]), "protected truths remain hidden")
		_expect(bool(GameState.truth_flags["knows_time_loop"]) == (stage == "act1_epilogue"), "exact reveal gate for " + stage)
		_expect(GameState.get_display_metrics().has("loop_count") == (stage == "act1_epilogue"), "loop count does not leak before the epilogue")
		match stage:
			"act1_arrival":
				var start_x: float = actor.global_position.x
				Input.action_press(&"move_right")
				for frame: int in range(12):
					await get_tree().physics_frame
				Input.action_release(&"move_right")
				_expect(actor.global_position.x > start_x + 8.0, "physically walk along the camp approach")
			"erin_forge":
				_expect(GameState.dispatch_action("start_forge", {"forge_mode": "normal"}, GameState.scene_epoch)["ok"], "start actual forge")
				continue
			"act1_sword_delivery":
				_expect(GameState.sword_owner_id == "barton", "sword carried across the gate")
			"act1_market_rain", "act1_store_lamp", "act1_rain_aid", "act1_rain_aid_push", "act1_tower_sleep":
				_expect(GameState.weather_id == "rain", "continuous storm on both sides of the gate")
			"act1_shortage":
				_expect(GameState.get_act1_ore_price() == 6, "closed route price")
			"act1_clear_route":
				_expect(not GameState.complete_act1_beat("elite_gate", GameState.scene_epoch), "beast blocks route completion")
				var enemy: BasicEnemy = map.get_node("BasicEnemy") as BasicEnemy
				for attack: int in range(3):
					actor.global_position = enemy.global_position + Vector2(-12, 0)
					actor.facing_direction = Vector2.RIGHT
					actor.call("_start_attack")
					actor.set("_attack_cooldown_sec", 0.0)
				_expect(GameState.basic_enemy_hp == 0, "forest damage uses actor combat path")
			"act1_restock":
				_expect(WorldMemory.has_world_event("trade_route_cleared") and GameState.get_act1_ore_price() == 3, "discount after opening route")
			"act1_repairs":
				_expect(GameState.shop_gold == 16 and int(GameState.shop_materials["iron_ore"]) == 3, "six coins for two ore")
			"act1_ruin":
				_expect(GameState.weather_id == "cold_cloud" and int(GameState.shop_materials["iron_ore"]) == 2, "actual repairs consumed one ore")
			"act1_sanctuary":
				_expect(GameState.weather_id == "storm_cloud" and WorldMemory.has_world_event("latch_reinforced"), "dark cloud and defense state")
			"act1_boss":
				var epoch: int = GameState.scene_epoch
				GameState.apply_act1_boss_hit(30, epoch)
				_expect(GameState.scene_epoch == epoch + 1 and GameState.noah_hp == 30 and LoopManager.death_count == 0, "early depletion retries at the trail without recording a death")
				_expect(not GameState.apply_act1_boss_hit(9, epoch), "stale attacks cannot touch the replacement attempt")
				if not await _wait_roam("act1_boss"):
					get_tree().quit(1)
					return
				await _play_boss(_root.call("get_active_map_node") as Node, _root.call("get_active_actor") as ActorController)
				continue
			"act1_epilogue":
				_expect(GameState.spawn_id == "noah_north_walk" and actor.global_position.distance_to(Vector2(45, 162)) < 2.0, "Day 1 return uses exact north walk spawn")
				_expect(GameState.weather_id == "clear" and LoopManager.loop_index == 2 and LoopManager.death_count == 1, "one completed death and clean Day 1")
				_expect(WorldMemory.has_clue("clue_first_rewind") and not WorldMemory.has_world_event("trade_route_cleared"), "notebook persists while physical route resets")
		await _interact(map, actor, str(beat["trigger_id"]))
	_expect(GameState.act1_finished, "epilogue ends Act I")
	_root.call("return_to_title")
	await get_tree().process_frame
	_expect(not GameState.act1_active and not bool(GameState.truth_flags["knows_time_loop"]), "return resets Act I and truth flags")
	print("ACT1_CHECK: ", "FAIL" if _failed else "PASS")
	get_tree().quit(1 if _failed else 0)


func _interact(map: Node, actor: ActorController, target: String) -> void:
	var zone: InteractableZone = map.get_node_or_null("Interactables/" + target) as InteractableZone
	_expect(zone != null and zone.interaction_enabled, "reachable target " + target)
	if zone == null:
		return
	actor.global_position = zone.global_position
	await get_tree().physics_frame
	actor.call("_refresh_nearest_interactable")
	_expect(bool(_root.call("_handle_interact_input")), "normal interact routing for " + target)
	for step: int in range(12):
		if not bool(_dialogue.call("is_open")):
			break
		var event := InputEventAction.new()
		event.action = &"confirm"
		event.pressed = true
		_dialogue.call("handle_input", event)


func _play_boss(map: Node, actor: ActorController) -> void:
	var boss: BossScript = map.get_node("MistTideLord") as BossScript
	_expect(GameState.weather_id == "red_mist", "boss inherits Day 7 red mist")
	actor.global_position = boss.global_position + Vector2(-20, 0)
	var seen: Dictionary = {}
	for frame: int in range(800):
		await get_tree().process_frame
		if GameState.stage_id != "act1_boss":
			break
		var state: int = int(boss.get("_state"))
		seen[state] = true
		if state == BossScript.State.RECOVERY:
			actor.global_position = boss.global_position + Vector2(-16, 0)
			actor.facing_direction = Vector2.RIGHT
			if float(actor.get("_attack_cooldown_sec")) <= 0.0:
				actor.call("_start_attack")
				HitstopManager.cancel_hitstop()
		else:
			actor.global_position = boss.global_position + Vector2(-56, -26)
	_expect(seen.has(BossScript.State.SLAM_WINDUP) and seen.has(BossScript.State.LUNGE_WINDUP), "both telegraphs ran: %s" % [seen.keys()])
	_expect(GameState.stage_id == "act1_sacrifice" and boss.hp == 40, "40% triggers authored sacrifice")
	for frame: int in range(250):
		await get_tree().process_frame
		if GameState.stage_id == "noah_awakening":
			_expect(GameState.sword_owner_id == "broken" and not bool(GameState.truth_flags["knows_time_loop"]), "blade breaks before hidden rewind completes")
			return
	_expect(false, "sacrifice reaches automatic rewind")


func _wait_roam(stage: String) -> bool:
	for frame: int in range(960):
		await get_tree().process_frame
		if GameState.stage_id == stage and GameState.map_ready and not bool(_director.call("is_input_locked")):
			return true
	_expect(false, "timed out waiting for %s, currently %s ready=%s special=%s track=%s mount=%s dialogue=%s" % [stage, GameState.stage_id, GameState.map_ready, _director.get("_special"), (_director.get("_track") as Dictionary).get("transition_id", ""), _director.get("_mount_epoch"), _dialogue.get("_mode")])
	return false


func _expect(condition: bool, description: String) -> void:
	if not condition:
		_failed = true
		push_error("ACT1_CHECK: " + description)


