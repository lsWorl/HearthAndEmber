# 《炉火与余烬》MVP 完整演出脚本

## 开场到结束

目标时长约 15 分钟。时间码是首次试玩的节奏预算，步行、锻造、战斗及阅读按玩家操作推进。场内时间、动作和写入以既有状态机为准。全片用同一个锤声节奏串起开铺、黑暗、清晨和结尾。第一次给的是声音，最后给的是落座后的呼吸。

艾琳与诺亚在第一次日程各自行动。艾琳交货给巴顿，诺亚在街上从巴顿处免费借剑，再自行进林。第二次日程才进店。所有对白以角色当时所见和所感为限，两位主角的公开身份为武器铺老板艾琳和流浪冒险者诺亚。立绘和 `pixel_cg_01` 使用精细像素画。

下方所有台词是可直接呈现的文本。感官碎片由画面和环境音承担，可配短字幕。物件调查和街头冒泡随自由行动出现，跳过也可通关。

### 01 · 00:00–02:10 · 清晨开铺

**触发**　首次店铺地图确认后。接单台词结束，走到锻台互动。 `erin_forge`

**镜头**　镜头从炉口退向柜台。巴顿把手套往柜台一搁，先说订单。随后跟艾琳去锻台，锤把从镜头边缘过去，她紧张时搓一下左手腕。

**音效**　`gloves_on_wood`、`morning_hammer_rhythm`、`erin_off_key_hum`。

**转场**

- `boot_to_shop`。淡出 0.00 秒、保留 0.35 秒、淡入 0.55 秒。目的地图确认前维持遮罩。先黑屏。炉口从画面左下透亮，镜头退到柜台，艾琳拨开窗板。 音效 `hearth_crackle`、`shutter_slide`（0.35 秒）。
  - 艾琳 `elina_tired`「先把炉子拨亮。」

**逐句对白**

- 巴顿 `barton_neutral`「老样子，剑柄留你的印。」
- 艾琳 `elina_tired`「好。握柄照旧，我多绕一匝布。」
- 艾琳 `elina_tired`「炉火正好。先把这把剑打好。」

**状态**　接单和开工可操作。三次打铁判定完成后产出 `hearth_sword`，进入 `erin_sell`。

### 02 · 02:10–02:55 · 交剑收款

**触发**　锻造完成后，在柜台向巴顿交剑。 `erin_sell`

**镜头**　镜头压到柜台高度。艾琳把剑放平，用布压好握柄，巴顿试着掂一下，铜钱随后落在同一处桌面。

**音效**　`sword_on_counter`、`coins_on_wood`。

**逐句对白**

- 艾琳 `elina_warm`「新柄磨过了。你掂掂。」
- 巴顿 `barton_neutral`「稳。零钱搁这儿了。」

**状态**　台词确认后 `sell_sword`。按品质收款，剑由 `shop` 转给 `barton`，记录 `sword_sold_to_barton`，进入 `erin_close`。

### 03 · 02:55–03:25 · 傍晚落闩

**触发**　收款后到门闩互动。 `erin_close`

**镜头**　艾琳看一眼多留的面包，把门拉严。手离开门闩时在暖色疲惫条底线上停一拍。镜头接到诺亚街口的脚步。

**音效**　`wood_latch`。

**转场**

- `close_dusk_to_street`。淡出 0.45 秒、保留 0.30 秒、淡入 0.40 秒。目的地图确认前维持遮罩。落闩后先留半拍给艾琳，看见疲惫条底线上抬。画面压暗，店外同一扇门从诺亚身后进画。 音效 `wood_latch`、`hearth_muffles`（0.25 秒）、`boots_on_stone`（0.75 秒）。
  - 艾琳 `elina_tired`「闩扣好了。炉里还暖着。」
  - 诺亚 `noah_guarded`「天快暗了。巴顿说在街口等我。」

**状态**　`close_shop` 先提交 `Day 2` 与疲惫条底线。有效时间满 0.75 秒自动切到 `noah_barton`，加载街道。

### 04 · 03:25–04:45 · 街口借剑

**触发**　诺亚在街上走近巴顿，按互动。 `noah_barton`

