# `mvp_root.gd` 最小接线补丁

本补丁分块应用到 `scripts/mvp_root.gd`。导演负责演出和经对话确认的事务入口，根场景负责地图实例化、输入路由和一次有效时间推进。目录下四个脚本可以直接实例化，无需改现有 `.tscn`。

## 1. 实例化和信号

将下列常量和字段放在根脚本顶部。用 `_wire_presentation()` 替换 `_ready()` 中旧的地图、剧情和夜幕信号接线。保留现有打铁小游戏信号与相机初始化。失败时结束本次根场景启动并记录错误，避免把玩家留在半接线状态。

```gdscript
const DirectorScript = preload("res://scripts/presentation/PresentationDirector.gd")
const OverlayScript = preload("res://scripts/presentation/TransitionOverlay.gd")
const DialogueScript = preload("res://scripts/presentation/PixelDialogueUI.gd")
const PresentationHudScript = preload("res://scripts/presentation/DisguisedHUD.gd")

var _presentation: DirectorScript
var _presentation_hud: PresentationHudScript

func _wire_presentation() -> bool:
	var overlay := OverlayScript.new()
	var dialogue := DialogueScript.new()
	_presentation_hud = PresentationHudScript.new()
	_presentation = DirectorScript.new()
	add_child(overlay)
	add_child(dialogue)
	add_child(_presentation_hud)
	add_child(_presentation)
	if not _presentation.setup(overlay, dialogue, _camera_shake):
		return false
	_presentation.map_mount_allowed.connect(_load_map_and_spawn)
	_presentation.input_lock_changed.connect(_on_presentation_input_lock_changed)
	GameState.map_requested.connect(_presentation.queue_map_request)
	# 保留旧 HUD 的金币、素材、角色资料、目标、提示和暂停功能。
	var legacy_rows: Array[String] = ["HeaderRow", "MeterContainer"]
	for row: String in legacy_rows:
		var legacy: Control = _hud.get_node_or_null("HudRoot/TopLeftPanel/Margin/VBox/" + row) as Control
		if legacy != null:
			legacy.hide()
	var remaining_panel: Control = _hud.get_node_or_null("HudRoot/TopLeftPanel") as Control
	if remaining_panel != null:
		remaining_panel.position.y = 64.0
	return true

func _on_presentation_input_lock_changed(locked: bool) -> void:
	if locked and is_instance_valid(_active_actor):
		_active_actor.can_move = false
```

`_wire_presentation()` 成功后才执行现有 `GameState.start_new_game()`。如果根场景是重建的，改用 `_presentation.queue_map_request(GameState.map_id, GameState.spawn_id, GameState.scene_epoch)` 加载当前地图。如果旧 `PixelDialogueBox`、`NightTransition` 仍在场景树中，隐藏并禁用它们的处理和输入，解除它们的旧信号连接。旧 `_on_stage_changed` 如保留，只用于刷新存量 HUD，删除启动夜幕遮罩的代码。

| 发出信号 | 接收处 |
| --- | --- |
| `GameState.map_requested` | `PresentationDirector.queue_map_request` |
| `PresentationDirector.map_mount_allowed` | 根场景 `_load_map_and_spawn` |
| `PresentationDirector.input_lock_changed` | 根场景 `_on_presentation_input_lock_changed` |
| `GameState.stage_changed`、`AIService.turn_resolved`、`AIService.turn_cancelled` | 导演在 `setup()` 内连接 |
| `PixelDialogueUI.lines_finished`、`choice_selected`、`choice_cancelled` | 导演在 `setup()` 内连接 |
| `GameState.state_changed`、`truth_flags_changed` | `DisguisedHUD` 在 `_ready()` 内连接 |
| `PresentationDirector.visual_cue_requested(cue_id: String)` | 可选接现有地图表现路由，按 cue ID 做 `AnimationPlayer`、粒子或镜头动作。此信号不改变游戏状态 |

## 2. 地图挂载确认

保留 `_load_map_and_spawn(map_id, spawn_id, scene_epoch)` 的现有实例化和交互区域扫描。函数第一行校验 `scene_epoch == GameState.scene_epoch`。新地图、出生角色准备完成后，先禁止新角色移动，再应用下列尾部。将旧尾部的开铺剧情和夜幕演出移除。

```gdscript
if is_instance_valid(_active_actor):
	_active_actor.can_move = false

var ack: Dictionary = GameState.acknowledge_map(scene_epoch)
if not bool(ack.get("ok", false)) and not (
	str(ack.get("error_code", "")) == "already_done"
	and GameState.map_ready and GameState.scene_epoch == scene_epoch
):
	return

for npc_id: String in ["barton", "martha", "toby"]:
	var anchor: Node2D = _active_map.get_node_or_null("BarkAnchors/" + npc_id) as Node2D
	if anchor == null:
		anchor = _active_map.get_node_or_null("Interactables/npc_" + npc_id) as Node2D
	if anchor != null:
		_presentation.bind_bark_anchor(npc_id, anchor)

# 更新这一张地图的 BGM／场景音频所有权，沿用既有 AudioManager 编排。
var audio: Node = get_node_or_null("/root/AudioManager")
if audio != null and audio.has_method("set_scene_epoch"):
	audio.call("set_scene_epoch", scene_epoch)

_presentation.map_mount_ack(scene_epoch)
```

