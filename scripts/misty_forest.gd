@tool
extends Node2D

const Scenery = preload("res://scripts/scenery_layers.gd")

@onready var _ground_layer: TileMapLayer = $GroundLayer
@onready var _forest_layer: TileMapLayer = $ForestLayer
@onready var _mist_particles: GPUParticles2D = $MistParticles
@onready var _basic_enemy: BasicEnemy = $BasicEnemy
@onready var _ore_zone: InteractableZone = $Interactables/forest_ore
@onready var _herb_zone: InteractableZone = $Interactables/forest_herb
@onready var _elite_gate: InteractableZone = $Interactables/elite_gate
@onready var _old_furnace: InteractableZone = $Interactables/act1_old_furnace
@onready var _shelter_passage: InteractableZone = $Interactables/act1_shelter_passage

var _standalone_camera: Camera2D = null
var _standalone_actor: ActorController = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_forest_tilemap()
	if _mist_particles != null:
		_mist_particles.emitting = true

	if Engine.is_editor_hint():
		return

	if _basic_enemy != null:
		_basic_enemy.enemy_defeated.connect(_on_enemy_defeated)

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.connect("state_changed", _on_game_state_changed)
		gs.connect("stage_changed", _on_stage_changed)
		_sync_forest_state()

	# Standalone F6 prototype playtest mode: auto-spawn playable Noah + Camera2D + Forest BGM
	if get_parent() == get_tree().root:
		_setup_standalone_prototype()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if _standalone_camera != null and _standalone_actor != null and is_instance_valid(_standalone_actor):
		_standalone_camera.position = Vector2(240.0, 135.0)


func can_enter_elite() -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return false
	var enemy_hp: int = int(gs.get("basic_enemy_hp"))
	var harvested: Array = gs.get("harvested_ids") as Array
	return enemy_hp <= 0 and harvested.has("forest_ore") and harvested.has("forest_herb")


func _sync_forest_state() -> void:
	if not is_inside_tree():
		return
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return
	var harvested: Array = gs.get("harvested_ids") as Array
	var act1: bool = bool(gs.get("act1_active"))
	var route_fight: bool = str(gs.get("stage_id")) == "act1_clear_route"
	var hide_resources: bool = act1 and not route_fight

	if _ore_zone != null:
		var ore_done: bool = hide_resources or harvested.has("forest_ore")
		_ore_zone.visible = not ore_done
		_ore_zone.interaction_enabled = not ore_done

	if _herb_zone != null:
		var herb_done: bool = hide_resources or harvested.has("forest_herb")
		_herb_zone.visible = not herb_done
		_herb_zone.interaction_enabled = not herb_done

	var enemy_hp: int = int(gs.get("basic_enemy_hp"))
	if _basic_enemy != null and is_instance_valid(_basic_enemy):
		if enemy_hp <= 0 or (act1 and not route_fight):
			_basic_enemy.visible = false
			_basic_enemy.process_mode = Node.PROCESS_MODE_DISABLED
		else:
			_basic_enemy.hp = enemy_hp

	if _elite_gate != null:
		var unlocked: bool = can_enter_elite()
		_elite_gate.display_label = "进入森林深处" if unlocked else "森林深处（需击倒小怪并采齐矿草）"
		_elite_gate.placeholder_color = Color(0.55, 0.32, 0.44, 0.85) if unlocked else Color(0.24, 0.36, 0.44, 0.65)
		_elite_gate.queue_redraw()
	if act1:
		_elite_gate.interaction_enabled = route_fight
		_elite_gate.display_label = "东段通行标"
		var stage: String = str(gs.get("stage_id"))
		_old_furnace.interaction_enabled = stage == "act1_ruin"
		_shelter_passage.interaction_enabled = stage == "act1_sanctuary"
		$Interactables/graywood_to_street.interaction_enabled = false
		var modulate_node: CanvasModulate = $ColdMistModulate
		match str(gs.get("weather_id")):
			"dense_fog":
				modulate_node.color = Color("#b6cecb")
				_mist_particles.modulate = Color(0.84, 0.96, 0.97, 1.0)
			"cold_cloud":
				modulate_node.color = Color("#8196be")
				_mist_particles.modulate = Color(0.67, 0.78, 1.0, 0.55)
			"storm_cloud":
				modulate_node.color = Color("#8c9286")
				_mist_particles.modulate = Color(0.66, 0.70, 0.62, 0.60)
			"red_mist":
				modulate_node.color = Color("#b88184")
				_mist_particles.modulate = Color(1.0, 0.53, 0.50, 0.95)
		$SceneryAtmosphere.refresh_theme()


func _on_game_state_changed(_revision: int) -> void:
	if not GameState.act1_active or GameState.map_ready:
		_sync_forest_state()


func _on_stage_changed(_prev: String, _next: String) -> void:
	_on_game_state_changed(0)


func _setup_standalone_prototype() -> void:
	var noah_packed: PackedScene = load("res://scenes/actors/noah.tscn") as PackedScene
	if noah_packed != null:
		var noah: ActorController = noah_packed.instantiate() as ActorController
		noah.name = "PreviewNoah"
		noah.combat_enabled = true
		var spawn: Node2D = get_node_or_null("Spawns/noah_at_forest_gate") as Node2D
		noah.global_position = spawn.global_position if spawn != null else Vector2(72.0, 152.0)
		add_child(noah)
		_standalone_actor = noah
		var zones: Array[InteractableZone] = []
		var inter_root: Node = get_node_or_null("Interactables")
		if inter_root != null:
			for c: Node in inter_root.get_children():
				if c is InteractableZone:
					zones.append(c as InteractableZone)
		noah.set_interactables(zones)
		noah.show_bark("灰雾森林原型：WASD 移动 | J 挥剑 | K 闪避残影", 4.0)

	var cam := Camera2D.new()
	cam.name = "PreviewCamera"
	cam.position = Vector2(240.0, 135.0)
	cam.zoom = Vector2(4.0, 4.0)
	var shake := CameraShake.new()
	shake.name = "CameraShake"
	shake.add_to_group("camera_shake")
	cam.add_child(shake)
	add_child(cam)
	_standalone_camera = cam

	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null:
		am.call("play_bgm", &"bgm_forest_mist", 0.6)


func _on_enemy_defeated(_enemy: BasicEnemy) -> void:
	if _standalone_actor != null and is_instance_valid(_standalone_actor):
		_standalone_actor.show_bark("已击散灰雾小怪！", 2.2)
	_sync_forest_state()


func _build_forest_tilemap() -> void:
	Scenery.paint_tile_layers(_ground_layer, _forest_layer, Scenery.FOREST_ART, 9)