**镜头**　巴顿从长凳上取下裹柄铁剑。借剑前诺亚瞥见店铺已经关门，接过剑后视线转向森林路标。

**音效**　`town_dusk_room_tone`、`cloth_grip_rustle`。

**逐句对白**

- 诺亚 `noah_guarded`「灰雾森林，从那边进去？」
- 巴顿 `barton_neutral`「顺着木桩走。拿着吧，回来再还。」
- 诺亚 `noah_guarded`「好。趁天还亮，我去看一眼。」

**状态**　确认后 `talk_barton` 免费借剑，剑从 `barton` 转给 `noah`。记录 `sword_loaned_to_noah` 和 `note_barton_loan`，进入 `noah_patrol`。

### 05 · 04:45–08:00 · 过木桩进林

**触发**　沿街走到森林路口，经 `street_to_graywood` 进入。也可经原路回街。 `noah_patrol`

**镜头**　首次从低镜头拍诺亚调握、试挥。随后交还操作权。小怪出现和矿草采集可自由排序，末段视线沿霰雾落到深处斜着的路标。

**音效**　`short_blade_swish`、`ore_chip`、`herb_pull`。

**转场**

- 街道进森林。淡出 0.25 秒、保留 0.10 秒、淡入 0.40 秒。目的地图确认前维持遮罩。木桩在前景合拢成暗边。亮起时沿脚尖抬到雾线，首入沿剑柄试挥，重入只看他收紧握柄。 音效 `stone_to_leaf_steps`、`forest_wind`（0.25 秒）、`short_blade_swish`（0.60 秒）。
  - 诺亚 `noah_guarded`「脚下一软，街上的声音就远了。」
- 森林原路返街。淡出 0.25 秒、保留 0.10 秒、淡入 0.35 秒。目的地图确认前维持遮罩。树干擦过镜头。石板路从雾里显出来，路口的灯重新落在肩上。 音效 `forest_wind_recedes`、`leaf_to_stone_steps`（0.35 秒）。
  - 诺亚 `noah_guarded`「踩上石板，脚底才踏实些。」

**逐句对白**　仅首次进林渐显后播放，返回时只用转场短句。

- 诺亚 `noah_guarded`「这把无名铁剑一抬起来，手指自己就找到了位置。」
- 诺亚 `noah_guarded`「怪了，怎么会这么顺手？」

**状态**　`hit_basic`、`take_basic_hit` 和 `harvest` 正常结算。小怪生命为 0 且收齐 `forest_ore` 和 `forest_herb` 后，互动深处入口提交 `enter_elite`。

### 06 · 08:00–08:30 · 林深处停声

**触发**　接近并操作深处入口。此分钟档包含玩家走到入口的时间。 `noah_elite`

**镜头**　暗角压近，树枝停摆。巨兽影子盖住整条路，镜头贴近诺亚绷住的手。第 1.20 秒冲击落下。

**音效**　`forest_ambience_dips`、`beast_heavy_step`（0.30 秒）、`beast_impact`（1.20 秒）。

**转场**

- `patrol_to_elite`。暗角加深 0.25 秒、松开 0.15 秒，1.20 秒受击。两侧暗角合拢又松开，巨兽的影子留在路中央。第 1.20 秒打中。 音效 `forest_ambience_dips`、`beast_heavy_step`（0.30 秒）、`beast_impact`（1.20 秒）。
  - 诺亚 `noah_guarded`「连叶子都不响了。」

**状态**　`noah_elite` 锁定移动、战斗和离场。1.20 秒结算致死，诺亚生命为 0，死亡次数加一，疲惫加 30 并封顶。记录 `first_death`，转入 `noah_awakening`。

### 07 · 08:30–08:45 · 四拍倒流

**触发**　首次生命归零并进入 `noah_awakening`。时间档预留给整段衔接与读屏。 `noah_awakening`

**镜头**　第一拍黑，第二拍只闻清脆锤响，第三拍见模糊火色，第四拍白闪后落叶倒飞回枝。白帧接清晨。

**音效**　`forest_sound_cuts`、`morning_hammer_rhythm`（0.30 秒）、`reverse_leaf_rustle`（1.10 秒）。

**转场**

