# 《炉火与余烬》Antigravity 实现里程碑

按顺序交付以下 7 个里程碑。各项验收关注本项新增行为，允许在测试中构造阶段与数据。最终集成验收从正式主场景按正常键位完整游玩。契约冲突先记录并对齐文档。

UI 伪装切换验收集中在 M2（侵蚀条两态）、M4（首次倒流的实机切换）和 M7（完整流程与跨界面回归）。M1 验证冷启动默认状态，M3 和 M5 验证切换前后的可见内容，M6 验证 AI 剧透防火墙。

## M1 · 工程与灰盒

**输入文件**

- `docs/GDD_MVP.md`
- `docs/ARCHITECTURE_CONTRACT.md`

**输出文件**

- `project.godot`、`scenes/mvp_root.tscn`、`scripts/mvp_root.gd`
- `autoload/{world_memory,loop_manager,game_state,ai_service}.gd`
- `scenes/maps/{hearth_shop,town_street,graywood}.tscn`
- `scenes/actors/{erin,noah}.tscn`、`scripts/actor_controller.gd`
- `data/mvp_content.json`、`scenes/ui/mvp_hud.tscn`

**验收标准**

- 用 Godot 4.3 打开项目，从主场景启动，默认进入第 1 周目 `erin_forge`，艾琳出现在 `erin_at_counter`。四个 Autoload 名称和顺序符合架构契约。
- 480×270 逻辑画面与 `Nearest` 生效。检查 1×、2× 缩放以及非 16:9 窗口。验证 WASD、方向键、斜向归一化、墙体碰撞、24 像素交互范围和 Esc 暂停。
- 三张地图可分别加载，出生点 ID 完整。根场景重复换图时只有一张活动地图，新图确认前动作拒绝，旧代次输入不写入状态。
- 新局两个单例读取的三个 `truth_flags` 均为 `false`。展示查询仅提供 `Day 1`、艾琳的“炉火疲惫”和经营资源，隐藏周目计数、死亡次数和记忆评分。公开档案分别使用“武器铺老板艾琳”“流浪冒险者诺亚”。

## M2 · 艾琳锻造与交易

**输入文件**

- `docs/GDD_MVP.md`、`docs/ARCHITECTURE_CONTRACT.md`
- M1 的根场景、`autoload/game_state.gd`、`data/mvp_content.json`

**输出文件**

- `scenes/ui/forge_panel.tscn`、`scripts/forge_panel.gd`
- 更新 `autoload/game_state.gd`、`autoload/world_memory.gd`、`scenes/maps/hearth_shop.tscn`、`scenes/ui/mvp_hud.tscn`、`data/mvp_content.json`

**验收标准**

- 普通锻造全失手仍生成品质 0 的剑，矿石 3→1，销售后金币 10→22。三次全中时品质 3，销售后金币 10→28。窗口起点可得分，终点和同窗第二次按键不重复计分。暂停后判定窗口保持。
- 强行魔力锻造在完成时只增加 8 点侵蚀，锻造 0 命中时品质 1。销售只可执行一次，剑从 `shop` 转给 `barton`。
- 关店后日数 1→2，保留艾琳 HUD 0.75 秒有效时间。检查暖色“炉火疲惫”的 `curse_erosion_floor` 由 12 升至 15，普通锻造路径显示值 15，强行锻造路径显示值 23。随后输入归属切至诺亚，街道出生点正确。重复关店不再升底线。
- 固定同一数值和底线，用测试夹具将 `knows_curse_truth` 从 `false` 切为 `true`。确认标签从“炉火疲惫”改为“余烬侵蚀”，样式从暖色体力条切至余烬条。数值、底线和库存保持原值。正常试玩路径中该开关始终为 `false`。

## M3 · 诺亚借剑、采集与战斗

**输入文件**

- `docs/GDD_MVP.md`、`docs/ARCHITECTURE_CONTRACT.md`
- M2 的订单与交付状态，M1 的街道、森林和角色控制器
- `data/forest_events.json` 的入林独白和敌人配置

