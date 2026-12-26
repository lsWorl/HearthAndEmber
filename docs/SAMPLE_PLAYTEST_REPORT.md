# 试玩迭代摘要

会话 3 次，达到试玩结尾 2 次（66.7%），正常写入结束记录 3 次。
结束会话的有效试玩时长中位数 596.5 秒。跳过不可读或版本不符的行 0 条。

## 剧情停留

停留使用游戏聚焦且未暂停的时钟，包含该阶段内的演出和地图等待。中途退出的阶段单列。

| 周目 | Beat | Stage | 完整段 | 中途退出 | 预算 s | P50 s | P95 s | P50−预算 s |
| ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | loop_1_shop_open | erin_forge | 3 | 0 | 120.00 | 92.00 | 99.36 | -28.00 |
| 1 | loop_1_barton_loan | noah_barton | 3 | 0 | 50.00 | 41.00 | 44.28 | -9.00 |
| 1 | loop_1_close_shop | erin_close | 3 | 0 | 30.00 | 22.00 | 23.76 | -8.00 |
| 1 | loop_1_sell_sword | erin_sell | 3 | 0 | 45.00 | 34.00 | 36.72 | -11.00 |
| 1 | loop_1_first_death_rewind | noah_awakening | 2 | 0 | 15.00 | 1.44 | 1.62 | -13.56 |
| 1 | loop_1_elite_encounter | noah_elite | 2 | 0 | 15.00 | 1.25 | 1.30 | -13.75 |
| 1 | loop_1_forest_patrol | noah_patrol | 2 | 1 | 130.00 | 109.44 | 123.12 | -20.56 |
| 2 | loop_2_shop_open | erin_forge | 2 | 0 | 100.00 | 71.04 | 79.92 | -28.96 |
| 2 | loop_2_barton_mark | noah_barton | 2 | 0 | 45.00 | 34.56 | 38.88 | -10.44 |
| 2 | loop_2_toby_invite | noah_toby | 2 | 0 | 35.00 | 26.88 | 30.24 | -8.12 |
| 2 | loop_2_martha_turn | noah_martha | 2 | 0 | 45.00 | 37.44 | 42.12 | -7.56 |
| 2 | loop_2_hearth_rest | noah_hearth | 2 | 0 | 40.00 | 24.96 | 28.08 | -15.04 |
| 2 | loop_2_mvp_complete | mvp_complete | 2 | 0 | 10.00 | 8.16 | 9.18 | -1.84 |
| 2 | loop_2_close_shop | erin_close | 2 | 0 | 25.00 | 17.28 | 19.44 | -7.72 |
| 2 | loop_2_sell_sword | erin_sell | 2 | 0 | 35.00 | 24.96 | 28.08 | -10.04 |
| 2 | loop_2_martha_reply | noah_ai_line | 2 | 0 | 25.00 | 15.36 | 17.28 | -9.64 |
| 2 | loop_2_first_meeting | noah_meeting | 2 | 0 | 55.00 | 42.24 | 47.52 | -12.76 |

## 锻造与战斗

| 指标 | 观测值 |
| --- | ---: |
| 锻造会话 | 5 |
| 有逐锤数据的会话 | 5 |
| 精准／普通／失误 | 8 / 5 / 2 |
| `forced_mana` 锻造耗时 P50 / P95 | 3.65 / 3.65 s |
| `normal` 锻造耗时 P50 / P95 | 3.65 / 3.65 s |
| 挥剑／翻滚／受击（含致死） | 12 / 6 / 5 |
| 死亡数／距开局 P50 / P95 | 2 ／ 292.08 / 328.44 s |

挥剑、翻滚、逐锤分类依赖动作提交接线。未接线时相应计数为未观测。精准表示已计分的敲击距离判定中心 ≤80 ms，普通表示判定窗内的其余计分敲击。

## 武器铺调查

| 物件 | 视角 | 到达可调查阶段会话 | 调查会话 | 触发率 |
| --- | --- | ---: | ---: | ---: |
| inspect_blue_check_hammer | erin | 3 | 1 | 33.3% |
| inspect_blue_check_hammer | noah | 2 | 1 | 50.0% |
| inspect_counter_bread | erin | 3 | 2 | 66.7% |
| inspect_counter_bread | noah | 2 | 1 | 50.0% |
| inspect_hearth_fire | erin | 3 | 2 | 66.7% |
| inspect_hearth_fire | noah | 2 | 1 | 50.0% |
| inspect_old_smith_photo | erin | 3 | 1 | 33.3% |
| inspect_old_smith_photo | noah | 2 | 1 | 50.0% |

分母为每视角到达对应铺内阶段的独立会话。分子需要物件调查提交接线。同一会话复查只计一次。

## 玛莎 AI 回合

| 选择 | 次数 | 占比 | 远端 | 本地兜底 | 取消／未结束 | P50 ms | P95 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| ask_about_hearth | 1 | 50.0% | 1 | 0 | 0 | 312.40 | 312.40 |
| ask_for_quiet | 1 | 50.0% | 0 | 1 | 0 | 14.20 | 14.20 |

终止原因统计（`provider_disabled` 为离线模式的本地应答）。

- `provider_disabled` 1