- `forest_to_day_one`。黑下去 0.30 秒，纯黑 0.50 秒，随后 0.30 秒的暖光与 0.40 秒的白闪倒流。地图确认后用 0.35 秒显出清晨。按四拍轨放暗、黑、暖光、白闪，落叶逆行。最后一帧白色保持到铺内地图确认，淡入时先见诺亚的手。 音效 `forest_sound_cuts`、`morning_hammer_rhythm`（0.30 秒）、`reverse_leaf_rustle`（1.10 秒）、`dawn_room_tone`（1.50 秒）。

**感官碎片**　画面与声音按有效时间播放，四拍自动结束。

- 0.00–0.30 秒　「眼前沉下去。」
- 0.30–0.80 秒　「叮当，叮当。」
- 0.80–1.10 秒　「指缝闪过一点暖光。」
- 1.10–1.50 秒　「白光一晃，落叶倒飞。」

画面与 HUD 交给这段演出，字幕只出现上述短句。

**状态**　四拍共 1.50 秒。`advance_gameplay` 到点自动调用 `complete_rewind`。提交 `knows_time_loop = true`，保留 `note_barton_loan`，加入 `clue_first_rewind`，进入第二次 `Day 1` 的 `erin_forge`。

### 08 · 08:45–10:25 · 醒来的手与重复的早晨

**触发**　清晨店铺确认后，先播诺亚短切镜，再接艾琳开铺。 `erin_forge`

**镜头**　近看诺亚摊开两只手，从包里抽出半页纸。他捏住纸边。叠化到艾琳柜台同色的包剑布，再抬镜让巴顿说出原话。

**音效**　`dawn_room_tone`、`paper_rustle`、`morning_hammer_rhythm`、`erin_off_key_hum`。

**先播清晨切镜**　铺内地图确认并渐显后，切镜总长 4.50 秒。它是诺亚的独立镜头。艾琳保有操作权，镜头合回柜台后才解锁操作。

- 诺亚 `noah_guarded`「手上一道口子都没有。」（0.00–1.80 秒）
- 诺亚 `noah_guarded`「这半页还在包里。巴顿那句话，是我梦见的？」（1.80–4.50 秒）

**转场**

- `waking_to_forge`。叠化 0.35 秒。残页的浅色叠化成柜台上的包剑布。镜头抬到艾琳。音效 `paper_rustle`、`cloth_on_counter`（0.18 秒）、`door_chime`（0.35 秒）。
  - 诺亚 `noah_guarded`「我昨晚把它放在哪儿来着？」

巴顿的开口接住这个停顿。

**逐句对白**

- 巴顿 `barton_neutral`「老样子，剑柄留你的印。」
- 艾琳 `elina_tired`「好。握柄照旧，我多绕一匝布。」

**状态**　显示 `Day 1` 和 `周目 2`。切镜期间锁输入，由艾琳接回操作。`start_forge` 和 `forge_strike` 完成后转 `erin_sell`。

### 09 · 10:25–11:00 · 交付同一份委托

**触发**　第二次锻造完成后，在柜台交剑。 `erin_sell`

**镜头**　复用上一次柜台构图。巴顿掂剑，手指碰到布结，仍把金币放在原位。窗外屋檐开始滴水。

**音效**　`sword_on_counter`、`coins_on_wood`、`first_eave_drip`。

**逐句对白**

- 艾琳 `elina_warm`「新柄磨过了。你掂掂。」
- 巴顿 `barton_neutral`「稳。零钱搁这儿了。」
- 艾琳 `elina_warm`「外头湿，布先留着。」

**状态**　台词确认后 `sell_sword`。重新结算金币和剑的归属，进入 `erin_close`。

### 10 · 11:00–11:20 · 雨夜落闩

**触发**　第二次交剑后操作门闩。 `erin_close`

**镜头**　复用门闩特写，以第一滴落在窗板上的雨接到湿亮的石板。诺亚隔着雨帘认出街口站位。

**音效**　`wood_latch`、`rain_on_shutter`。

**转场**