**输出文件**

- `scenes/actors/{basic_enemy,elite_enemy}.tscn`、`scripts/combat_controller.gd`
- 更新 `autoload/game_state.gd`、`autoload/world_memory.gd`、`scenes/maps/{town_street,graywood}.tscn`、`scripts/actor_controller.gd`、`data/mvp_content.json`

**验收标准**

- 第一轮巴顿只借出当轮卖出的剑，普通笔记出现 `note_barton_loan`。借剑对话中无艾琳、锻印识别或轮回信息。借剑前不能进入森林，借剑后可往返街道与森林。
- 小怪中三次有效攻击死亡。闪避期间不受小怪伤害，承伤间隔、普攻和闪避冷却符合 GDD。教程小怪最多将生命扣到 1。击败小怪和收齐素材后才开放精英入口。
- 各采集点只产出一次，矿石得到 2、草药得到 1，换图后击杀与采集不恢复。孤立有效时间满 20 秒增加 1 倦怠，暂停、对话和街道非雨夜段不计。
- 倦怠增加时 HUD 仍显示“疲惫”，日期仅为 `Day X`，笔记页保留普通借剑内容且隐藏记忆评分、周目与记录来源周目。

## M4 · 首次战死和轮回

**输入文件**

- `docs/GDD_MVP.md`、`docs/ARCHITECTURE_CONTRACT.md`
- M3 的战斗、精英区与周目内状态
- `data/forest_events.json` 的倒流碎片与清晨切镜

**输出文件**

- `scenes/ui/story_overlay.tscn`、`scripts/story_overlay.gd`
- 更新 `autoload/{game_state,loop_manager,world_memory}.gd`、`scripts/mvp_root.gd`、`data/mvp_content.json`

**验收标准**

- 精英入场 1.20 秒有效时间后制造唯一一次死亡。生命为 0，`death_count = 1`，倦怠在原值上增加 30 并封顶，`loop_count = 1` 且玩家不可见。`noah_awakening` 倒流演出期间 `knows_time_loop = false`，无 Game Over 或确认控件，连按不会改变提交时点。
- 1.50 秒有效倒流演出结束后自动回 `Day 1`，`loop_count = 2`，`knows_time_loop` 同事务变为 `true`。两个单例各发一次对应的认知变化信号。地图就绪后显示 `Day 1` 和 `周目 2`，返回诺亚视角时疲惫条已改为“时间剥离感”，笔记评分可见。
- 按复位矩阵核对倦怠保留、侵蚀与底线回 12、`note_barton_loan` 保留、`clue_first_rewind` 来源为 1、记忆评分为 1。另外两个开关仍为 `false`，旧地图输入和旧计时器无效。

## M5 · 雨夜事件、初遇与炉火

**输入文件**

- `docs/GDD_MVP.md`、`docs/ARCHITECTURE_CONTRACT.md`
- M2 的锻造流程和 M4 的轮回复位、演出层

**输出文件**

- `scenes/ui/hearth_rest_panel.tscn`
- 更新 `scenes/maps/{hearth_shop,town_street}.tscn`、`scenes/ui/story_overlay.tscn`、`scripts/story_overlay.gd`、`scripts/mvp_root.gd`、`data/mvp_content.json`
- 更新 `autoload/{game_state,world_memory}.gd`

**验收标准**

- 第二轮重放清晨的相同委托。关店后 `night`、`rain` 生效，巴顿重复借剑措辞，诺亚出现既视感反应。巴顿认出锻印才开放托比互动，记忆评分由 1 到 2。托比只送诺亚进店一次。
- 进店触发初遇分镜和固定台词。最早在 2.00 秒后确认进入 `noah_martha`。首轮店门依旧关闭，诺亚与艾琳在初遇时仍视彼此为陌生人。检查布条、泪痣、瞳色、搓手腕、走调哼唱及多留的面包只作为日常细节呈现，档案、笔记、字幕和镜头没有明确比对或关系指认。
- 从构造的 `noah_hearth` 分别试三项休息。各自用 3 秒有效时间清零倦怠与余数，记录 `hearth_rest_completed`，进入 `mvp_complete`。暂停期间无恢复，结尾显示“时间剥离感 0”且未开启其余两个真相开关。