街道上已有巴顿和托比锚点。玛莎的街道冒泡需由合流方提供可见 NPC 对应的 `BarkAnchors/martha`，或向 `bind_bark_anchor("martha", npc_node)` 传入当天真实站位。没有实景锚点时导演跳过该条，不生成悬空泡泡。调查 ID 支持新表 ID 和现有武器铺的四个旧 ID，继续由 `InteractableZone` 提供位置、范围和高亮。

转换顺序为 `map_requested` → 遮罩完全覆盖 → `map_mount_allowed` → 根场景挂载并确认当前代次 → `map_mount_ack` → 淡入。正常推进时，倒流段在换图前已推到白色遮罩。只有地图确认成功才触发目的地淡入与 CG。

## 3. 输入和时钟

在 `_unhandled_input()` 中，保留原有暂停分支并优先处理 Esc。随后在旧模态判断和世界交互前插入以下拦截。允许新 UI 的鼠标按钮继续使用 Godot GUI 的 `pressed` 信号。

```gdscript
if _presentation.is_input_locked():
	_presentation.handle_input(event)
	get_viewport().set_input_as_handled()
	return
```

在 `_handle_interact_input()` 拿到有效高亮 `target` 后，首个分发点调用导演。留在原分发表的项目包括锻台、小怪、采集、精英入口和非演出交互。售剑、关店、借剑、托比、玛莎、炉边与物件调查由导演接管。原来负责同一动作的代码分支和回调应从主流程移除。

```gdscript
if _presentation.try_interact(target.interact_id):
	return true
```

用下列块替换 `_process` 中移动、状态推进和镜头更新主体。已有的过场之外 HUD、时钟和音频更新可保留。若根场景收到焦点通知或暂停按键，在设置 `_is_window_focused`／`_is_paused` 后立即调用 `_presentation.set_suspended(_is_paused or not _is_window_focused)`，以覆盖同一帧的点击。菜单暂停层放在 `layer > 50`。

```gdscript
func _process(delta: float) -> void:
	var suspended: bool = _is_paused or not _is_window_focused
	_presentation.set_suspended(suspended)
	var presentation_delta: float = 0.0 if suspended else delta / maxf(Engine.time_scale, 0.01)
	var external_modal: bool = _forge_minigame != null and bool(_forge_minigame.call("is_open"))
	var stage_roam: bool = _is_free_roam_stage(GameState.stage_id)
	var can_move: bool = (
		not suspended and not external_modal and stage_roam
		and GameState.map_ready and not GameState.is_closing_shop
		and GameState.forge_state.is_empty() and not _presentation.is_input_locked()
	)
	# 先推进导演，给临界帧的撞击、白幕和挂载留下确定的执行顺序。
	_presentation.tick(presentation_delta, can_move, _active_actor)
	can_move = can_move and not _presentation.is_input_locked()
	if is_instance_valid(_active_actor):
		_active_actor.can_move = can_move
	var gameplay_delta: float = presentation_delta if GameState.map_ready else 0.0
	GameState.advance_gameplay(gameplay_delta, can_move)
	_presentation_hud.set_curtain_active(GameState.stage_id == "noah_awakening")
	_presentation_hud.tick(presentation_delta)
	_update_pixel_camera()
```

`GameState.advance_gameplay()` 内部已有 `LoopManager.complete_rewind(scene_epoch)`，因此根场景只保留上面的单次推进。全段锁输入时 `can_move` 为 `false`，仍须推进精英、倒流、初遇、关店和休息的阶段时钟。不要用旧的“任一模态打开就冻结状态机”逻辑替换这段。初遇图淡入、转场低语、2.0 秒计时、内联对白均完成后导演才发 `finish_meeting`。

## 4. 冲击与现有音频

现有 `actor_controller.gd` 已经在命中路径调用 CameraShake 与 HitstopManager。合流先沿用该路径。如果之后将冲击集中到根场景，则在已提交 `hit_basic` 后调用 `_presentation.notify_combat_impact("light", 50.0)`，同时取消角色控制器中的重复调用。精英致死由导演调用一次 `shake_heavy()`，保持已有阶段时钟。首次死亡的剧中 SFX 由导演按表触发 `AudioManager.play_sfx(cue_id)`。BGM 的压低、淡出和恢复由现有根音频路由按阶段完成，缺失 cue 和映射别名由音频单例处理。

## 5. 工程画布与合流验收

这四个节点依据 480×270 逻辑画布摆放，合流前按 `POLISH_SPEC.md` 将项目 viewport 设为 480×270，缩放模式 `viewport`、`keep`、`integer`。同时核对旧 HUD、打铁界面与相机位置在新画布中。测试 960×540 和 1280×720。

- 给挂载增加 300 ms 延迟。确认遮罩持续覆盖，错代 ack 不改变状态，输入只在过场结束后恢复。
- 从首轮倒流走到第二轮长凳休息，核对周目只推进一次、玛莎只提交一次、休息只清零一次。逐帧确认白闪、像素 CG 和字幕的层级。
- 将一张立绘及 `pixel_cg_01` 临时移出测试副本，核对带角色色块、姓名的占位，以及 480×270 CG 构图。连续调查同一物件，确认本周目当前角色只播一次。三个街道角色相邻站立时，任一时刻只有一条冒泡。

### 当前音频合流项

Godot 4.8 联测在 `AudioManager.gd` 的 `_disconnect_voice_finished()` 报错。`voice.player.finished.get_connections()` 返回普通 `Array`，直接赋给 `Array[Dictionary]` 会中止断连，随后的槽位复用可能重复连接 `finished`。由音频侧将接收类型改为 `Array`，遍历时再检查元素的 `Dictionary` 类型，再复测声音结束与槽位回收。