- `close_rain_to_street`。淡出 0.45 秒、保留 0.30 秒、淡入 0.40 秒。目的地图确认前维持遮罩。还在同一个门闩上停半拍。屋内先听见第一滴雨，亮起来时雨已经落满街面。 音效 `wood_latch`、`rain_on_shutter`（0.25 秒）、`rain_street`（0.75 秒）。
  - 艾琳 `elina_tired`「第一滴就打在窗板上了。」
  - 诺亚 `noah_guarded`「石板都湿透了。街口那人还站着。」

**状态**　`close_shop` 提交 `Day 2`、`night` 和 `rain`。先留 0.75 秒给艾琳 HUD，再自动进入街道的 `noah_barton`。

### 11 · 11:20–12:15 · 重听借剑话与认印

**触发**　诺亚再次走到巴顿身边互动。 `noah_barton`

**镜头**　先按第一次借剑的机位。诺亚目光落到布结时雨水把布弄松，锻印露出，巴顿把剑柄转向街灯。

**音效**　`wet_cloth_unwrap`、`rain_on_blade`。

**逐句对白**

- 诺亚 `noah_guarded`「灰雾森林，从那边进去？」
- 巴顿 `barton_neutral`「顺着木桩走。拿着吧，回来再还。」
- 诺亚 `noah_guarded`「我怎么等着你说后半句？」
- 巴顿 `barton_neutral`「等等，这道锻印我认得。暖炉武器铺，就在街那头。」

**状态**　台词确认后 `talk_barton` 交割剑，写入 `barton_mark_identified` 和 `clue_barton_mark`，旧借剑笔记按 ID 保留一份。进入 `noah_toby`。

### 12 · 12:15–12:50 · 报童从雨里招手

**触发**　认印后走近报摊的托比互动。 `noah_toby`

**镜头**　托比把报纸拢到怀里，先一步钻到屋檐下，回身推开铺门。镜头跟诺亚跨门槛。

**音效**　`newspaper_fold`、`puddle_steps`。

**逐句对白**

- 托比 `toby_bright`「别站在雨里啦，店里有空位！」
- 诺亚 `noah_guarded`「我就进去把雨躲过去。」

**状态**　确认后 `talk_toby`，记 `invited_noah_inside`，加载 `hearth_shop`，在 `noah_meeting` 播放入门转场。

**转场**

- `rain_door_to_pixel_cg`。淡出 0.25 秒、保留 0.15 秒、淡入 0.55 秒。目的地图确认前维持遮罩。门板挡住冷雨，黑场由门缝的暖色扫开，淡入精细像素插画。画面落在干巾和湿靴上。音效 `door_chime`、`rain_muffles`（0.12 秒）、`hearth_crackle`（0.40 秒）。
  - 诺亚 `noah_guarded`「门一合上，雨声就轻了。」

### 13 · 12:50–13:30 · 雨夜初遇插画

**触发**　铺内 `noah_at_shop_door` 挂载确认并完成入门渐显。 `noah_meeting`

**镜头**　像素插画 `pixel_cg_01`。门外冷蓝，炉边暖金。艾琳递来干巾，让出长凳一角。镜头重心始终放在递出的手和干巾。

**音效**　`wet_boots_on_mat`、`towel_unfold`、`hearth_crackle`。

**逐句对白**

- 艾琳 `elina_warm`「先坐，靴子放近一点，烤得干。」
- 诺亚 `noah_soft`「谢谢。我站会儿就好。」
- 艾琳 `elina_warm`「那也把手擦一擦，别一直攥着。」

**状态**　地图确认后至少 2 秒，且渐显与对白走完，才接受 `finish_meeting`。写 `first_meeting_seen`，转 `noah_martha`。

**转场**

- `pixel_cg_to_shop`。叠化 0.35 秒。用插画炉光叠化回同位置的像素场景。玛莎把杯子搁到靠边的一处空位。音效 `cup_on_wood`、`hearth_crackle`（0.20 秒）。
  - 诺亚 `noah_soft`「我先去炉边，把手烤暖。」

### 14 · 13:30–13:55 · 玛莎与炉边空位

**触发**　回到可走动的铺内，主动找炉边的玛莎互动。 `noah_martha`

**镜头**　从长凳空着的一端取景。玛莎稍挪茶杯，给诺亚留出站的位置。选项显示后只提交一次请求。

**音效**　`cup_on_wood`、`hearth_crackle`。

