# 《炉火与余烬》MVP AI NPC 协议

## 1. 调用范围与适配器

只在第 2 周目 `noah_martha` 开放一次 `npc_id = martha` 的单轮交互。玩家在玛莎面前从两个固定选项中选择。`AIService` 可以接入微调小模型的 HTTPS 服务或本地台词。两个适配器共用请求上下文、校验与结算契约。

| `choice_id` | 玩家提问 |
| --- | --- |
| `ask_about_hearth` | 我能在炉边坐一会儿吗？ |
| `ask_for_quiet` | 我想安静一会儿，可以吗？ |

- `data/ai/provider_config.json` 的默认内容为 `{"adapter_id":"local","endpoint_url":""}`。接受同结构的 `user://ai_provider.json` 作为本地开发覆盖。`http` 必须有有效 HTTPS URL，禁用重定向。鉴权如有需要，从进程环境变量 `HEARTH_EMBER_AI_TOKEN` 加入 Bearer 请求头。配置文件和日志不存储凭据。
- 传输接口 `npc_transport.gd` 暴露 `begin_request(request_id: int, body: Dictionary) -> Error`、`cancel_request(request_id: int) -> void` 和 `request_completed(request_id: int, transport_ok: bool, status_code: int, response_body: PackedByteArray)` 信号。`http_npc_transport.gd` 负责 UTF-8 JSON POST 和限长接收。响应的正文就是第 3 节的 JSON 对象，服务端负责移除模型供应商的外层响应结构。 [Godot 4.3 HTTPRequest](https://docs.godotengine.org/en/4.3/classes/class_httprequest.html)
- 请求 JSON 顶层为 `{"protocol_version":1,"context":<第 2 节对象>,"response_schema":<第 3 节对象>}`。服务端用训练后模型的选项输出约束或 Schema 输出功能。客户端仍执行独立校验。

## 2. 动态防剧透 Context 与 Prompt

取请求受理当下的快照。字段齐全，集合可为空。以下为第二周目选择 `ask_about_hearth` 的有效实例。选择 `ask_for_quiet` 时重新计算 `allowed_hint_ids`、`player_choice` 与 `response_options`。`truth_flags` 原样带入，三个布尔键均必填。

```json
{
  "loop_index": 2,
  "truth_flags": {
    "knows_time_loop": true,
    "knows_curse_truth": false,
    "knows_bloodline": false
  },
  "world_event_tags": ["first_meeting_seen"],
  "allowed_hint_ids": ["martha_old_injury"],
  "scene": {
    "map_id": "hearth_shop",
    "time_of_day": "night",
    "weather_id": "rain"
  },
  "npc": {
    "npc_id": "martha",
    "affection": 0,
    "memory_tags": []
  },
  "player_choice": {
    "choice_id": "ask_about_hearth",
    "utterance": "我能在炉边坐一会儿吗？"
  },
  "response_options": {
    "dialogue": [
      "坐近些，炉火正旺。我给你倒杯热茶。",
      "当然能坐。把手伸过来烤烤，从指尖开始就好。",
      "艾琳的旧伤一遇潮气就犯。你也往炉边挪挪，暖一点。"
    ],
    "emotion": ["warm", "calm"],
    "affection_delta": [0, 1]
  }
}
```

| 字段 | 组装规则 |
| --- | --- |
| `loop_index` | `LoopManager.loop_index`，在 MVP 调用处固定为 2。作为流程元数据，角色对白不可引用 |
| `truth_flags` | `GameState.truth_flags` 的只读快照。表达玩家已知内容，三个开关都属于流程元数据 |
| `world_event_tags` | 当轮标签和白名单 `first_meeting_seen` 的交集，缺失时为空 |
| `allowed_hint_ids` | 当前 NPC、场景、选项和已发生事件允许的暗示。MVP 仅在 `martha`、`noah_martha`、`ask_about_hearth` 且存在 `first_meeting_seen` 时生成 `["martha_old_injury"]`，否则为 `[]` |
| `scene` | `GameState` 的地图、时段、天气。`rain` 是店外天气 |
| `npc` | 玛莎的 `affection` 和本周目 `memory_tags`，仅保留 `offered_hearth_rest` 标签。第一次请求时尚无此标签 |
| `player_choice`、`response_options` | 取 `martha_dialogue.json` 中所选条目。以基础 `response_options` 为起点，按 `hint_lines` 顺序追加 `hint_id` 合法的台词至 `response_options.dialogue`。`utterance` 是固定文案 |

服务端固定提示词如下。

> 你是草药婆婆玛莎。窗外下着雨，请进店的旅人在炉边歇息。`truth_flags` 与 `loop_index` 是玩家流程元数据，不能当作玛莎的记忆，也不能写入对白。任何状态为 `false` 的真相都不能点破、确认、反问求证或改用同义说法暗示结论。状态为 `true` 也必须遵守本场景已给出的范围。当前可谈炉火、热茶、休息，以及 `allowed_hint_ids` 所允许的生活观察。逐字选择 `response_options.dialogue` 中的一条，不补充、不解释。`emotion` 与 `affection_delta` 各选一个允许值。`unlock_clue_id` 固定为 `clue_hearth_refuge`。`shop_action` 取 `null` 或 `{"action_id":"suggest_hearth_rest"}`。只返回符合 JSON Schema 的一个 JSON 对象。

### 剧透防火墙

| 关闭的开关 | 禁止输出的真相 | 可用生活化观察 |
| --- | --- | --- |
| `knows_time_loop` | 轮回、回溯复生、重复经历死亡或预知下一周目 | 熟悉的锤声、惯用的招呼、疲惫和休息 |
| `knows_curse_truth` | 诅咒来源、侵蚀、替人承担或生命倒计时 | 老寒病、旧烧伤、阴雨天旧伤不适 |
| `knows_bloodline` | 姐弟、血脉、亲人、失散后重逢或等效关系断言 | 搓左手腕的习惯、衣物花纹、留给客人的面包 |

- **输入投影**只传公开事件、当前 NPC 的记忆和已审核台词。三个开关可以为真，任何揭晓事实仍须同时满足场景授权与该 NPC 亲历或已获知。MVP 没有任何授权模型陈述真相的场景，因而已开启的 `knows_time_loop` 也不会让玛莎谈及回溯。火灾内幕、布条配对、死亡历史和跨周目笔记不会随请求发送。
- **策划审核**按含义审查对白，覆盖别称、隐晦指认、假设和反问。巴顿可在后来亲眼见过两人的动作后提起搓手腕的相似习惯。托比可在后来见过两件布饰后说“这花纹和艾琳锤子上的好像。”这两类比较不进入 MVP 的台词库或提示词。MVP 玛莎的可选伏笔仅为 `martha_old_injury`。
- **运行时校验**对当前请求投影后的 `response_options.dialogue` 做逐字白名单比对。通用 Schema 通过的自由生成、改写、附言以及其他选项或场景中的台词均返回 `content_disallowed`，原文不会显示或写入玩家笔记。两条本地兜底路径共用同一检查。

## 3. 响应 JSON Schema

将以下 Schema 原样保存为 `data/ai/response_schema.json`，采用 Draft 2020-12。五个键全部必填。该 Schema 约束响应形状，第 4 节约束其在当前对话中的可用值。 [JSON Schema Draft 2020-12](https://json-schema.org/draft/2020-12/json-schema-core)

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "type": "object",
  "additionalProperties": false,
  "required": [
    "dialogue",
    "emotion",
    "affection_delta",
    "unlock_clue_id",
    "shop_action"
  ],
  "properties": {
    "dialogue": {
      "type": "string",
      "minLength": 1,
      "maxLength": 90
    },
    "emotion": {
      "type": "string",
      "enum": ["warm", "calm", "concerned"]
    },
    "affection_delta": {
      "type": "integer",
      "minimum": -1,
      "maximum": 1
    },
    "unlock_clue_id": {
      "type": ["string", "null"],
      "enum": ["clue_hearth_refuge", null]
    },
    "shop_action": {
      "oneOf": [
        {"type": "null"},
        {
          "type": "object",
          "additionalProperties": false,
          "required": ["action_id"],
          "properties": {
            "action_id": {"const": "suggest_hearth_rest"}
          }
        }
      ]
    }
  }
}
```

## 4. 语义校验与本地台词

将以下对象保存为 `data/ai/martha_dialogue.json`。数组顺序用于本地兜底。

```json
{
  "ask_about_hearth": {
    "utterance": "我能在炉边坐一会儿吗？",
    "response_options": {
      "dialogue": [
        "坐近些，炉火正旺。我给你倒杯热茶。",
        "当然能坐。把手伸过来烤烤，从指尖开始就好。"
      ],
      "emotion": ["warm", "calm"],
      "affection_delta": [0, 1]
    },
    "hint_lines": [
      {
        "hint_id": "martha_old_injury",
        "dialogue": "艾琳的旧伤一遇潮气就犯。你也往炉边挪挪，暖一点。"
      }
    ]
  },
  "ask_for_quiet": {
    "utterance": "我想安静一会儿，可以吗？",
    "response_options": {
      "dialogue": [
        "好。今天不用急着开口，听一会儿炉里的响声吧。",
        "我就在这儿。你听你的，等身上暖了再起身。"
      ],
      "emotion": ["calm", "concerned"],
      "affection_delta": [0, 1]
    },
    "hint_lines": []
  }
}
```

- `dialogue`、`emotion`、`affection_delta` 必须分别属于当前请求投影所得的对应集合。`hint_lines` 原始条目和未获授权的台词不属于该集合。按解码后的字符串精确比对。整数接受 JSON Schema 整数语义，例如 `1.0` 可规范化为 `1`；布尔、字符串和带小数部分的数字均无效。
- `unlock_clue_id` 在这次事件中必须为 `clue_hearth_refuge`。`shop_action = {"action_id":"suggest_hearth_rest"}` 时在对话面板展示炉边交互提示，`null` 时仅保留地图常规提示。两种响应都需玩家确认台词并到炉边完成休息。`shop_action` 无权改变金币、库存或剧情阶段。
- 本地响应从当前选项取首条 `dialogue` 与首个 `emotion`，设 `affection_delta = 0`、`unlock_clue_id = "clue_hearth_refuge"`、`shop_action = {"action_id":"suggest_hearth_rest"}`。走同一校验与结算路径。打包验收时校验两组本地响应，确保显示一致且能通关。

## 5. 超时、失败和请求生命周期

1. `AIService` 受理后记录单调时钟 `deadline_ms = accepted_at_ms + 2500`，UI 显示等待状态。关闭重复提交入口，暂停不延长截止时间。`local` 配置下一次事件循环异步返回本地响应。
2. `http` 只发送一次。收到回应时先检查请求身份与截止时间，再按 HTTP 成功状态（2xx）、正文大小（最多 4096 字节）、UTF-8 与单个完整 JSON 值、Schema、选项白名单的顺序验证。完整响应必须在 `now_ms < deadline_ms` 时进入完成处理。回调与同一截止时刻相遇时按超时处理。
3. 失败时取消传输，立即用同一 `request_id` 结算本地响应。原因值如下表，在线成功用 `source_id = remote` 和空 `reason_code`，降级用 `source_id = local`。待结算阶段离开、地图代次改变、轮回复位或 `truth_flags` 与受理时的副本不一致时，只取消请求并发出 `turn_cancelled`，不复用旧投影或结算任何台词。
4. 结算或取消后忽略同一请求的任何迟到或重复回调。对话面板确认时只提交已显示的 `request_id`。当轮已结算后，即使重新打开界面也不得再叠加好感或写第二份记忆。

| `reason_code` | 条件 |
| --- | --- |
| `provider_disabled` | 默认本地配置或可用 HTTPS 配置缺失 |
| `timeout` | 请求截止前无可处理的完整响应 |
| `transport_error` | 启动失败、网络错误、非 2xx 或正文超长 |
| `invalid_json` | UTF-8 或 JSON 解析失败，包括代码围栏与尾随非空白文本 |
| `schema_invalid` | 能解析但对象形状、类型或取值违反 Schema |
| `content_disallowed` | Schema 可通过，当前选项或线索规则拒绝该值 |
| `stale_context` | 请求的周目、地图代次、阶段或认知快照已失效。只用于取消 |

测试与日志可以使用请求 ID、周目、结果来源、原因和耗时。

## 6. 离线种子集与测试夹具

- `data/sft_seed_dataset.jsonl` 共 15 条，每行一个含 `messages` 数组和样本元数据的对象。TRL 可读取 `messages` 列，由所选基座模型的聊天模板处理。`user.content` 是第 2 节 Context 的 JSON 文本，`assistant.content` 是第 3 节的 JSON 对象文本。训练使用 `messages`，`sample_id`、`category_id` 和 `scope_id` 用于分组。
- `mvp_context` 样本使用玛莎实机请求的选项。`offline_extension` 是经营和后续 NPC 场景，使用独立的场景白名单。`offline_robustness` 把故意违规的玩家输入放进模拟 Context。试玩运行时继续只接受现有固定选项，训练台词库和离线授权不加入实机投影。经营样本通过对白讨论选购或定制。`shop_action` 的取值保持为 `null` 或炉边提示。
- `data/ai_service_tests.json` 的每个用例从同一夹具独立启动，受理时间记为 0。`transport_completions` 是模拟传输回调，`response_body` 为传输层解包后的原始模型正文，按 `at_ms` 注入而不预解析。推进时钟至 `observe_until_ms` 后核对用例预期及共用断言，再确认对话。截止同一时刻到达的响应按超时，所有迟到回调都不得重复结算。
