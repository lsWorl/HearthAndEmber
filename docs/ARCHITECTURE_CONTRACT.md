# 《炉火与余烬》MVP 架构契约

## 1. 工程目录

Godot 4.3 为兼容下限。`project.godot` 位于仓库根目录，主场景为 `res://scenes/mvp_root.tscn`。根场景常驻，负责地图挂载、输入路由、界面和演出。地图场景只承载局部移动、碰撞、交互与表现。Godot Autoload 注册顺序为 `WorldMemory`、`LoopManager`、`GameState`、`AIService`，以根场景调用 `start_new_game()` 启动试玩。 [Godot 4.3 Autoload](https://docs.godotengine.org/en/4.3/tutorials/scripting/singletons_autoload.html)

```text
project.godot
docs/
  GDD_MVP.md
  ARCHITECTURE_CONTRACT.md
  AI_NPC_PROTOCOL.md
  ANTIGRAVITY_TASKS.md
autoload/
  world_memory.gd
  loop_manager.gd
  game_state.gd
  ai_service.gd
data/
  mvp_content.json
  weapons.json
  npcs.json
  story_beats.json
  forest_events.json
  sft_seed_dataset.jsonl
  ai_service_tests.json
  ai/
    provider_config.json
    response_schema.json
    martha_dialogue.json
scenes/
  mvp_root.tscn
  maps/
    hearth_shop.tscn
    town_street.tscn
    graywood.tscn
  actors/
    erin.tscn
    noah.tscn
    basic_enemy.tscn
    elite_enemy.tscn
  ui/
    mvp_hud.tscn
    forge_panel.tscn
    story_overlay.tscn
    npc_dialogue.tscn
    hearth_rest_panel.tscn
scripts/
  mvp_root.gd
  actor_controller.gd
  combat_controller.gd
  forge_panel.gd
  story_overlay.gd
  npc_dialogue.gd
  ai/
    npc_transport.gd
    http_npc_transport.gd
    response_validator.gd
assets/
  pixel/
  portraits/
  cg/
  audio/
tests/
  mvp_checks.gd
```

## 2. 接口约定

- Autoload 名采用上文指定的名称。字段、方法、信号和业务 ID 使用英文 `snake_case`。下表是类型签名，`Variant` 可为 JSON `null`。结构化数据用 `Dictionary`，ID 列表用 `Array[String]`。属性均对外只读，集合读取返回深拷贝。
- 写操作返回 `{ "ok": bool, "error_code": String }`。成功时 `error_code = ""`。失败代码只用 `invalid_action`、`invalid_payload`、`invalid_stage`、`invalid_target`、`stale_scene`、`busy`、`already_done`、`insufficient_materials`。无效操作无副作用。重复采集、重复命中同一打铁窗口或重复确认已完成的同一事务均无二次结算。动作进行中重复调用 AI 请求的规则见第 4 节。
- 每个事务先验证，再写入全部关联单例，最后发信号。`revision` 从 0 开始，每次可观察的状态提交加 1，纯计时余数更新不触发 `state_changed`。信号订阅者的后续写操作安排到下一帧。跨单例写入只有第 4 节指定的协作路径。
- 地图挂载使用 `scene_epoch`。首次入场为 1，此后每次重载或换图加 1，包括轮回。根场景收到 `map_requested` 后卸载旧地图，加载新地图、放置角色并应用快照，再调用 `acknowledge_map`。确认前玩法拒绝写操作，上一张图传入的 `expected_scene_epoch` 永远返回 `stale_scene`。
- `mvp_content.json` 保存地图出生点、交互 ID 与笔记文案。`weapons.json` 提供物品目录和无名铁剑的订单、锻造与交割数据。`npcs.json` 提供公开档案、台词及线索规则。`story_beats.json` 按现有阶段和动作 ID 组织演出。这些数据引用已有的玩法事务，世界事件、状态与认知开关仍由本契约指定的单例提交。AI 专用配置以及玛莎的请求投影以 AI 契约为准。地图仅从数据和快照重建表现。
- `forest_events.json` 提供灰雾森林的敌人配置，以及 `story_beat_id` 对应的具体演出。根场景按 `event_id` 和周目去重，地图挂载确认后才触发入林独白及清晨切镜。匹配森林事件时使用该事件的演出轨。`story_beats.json` 仍提供原阶段和动作顺序。`sft_seed_dataset.jsonl` 和 `ai_service_tests.json` 供离线训练和测试读取。

## 3. 全局单例

### 3.1 `GameState`

负责世界阶段、主角归属、游戏数值、订单、素材、森林状态和有效时间。

| 类型 | 签名 |
| --- | --- |
| 属性 | `revision: int`, `stage_id: String`, `protagonist_id: String`, `map_id: String`, `spawn_id: String`, `scene_epoch: int`, `map_ready: bool` |
| 属性 | `day_index: int`, `time_of_day: String`, `weather_id: String`, `curse_erosion: int`, `curse_erosion_floor: int`, `forced_forge_count: int`, `loop_fatigue: int`, `isolation_remainder_sec: float` |
| 属性 | `truth_flags: Dictionary`, `loop_count: int` |
| 属性 | `shop_gold: int`, `shop_materials: Dictionary`, `noah_materials: Dictionary`, `sword_owner_id: String`, `sword_quality: int`, `noah_hp: int`, `basic_enemy_hp: int`, `harvested_ids: Array[String]` |
| 属性 | `forge_state: Dictionary`, `rest_choice_id: String`, `story_elapsed_sec: float`, `last_ai_turn: Dictionary` |
| 信号 | `state_changed(revision: int)` |
| 信号 | `stage_changed(previous_stage_id: String, stage_id: String)` |
| 信号 | `truth_flags_changed(truth_flags: Dictionary)` |
| 信号 | `map_requested(map_id: String, spawn_id: String, scene_epoch: int)` |
| 方法 | `start_new_game() -> Dictionary` |
| 方法 | `get_snapshot() -> Dictionary` |
| 方法 | `get_display_metric_label(metric_id: String) -> String` |
| 方法 | `get_display_metrics() -> Dictionary` |
| 方法 | `get_visible_notebook_entries() -> Array[Dictionary]` |
| 方法 | `acknowledge_map(expected_scene_epoch: int) -> Dictionary` |
| 方法 | `dispatch_action(action_id: String, payload: Dictionary, expected_scene_epoch: int) -> Dictionary` |
| 方法 | `advance_gameplay(delta_seconds: float, can_move: bool) -> void` |

- `start_new_game()` 每次启动根场景后只接受一次。启动前 `stage_id = ""`，`map_ready = false`，其余读数以启动后快照为准。`get_snapshot()` 返回上述属性。未开工时 `forge_state = {}`，开工后含 `forge_mode: String`、`elapsed_sec: float`、`hit_window_ids: Array[int]`（1–3）。锻造完成后清空该对象。`rest_choice_id` 未选时为空。`last_ai_turn` 未结算时为 `{}`，结算后含 `request_id: int`、`npc_id: String`、`choice_id: String`、`source_id: String`、`response: Dictionary`。
- `protagonist_id` 取 `erin` 或 `noah`。`time_of_day` 取 `morning`、`dusk`、`night`。经营开场为 `morning`，第一轮关店提交后为 `dusk`、`clear`，第二轮关店提交后为 `night`、`rain`。雨夜入店后镇上天气值仍为 `rain`。`sword_owner_id` 取 `none`、`shop`、`barton`、`noah`，未锻造时 `sword_quality = -1`。`harvested_ids` 的取值为 `forest_ore`、`forest_herb`。
- `acknowledge_map` 仅确认当前代次。`advance_gameplay` 由根场景每帧调用一次，只接收有限且非负的有效游戏时间。失焦、暂停和未就绪地图传入 0。`can_move` 只在玩家可自由移动时为真。它控制孤立累计。锻造、剧情演出和休息各按阶段及启动状态计时。`story_elapsed_sec` 在关店提交、进入 `noah_awakening` 或 `noah_meeting` 时置 0，地图就绪后累计。关店满 0.75 秒与倒流满 1.50 秒自动提交后续动作。初遇封顶于 2.00 秒，并开放确认。

#### UI 展示查询

- `get_display_metrics()` 返回以 `metric_id` 为键的深拷贝。每项含 `label: String`、`value: Variant`、`style_id: String`。侵蚀条额外含 `floor_value: int`，普通素材项的 `value` 为素材字典，其余为整数。地图尚未就绪或处于 `noah_awakening` 时返回 `{}`。`get_display_metric_label()` 取同一投影里的 `label`，隐藏或未知项返回空字符串。HUD、结算页和可访问性描述都读取同一投影。

| `metric_id` | 可见条件 | `label` 与 `style_id` |
| --- | --- | --- |
| `day_index` | 所有视角 | `Day`、`plain`，渲染 `Day X` |
| `curse_erosion` | 艾琳 | `knows_curse_truth = false` 时“炉火疲惫”、`warm_stamina`。为真时“余烬侵蚀”、`ember_erosion`。两种样式都以 0–100 绘制数值及 `floor_value = curse_erosion_floor` |
| `loop_fatigue` | 诺亚 | `knows_time_loop = false` 时“疲惫”、`plain`。为真时“时间剥离感”、`plain` |
| `loop_count` | `knows_time_loop = true` | “周目”、`plain`，渲染 `周目 N`，与艾琳的角色所知无关 |
| `loop_memory_score` | 诺亚且 `knows_time_loop = true` | “记忆”、`plain` |
| `shop_gold`、`shop_materials` | 艾琳 | “金币”“素材”、`plain` |
| `noah_materials` | 诺亚 | “随身素材”、`plain` |

- `get_visible_notebook_entries()` 在地图就绪且诺亚视角返回按获取顺序排列的 `{ "entry_id": String, "text": String }`，倒流演出期间返回 `[]`。`note_barton_loan` 从首次获得起可见。其余 MVP 线索在 `knows_time_loop = true` 时按已获得记录展示。`entry_id` 用于程序定位，笔记正文用 `mvp_content.json` 的发布文案。HUD、档案、笔记与结算不得从内部快照回退渲染隐藏数值、获取周目或原始 ID。
- 发布档案独立于内部角色资料。`knows_bloodline = false` 时，公开角色名为“武器铺老板艾琳”“流浪冒险者诺亚”，禁止关系标签、私人线索配对和剧透性文案。MVP 不加载后期揭晓文案作为默认、调试回退或占位内容。
- 立绘和剧情插画采用精细像素风。固定台词行的 `portrait_id` 从 `story_beats.json` 的 `portrait_ids` 取值。玛莎运行时 `emotion` 由界面映射到 `martha_warm`、`martha_calm` 或 `martha_concerned`，AI 响应结构保持不变。`pixel_cg_01` 指向雨夜初遇插画。

### 3.2 `LoopManager`

负责周目编号、已死亡次数和待轮回标志。

| 类型 | 签名 |
| --- | --- |
| 属性 | `loop_index: int`, `loop_count: int`, `death_count: int`, `rewind_pending: bool`, `truth_flags: Dictionary` |
| 信号 | `death_recorded(loop_index: int, death_count: int)` |
| 信号 | `loop_reset(previous_loop_index: int, loop_index: int)` |
| 信号 | `truth_flags_changed(truth_flags: Dictionary)` |
| 方法 | `complete_rewind(expected_scene_epoch: int) -> Dictionary` |

`loop_count = loop_index`，从 1 开始。`complete_rewind` 由 `GameState.advance_gameplay()` 自动调用，仅在地图就绪、`stage_id = noah_awakening`、`story_elapsed_sec >= 1.50`、`rewind_pending = true`、`loop_index = 1`、地图代次相符时成功。此方法不接 UI 输入。后续重复调用不得再推进周目。

#### 跨周目认知状态 `truth_flags`

`LoopManager` 持有唯一可写状态。`GameState.truth_flags` 只读转发深拷贝，`GameState.loop_count` 同样转发。三个键固定，类型均为 `bool`。新局全为 `false`，存活于同一运行的全部周目，解锁后单向保持 `true`。

| 字段 | 唯一解锁条件 | MVP 终值 |
| --- | --- | --- |
| `knows_time_loop` | 第一次战死后的 `complete_rewind` 提交。死亡命中和倒流演出期间仍为 `false` | `true` |
| `knows_curse_truth` | 后期亲历艾琳秘密揭晓演出且对应发现事务提交 | `false` |
| `knows_bloodline` | 后期多次轮回后，两份旧布条证物和往事线索齐全，且关系揭晓事务提交 | `false` |

当前切片只实现首次回溯的写入路径。后期两个条件为剧情接入边界，当前无公开 setter 或玩家动作可写。两个单例各自只在字段实际改变时发出一次 `truth_flags_changed`，载荷是提交后的完整副本。界面订阅 `GameState`，需要生命周期事件的系统订阅 `LoopManager`。`truth_flags` 不表示 NPC 的个人认知。

### 3.3 `WorldMemory`

维护当轮世界事件、NPC 的当轮记忆与好感，以及诺亚的跨周目线索。诺亚记忆的数据读取接口供 UI 和规则层使用。模型输入有独立白名单。

| 类型 | 签名 |
| --- | --- |
| 属性 | `world_event_tags: Array[String]`, `clues_by_id: Dictionary`, `npc_memory_by_id: Dictionary`, `loop_memory_score: int` |
| 信号 | `world_event_added(event_tag: String, loop_index: int)` |
| 信号 | `clue_unlocked(clue_id: String, first_seen_loop_index: int)` |
| 信号 | `npc_memory_changed(npc_id: String, affection: int)` |
| 方法 | `has_world_event(event_tag: String) -> bool` |
| 方法 | `has_clue(clue_id: String) -> bool` |
| 方法 | `get_npc_memory(npc_id: String) -> Dictionary` |

- 线索及普通笔记都存入 `clues_by_id`，以各自的 ID 为键，项为 `{ "first_seen_loop_index": int }`。`note_barton_loan` 使用对应的 `clue_unlocked` 通知，按 GDD 的评分集合排除普通笔记。玩家可见记录通过 `GameState` 投影。NPC 项是 `{ "affection": int, "memory_tags": Array[String] }`，键为 `barton`、`martha`、`toby`。初始好感均为 0，初始标签均为空。未知 NPC 查询返回 `{}`。
- 世界事件与 NPC 标签按写入顺序保存，每个 ID 在其所属集合内只写入一次。NPC 白名单为巴顿 `loaned_sword`、`recognized_sword_mark`，托比 `invited_noah_inside`，玛莎 `offered_hearth_rest`。

### 3.4 `AIService`

负责请求快照、适配器、验证、超时与本地降级。统一传输接口见 [AI_NPC_PROTOCOL.md](AI_NPC_PROTOCOL.md)。

| 类型 | 签名 |
| --- | --- |
| 属性 | `protocol_version: int`, `adapter_id: String`, `timeout_ms: int`, `active_request_id: int` |
| 信号 | `turn_requested(request_id: int, npc_id: String, choice_id: String)` |
| 信号 | `turn_resolved(request_id: int, npc_id: String, response: Dictionary, source_id: String, reason_code: String)` |
| 信号 | `turn_cancelled(request_id: int, reason_code: String)` |
| 方法 | `request_turn(npc_id: String, choice_id: String, expected_scene_epoch: int) -> Dictionary` |

`protocol_version = 1`、`timeout_ms = 2500`。`adapter_id` 为 `local` 或 `http`。成功受理的返回对象另含 `request_id: int`。`active_request_id = 0` 表示空闲。请求 ID 自 1 单调递增，轮回不复位。终态信号延迟到调用返回后发送。`turn_resolved` 表示 `last_ai_turn` 已提交，台词界面可同时通过快照恢复。

## 4. 动作与跨单例提交

`dispatch_action` 只接受下表动作。空载荷用 `{}`。有目标的动作由根场景的交互控制器检查距离、可见性和当前地图。普攻和碰撞由战斗控制器检查范围、冷却和闪避，再上报有效命中。单例仍检查地图、阶段与一次性守卫。

| `action_id` | `payload` | 阶段和提交结果 |
| --- | --- | --- |
| `start_forge` | `forge_mode: String` | `erin_forge` 且锻台可达、未开工、矿石足够。记录 `normal` 或 `forced_mana` 并开始计时 |
| `forge_strike` | 空 | `erin_forge` 且已开工。按 GDD 判定此窗是否命中。到 3.65 秒由 `advance_gameplay` 结算耗料、品质和侵蚀，转 `erin_sell` |
| `sell_sword` | 空 | `erin_sell` 且柜台可达、剑属于 `shop`。收钱、剑转 `barton`、记录 `sword_sold_to_barton`，转 `erin_close` |
| `close_shop` | 空 | `erin_close`、`day_index = 1` 且门闩可达。推进日期、更新侵蚀、底线和天气，锁定玩法并保留艾琳 HUD。`advance_gameplay` 满 0.75 秒后自动切换诺亚，转 `noah_barton` 并加载街道 |
| `talk_barton` | 空 | `noah_barton` 且巴顿可达、剑属于 `barton`。固定台词确认后借剑，记录 `sword_loaned_to_noah`、巴顿记忆 `loaned_sword`，按 ID 首次写入 `note_barton_loan`。第 1 轮转 `noah_patrol`。第 2 轮先触发既视感台词，还记录 `barton_mark_identified`、`clue_barton_mark` 和巴顿记忆 `recognized_sword_mark`，转 `noah_toby` |
| `use_exit` | `exit_id: String` | `noah_patrol`。`street_to_graywood` 从街道进森林。`graywood_to_street` 从森林回街道 |
| `hit_basic` | 空 | `noah_patrol` 且当前在森林、小怪存活，按有效普攻扣小怪生命 |
| `take_basic_hit` | 空 | 同上，按有效小怪攻击扣诺亚生命 |
| `harvest` | `node_id: String` | `noah_patrol` 且当前在森林，节点为 `forest_ore` 或 `forest_herb`，且尚未采集。记 ID 和素材 |
| `enter_elite` | 空 | `noah_patrol` 且当前在森林，小怪生命为 0，两节点均已采集，精英入口可达。转 `noah_elite`，启动 1.20 秒演出计时 |
| `talk_toby` | 空 | `noah_toby` 且托比可达。固定台词确认后记托比标签 `invited_noah_inside`，转 `noah_meeting`，将诺亚放在店门内 |
| `finish_meeting` | 空 | `noah_meeting` 且 `story_elapsed_sec >= 2.00`。记 `first_meeting_seen` 并转 `noah_martha` |
| `confirm_ai_line` | `request_id: int` | `noah_ai_line` 且与已结算 ID 一致。转 `noah_hearth` |
| `start_hearth_rest` | `rest_choice_id: String` | `noah_hearth` 且炉边可达、休息未启动。选项见 GDD。满 3 秒由 `advance_gameplay` 清零倦怠与余数，记录 `hearth_rest_completed`，转 `mvp_complete` |

地图请求与出生点如下。出生点节点名和 `spawn_id` 一致。

| 触发 | `map_id` | `spawn_id` |
| --- | --- | --- |
| 开局、轮回复位 | `hearth_shop` | `erin_at_counter` |
| 艾琳关店 | `town_street` | `noah_at_square` |
| `street_to_graywood` | `graywood` | `noah_at_forest_gate` |
| `graywood_to_street` | `town_street` | `noah_at_street_gate` |
| 托比入店事件 | `hearth_shop` | `noah_at_shop_door` |

- **死亡与倒流**。`noah_elite` 计时达标时把诺亚生命置 0、增加倦怠和死亡次数、设 `rewind_pending = true`、记录 `first_death`，转 `noah_awakening`。只提交一次。前端只播放倒流，隐藏玩法 HUD，不显示 Game Over 或确认控件。满 1.50 秒后 `advance_gameplay` 调用 `complete_rewind`。它在同一事务中记录 `clue_first_rewind`（来源周目 1）、推进周目、置 `knows_time_loop = true`、清 `rewind_pending`、复位当轮世界并请求加载艾琳店铺。新图确认后显示 `Day 1` 和 `周目 2`，在艾琳可操作前播放一次诺亚清晨惊醒的独立镜头，再接原清晨委托台词。切镜由根场景表现层播放，`protagonist_id` 保持 `erin`，期间锁定玩法输入。
- **AI 开始**。根场景在 `noah_martha` 的交互距离内打开两个选项，由 `AIService.request_turn()` 校验 NPC、选项、阶段、地图代次和就绪状态。活动请求同 NPC 同选项时返回原 ID，其他并发请求返回 `busy`。已提交的对话在本周目拒绝重复受理。
- **AI 结算**。`AIService` 以 `(loop_index, scene_epoch, request_id)` 绑定请求，核对请求时的 `truth_flags` 副本和 `noah_martha` 阶段，再按对白白名单验证。一次原子提交写入 `last_ai_turn`、`martha_turn_resolved`、`clue_hearth_refuge`，新增玛莎标签 `offered_hearth_rest`，并计算 `affection = clamp(affection + affection_delta, -100, 100)`，再转 `noah_ai_line`。过期请求取消并丢弃结果。`shop_action` 不调用经营动作。
- **信号顺序**。提交后先发 `WorldMemory` 对应新增信号，再发 `LoopManager` 的死亡或轮回信号。认知变化时依次发 `LoopManager.truth_flags_changed` 与 `GameState.truth_flags_changed`。随后发 `GameState.stage_changed`（发生变化时）和 `state_changed`，最后发 `map_requested` 或 `AIService.turn_resolved`。地图挂载确认另提交 `map_ready = true`。输出信号中的集合也使用副本。

## 5. 轮回复位矩阵

| 数据 | 首次轮回提交后的值 |
| --- | --- |
| 路线与环境 | `erin_forge`、`erin`、`hearth_shop`、`erin_at_counter`、`morning`、`clear`、`day_index = 1`。角色位置随出生点复位 |
| 艾琳 | `curse_erosion = 12`、`curse_erosion_floor = 12`、`forced_forge_count = 0`、`shop_gold = 10`、`shop_materials = {"iron_ore": 3}` |
| 武器与地图状态 | `sword_owner_id = none`、`sword_quality = -1`、`noah_materials = {"iron_ore": 0, "mist_herb": 0}`、两者生命回 30、`harvested_ids = []` |
| 局部状态 | 锻造、休息、剧情计时与战斗冷却归零，`isolation_remainder_sec = 0`，`last_ai_turn = {}`，活动请求清空。`map_ready = false`，等待新地图确认 |
| 当轮记忆 | `world_event_tags = []`。巴顿、玛莎、托比各自的好感回 0，标签清空 |
| 跨轮回 | `loop_index` 与其别名 `loop_count` 从 1 到 2。`death_count` 保留 1，`rewind_pending = false`。`loop_fatigue` 保留。`clues_by_id` 保留 `note_barton_loan` 并新增 `clue_first_rewind`，评分为 1。认知保留并解锁 `knows_time_loop`，另两个开关仍为 `false` |
| 运行时编号 | `revision`、`scene_epoch`、请求 ID 序列继续递增 |

试玩状态只保存在当前游戏进程。重新启动试玩时从新局开始。