**选项与逐句对白**　每次只展示所选路径的一条响应。远端从协议的允许台词中选择，本地使用各组选项第一句。表情取当次响应的 `emotion`。

- 诺亚 `noah_soft`「我能在炉边坐一会儿吗？」
  - 玛莎「坐近些，炉火正旺。我给你倒杯热茶。」（本地答复）
  - 玛莎「当然能坐。把手伸过来烤烤，从指尖开始就好。」
  - 玛莎「艾琳的旧伤一遇潮气就犯。你也往炉边挪挪，暖一点。」（获准的旧伤观察）
- 诺亚 `noah_soft`「我想安静一会儿，可以吗？」
  - 玛莎「好。今天不用急着开口，听一会儿炉里的响声吧。」（本地答复）
  - 玛莎「我就在这儿。你听你的，等身上暖了再起身。」

玛莎的表情对应 `warm → martha_warm`、`calm → martha_calm`、`concerned → martha_concerned`。

**状态**　`AIService.request_turn` 只接两个固定选项。经远端校验或本地兜底后进入 `noah_ai_line`，记 `martha_turn_resolved` 和 `clue_hearth_refuge`。

### 15 · 13:55–14:10 · 确认炉边邀请

**触发**　玛莎的答复已经结算并展示。 `noah_ai_line`

**镜头**　保留玛莎原来的像素立绘表情，再切诺亚放松后的表情。杯沿热气留在两人中间。

**音效**　`tea_steam_room_tone`。

**逐句对白**　先播已结算响应，再播诺亚这一句。

- 诺亚 `noah_soft`「好，我把剑放下。」

**状态**　答复看完后用已结算的 `request_id` 执行 `confirm_ai_line`，转入 `noah_hearth`。走到长凳前仍可调查。

### 16 · 14:10–14:50 · 放下握剑的手

**触发**　诺亚主动走到炉边长凳，确认任一休息选项。 `noah_hearth`

**镜头**　把长凳、剑和双手留在同一画面。接入所选的 3 秒分支。暖色在第三秒从指尖漫到衣袖。

**音效**　`sword_leans_on_bench`、`hearth_crackle`。

**休息分支**　每个选项只播一条，均在第 3 秒结算。

- 烤火。画面 `noah_opens_palms_to_fire`，音效 `hearth_crackle_near`。
  - 诺亚 `noah_soft`「炉火烤得手心发痒。我终于能把手松开了。」
- 喝茶。画面 `noah_cups_hot_tea`，音效 `tea_pour`。
  - 诺亚 `noah_soft`「杯沿有点烫。刚好，手终于有知觉了。」
- 听打铁声。画面 `noah_listens_with_open_hands`，音效 `morning_hammer_rhythm`。
  - 诺亚 `noah_soft`「这回听得清楚。我不用急着起来。」

**状态**　`start_hearth_rest` 启动 3 秒有效时间。完成后清零疲惫与孤立余数，写 `hearth_rest_completed`，进入 `mvp_complete`。

### 17 · 14:50–15:00 · 炉火留到最后

**触发**　任一休息分支完成。 `mvp_complete`

**镜头**　诺亚的手摊在膝上，剑靠着凳脚。艾琳的锤声慢下来，最后停一拍。镜头拉远到窗框，渐暗停在铺名。

**音效**　`hearth_crackle_tail`。

**逐句对白**

- 诺亚 `noah_soft`「火还旺着。那我再坐一会儿。」

**转场**

- `hearth_to_end`。台词读完后暖光停留 0.85 秒，再用 0.65 秒过渡到结束卡。炉前双手缓缓摊开。镜头从长凳拉远，留黑场中的最后一点炉光，再显结束卡。音效 `hearth_crackle_tail`、`rain_on_glass_fades`（0.85 秒）。

**结束卡**　「炉火与余烬」「试玩结束」。

**状态**　停止玩法输入。经既有 HUD 投影显示 `Day 2`、`周目 2` 和 `时间剥离感 0`，再显示结束卡。

## 自由调查

武器铺内使用普通互动键。艾琳经营时可以查看。诺亚须在雨夜初遇完成后才能查看同一件物品。每件物品每周目、每视角播放一次，镜头只取被调查的物品和当前视角。调查区域与交易、锻造和长凳分别设置。调查只产生表现，关店、演出、对话或休息开始时暂停接收调查。