## M6 · AI 契约与离线兜底

**输入文件**

- `docs/AI_NPC_PROTOCOL.md`、`docs/ARCHITECTURE_CONTRACT.md`
- M5 的 `noah_martha`、`noah_hearth` 与对话触发点
- `data/sft_seed_dataset.jsonl`、`data/ai_service_tests.json`

**输出文件**

- `data/ai/{provider_config,response_schema,martha_dialogue}.json`
- `scripts/ai/{npc_transport,http_npc_transport,response_validator}.gd`
- `scenes/ui/npc_dialogue.tscn`、`scripts/npc_dialogue.gd`
- 更新 `autoload/{ai_service,game_state,world_memory}.gd`、`scripts/mvp_root.gd`

**验收标准**

- 用测试传输提交有效响应，核对上下文携带三个开关，实机值为 `true / false / false`（轮回、诅咒、血缘），且无身世、诅咒或死亡历史正文。好感按响应值写入一次，评分 2→3。两种 `shop_action` 的提示差异符合协议，金币和素材保持原值。
- 提交结构合法的剧透台词、同义改写、对白附言和另一选项中的旧伤台词。逐项确认其走 `content_disallowed`，玩家只看到本地安全台词。`ask_about_hearth` 且见过初遇时允许逐字返回旧伤伏笔。即使 `knows_time_loop = true`，玛莎仍不能点破轮回。模拟等候期间认知变化，确认取消旧请求且不结算。
- 默认本地、网络错误、超时、畸形 JSON、Schema 违例及语义不允许的台词均能显示对应本地台词并到达 `noah_hearth`。在测试时钟的 2499 毫秒处理有效响应为在线成功，2500 毫秒为超时。测试失效地图代次、并发双击和迟到回调均无重复结算。
- 无模型服务和凭据时也能从初遇走到结束。全程只受理一次玛莎对话，线上和离线的剧情进度和线索一致。

## M7 · 双周目集成与试玩验收

**输入文件**

- 此 `docs/ANTIGRAVITY_TASKS.md` 与其余三份策划契约
- M1–M6 的可运行工程

**输出文件**

- `tests/mvp_checks.gd`
- `assets/{pixel,portraits,cg,audio}/` 中实际被场景引用的资源
- 更新 `project.godot`、`data/mvp_content.json` 和集成中需要修复的现有场景、脚本

**验收标准**

- 从正式主场景仅用操作表中的键位完成两次锻造和销售、一次森林采集与战斗、首次自动倒流、第二轮认印与雨夜进店、初遇 CG、一次玛莎对话和一次炉火休息。结束时 `loop_index = 2`、`loop_count = 2`、`death_count = 1`、`loop_memory_score = 3`、`loop_fatigue = 0`，仅 `knows_time_loop` 为真。
- 从冷启动分别在完全离线和测试传输模拟在线通过两次完整流程。自动检查覆盖舞台顺序、数值、复位、AI 降级、不可跳阶段和重复提交。引擎运行无脚本错误，HUD 和对话不裁切必要文本。
- 检查像素画面的 `Nearest`、精细像素立绘、精细像素雨夜初遇插画 `pixel_cg_01` 与三种休息演出。逐段核对 HUD、档案、笔记、加载与结尾界面、字幕和 NPC 台词。首次倒流前只见日数和日常术语，切回清晨后按同一映射显示周目，回到诺亚视角后显示“时间剥离感”。跑完整个试玩，玩家只能从各自场景的细节自然推测两人的羁绊。
- 以 15 分钟为目标，记录至少三位首次试玩者的通关时长，去除暂停时间。中位数 12–17 分钟。超出范围时以步行距离、文案节奏和交互引导调整节奏。