### 柜角的凉面包

`inspect_counter_bread`。柜台右端，调查区独立于交货点。

- 艾琳 `elina_warm`「还剩一块。我挪到里边去，省得沾上铁屑。」　镜头 `erin_moves_spare_bread`。
- 诺亚 `noah_soft`「我差点伸手去拿。真奇怪，我明明是头一回来。」　镜头 `noah_stops_before_touching_bread`。

### 炉火

`inspect_hearth_fire`。炉口侧边，调查区独立于长凳休息点。

- 艾琳 `elina_tired`「拨开灰，让里头那点红透口气。」　镜头 `erin_stirs_coals`。
- 诺亚 `noah_soft`「火一噼啪，我才发现自己一直咬着牙。」　镜头 `noah_unclenches_jaw`。

### 旧铁匠照片

`inspect_old_smith_photo`。靠柜台的墙面，取景仅含旧铁匠和锻台。

- 艾琳 `elina_warm`「拍这张的时候，师傅非要把锤子擦干净，结果自己一脸煤灰。」　镜头 `erin_wipes_frame_corner`。
- 诺亚 `noah_guarded`「照片里那个人抡锤前也垫着脚。难怪我从门外看错了影子。」　镜头 `noah_watches_smith_silhouette`。

### 缠蓝格布的铁锤

`inspect_blue_check_hammer`。锻台侧架，镜头只拍架上的铁锤。

- 艾琳 `elina_tired`「握柄又松了。把蓝格布拽紧些，还能用很久。」　镜头 `erin_tightens_hammer_wrap`。
- 诺亚 `noah_guarded`「这布磨得发毛。就看着它，我的左手腕怎么先发痒了？」　镜头 `noah_rubs_left_wrist`。

## 街道冒泡

诺亚走过相应位置且处于自由行动时，36 像素内触发。每句显示 1.60 秒，每周目至多一次。全街同时只显示一条，条与条间隔至少 2.50 秒。多个候选同时满足时先取最近者，再按 `bark_id` 字典序取首个。主线互动优先，冒泡退场且不推进状态。

| NPC | 晴天傍晚 | 雨夜 |
| --- | --- | --- |
| 巴顿 | 石板路边「灯熄前回来。」 | 街灯下「剑鞘别进水。」 |
| 玛莎 | 街口屋檐下「药草该收了。」 | 铺门斜对面的檐下「地滑，慢点。」 |
| 托比 | 报摊旁「末张晚报！」 | 报摊至铺门的屋檐下「报纸要湿啦！」 |

## 交接

- `story_beats_v2.json` 延用旧表的 `beat_id`、关卡阶段、行动、地图出生点和对话引用。将既有 `story_beats` 的资源路径指向新文件。演出有 `lines` 时优先读取内联行，旧 `dialogue_refs` 作为兼容索引。玛莎的 `fallback_dialogue_refs` 和 `AIService` 返回验证仍走原入口。
- 换图遮罩最迟在 `map_requested` 当帧盖住画面。遮罩保持到当前 `scene_epoch` 执行 `acknowledge_map`，再淡入。淡入与过场独白读完后才开放玩法输入。独白可跨渐变显示，按每句至少 2 秒的阅读时长承接，阶段计时照常提交。暂停与失焦冻结演出有效时间。精英 1.20 秒和倒流 1.50 秒直接跟随现有状态计时，使用各自定时轨。
- 两次关店在交付后启动。0.75 秒表现保留期与现有切视角计时对齐。初遇的 2 秒从新图确认起算，渐显及三句对白全部完成后才开放最终确认。结尾的休息效果由既有 3 秒事务原子提交。
- 现有森林数据继续提供敌人与遭遇参数。新表替换入林、倒流和清晨三条演出轨，根场景按 `event_id` 与周目去重。白闪保持到新图确认，清晨切镜接在淡入之后。三种休息选项共享一份玩法结算。
- `inspectables` 和 `ambient_barks` 为可选表现。按新 ID 绑定场景物件、街道站位和音效 cue。立绘 ID 沿用现有映射，新增音效 cue 作为接入标识。
