#!/usr/bin/env python3
"""Summarize anonymous Godot playtest JSONL sessions into an iteration report."""

from __future__ import annotations

import argparse
import json
import math
import sys
from collections import Counter, defaultdict
from pathlib import Path
from statistics import median
from typing import Any


def input_paths(arguments: list[Path]) -> list[Path]:
    return sorted({candidate.resolve() for path in arguments for candidate in (path.glob("*.jsonl") if path.is_dir() else [path])})


def finite(value: Any) -> float | None:
    if type(value) not in (int, float) or not math.isfinite(value) or value < 0:
        return None
    return float(value)


def percentile(values: list[float], fraction: float) -> float | None:
    return sorted(values)[max(0, math.ceil(len(values) * fraction) - 1)] if values else None


def format_number(value: float | None, places: int = 2) -> str:
    return f"{value:.{places}f}" if value is not None else "—"


def percentage(count: int, total: int) -> str:
    return f"{count / total:.1%}" if total else "—"


def cell(value: Any) -> str:
    return str(value).replace("|", "\\|").replace("\n", " ")


def load_sessions(paths: list[Path]) -> tuple[dict[str, list[dict[str, Any]]], int]:
    sessions: dict[str, list[dict[str, Any]]] = defaultdict(list)
    seen: set[tuple[str, int | str]] = set()
    bad = 0
    for path in paths:
        with path.open(encoding="utf-8-sig") as source:
            for line in source:
                if not line.strip():
                    continue
                try:
                    event = json.loads(line)
                    if (not isinstance(event, dict) or event.get("schema_version") != 1
                            or not isinstance(event.get("session_id"), str) or not isinstance(event.get("event_id"), str)
                            or finite(event.get("elapsed_sec")) is None):
                        raise ValueError("unsupported record")
                except (ValueError, RecursionError):
                    bad += 1
                    continue
                session_id = event["session_id"]
                sequence = event.get("event_sequence")
                identity = (session_id, sequence if type(sequence) is int else line.strip())
                if identity not in seen:
                    seen.add(identity)
                    sessions[session_id].append(event)
    for events in sessions.values():
        events.sort(key=lambda event: (event["elapsed_sec"], event["event_sequence"] if type(event.get("event_sequence")) is int else 0))
    return dict(sessions), bad


def report(sessions: dict[str, list[dict[str, Any]]], skipped: int) -> str:
    completed = 0
    closed = 0
    playtime: list[float] = []
    stages: dict[tuple[int, str, str], list[tuple[float, float | None]]] = defaultdict(list)
    abandoned: Counter = Counter()
    forge_counts: Counter = Counter()
    forge_modes: dict[str, list[float]] = defaultdict(list)
    forge_sessions = 0
    observed_forge_sessions = 0
    combat: Counter = Counter()
    deaths: list[float] = []
    inspect_targets: dict[tuple[str, str], set[str]] = defaultdict(set)
    inspect_seen: dict[tuple[str, str], set[str]] = defaultdict(set)
    choices: Counter = Counter()
    choice_done: dict[str, list[tuple[str, str, float | None]]] = defaultdict(list)
    unfinished_ai: Counter = Counter()

    for session, events in sessions.items():
        end = next((event for event in reversed(events) if event["event_id"] == "session_end"), None)
        if end:
            closed += 1
            duration = finite(end.get("active_elapsed_sec"))
            if duration is not None:
                playtime.append(duration)
        completed += int(any(event.get("stage_id") == "mvp_complete" for event in events) or bool(end and end.get("completed")))
        pending_ai: dict[Any, str] = {}
        for event in events:
            kind = event["event_id"]
            if kind == "stage_duration":
                duration = finite(event.get("duration_sec"))
                if duration is None:
                    continue
                key = (int(event.get("loop_index", 0)), str(event.get("beat_id", "")), str(event.get("stage_id", "")))
                # A quit truncates nonterminal stage dwell and biases budget comparisons.
                if event.get("close_reason_id") == "session_end" and key[2] != "mvp_complete":
                    abandoned[key] += 1
                else:
                    stages[key].append((duration, finite(event.get("planning_budget_sec"))))
            elif kind == "forge_strike":
                forge_counts[str(event.get("outcome_id", "unknown"))] += 1
            elif kind == "forge_duration":
                forge_sessions += 1
                observed_forge_sessions += int(bool(event.get("strike_events_observed")))
                duration = finite(event.get("duration_sec"))
                if event.get("completed") and duration is not None:
                    forge_modes[str(event.get("forge_mode", ""))].append(duration)
            elif kind == "combat_action":
                combat[str(event.get("action_id", "unknown"))] += 1
            elif kind == "death":
                death_at = finite(event.get("active_elapsed_sec"))
                if death_at is not None:
                    deaths.append(death_at)
            elif kind in {"inspect_opportunity", "inspect_triggered"}:
                key = (str(event.get("inspectable_id", "")), str(event.get("protagonist_id", "")))
                if kind == "inspect_triggered":
                    inspect_seen[key].add(session)
                else:
                    inspect_targets[key].add(session)
            elif kind == "ai_turn_requested":
                choice = str(event.get("choice_id", ""))
                choices[choice] += 1
                pending_ai[event.get("request_id")] = choice
            elif kind == "ai_turn_ended":
                choice = pending_ai.pop(event.get("request_id"), None)
                if choice is not None:
                    choice_done[choice].append((str(event.get("source_id", "")), str(event.get("reason_code", "")), finite(event.get("duration_ms"))))
        unfinished_ai.update(pending_ai.values())

    lines = ["# 试玩迭代摘要", "", f"会话 {len(sessions)} 次，达到试玩结尾 {completed} 次（{percentage(completed, len(sessions))}），正常写入结束记录 {closed} 次。",
             f"结束会话的有效试玩时长中位数 {format_number(median(playtime) if playtime else None, 1)} 秒。跳过不可读或版本不符的行 {skipped} 条。", "",
             "## 剧情停留", "", "停留使用游戏聚焦且未暂停的时钟，包含该阶段内的演出和地图等待。中途退出的阶段单列。", "",
             "| 周目 | Beat | Stage | 完整段 | 中途退出 | 预算 s | P50 s | P95 s | P50−预算 s |", "| ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |"]
    # Preserve narrative order when a project checkout is available.
    story_path = Path(__file__).resolve().parents[1] / "data/story_beats_v2.json"
    order = {}
    if story_path.is_file():
        order = {beat["beat_id"]: index for index, beat in enumerate(json.loads(story_path.read_text(encoding="utf-8"))["beats"])}
    for key in sorted(stages.keys() | abandoned.keys(), key=lambda key: (key[0], order.get(key[1], 9999), key[2])):
        rows = stages[key]
        times = [value for value, _ in rows]
        budgets = [budget for _, budget in rows if budget is not None]
        budget = median(budgets) if budgets else None
        middle = percentile(times, 0.5)
        gap = middle - budget if middle is not None and budget is not None else None
        lines.append(f"| {key[0]} | {cell(key[1])} | {cell(key[2])} | {len(rows)} | {abandoned[key]} | {format_number(budget)} | {format_number(middle)} | {format_number(percentile(times, 0.95))} | {format_number(gap)} |")

    lines.extend(["", "## 锻造与战斗", "", "| 指标 | 观测值 |", "| --- | ---: |",
                  f"| 锻造会话 | {forge_sessions} |", f"| 有逐锤数据的会话 | {observed_forge_sessions} |",
                  f"| 精准／普通／失误 | {forge_counts['precision']} / {forge_counts['normal']} / {forge_counts['miss']} |"])
    for mode, durations in sorted(forge_modes.items()):
        lines.append(f"| `{cell(mode)}` 锻造耗时 P50 / P95 | {format_number(percentile(durations, 0.5))} / {format_number(percentile(durations, 0.95))} s |")
    lines.extend([f"| 挥剑／翻滚／受击（含致死） | {combat['swing']} / {combat['dodge']} / {combat['received_hit']} |",
                  f"| 死亡数／距开局 P50 / P95 | {len(deaths)} ／ {format_number(percentile(deaths, 0.5))} / {format_number(percentile(deaths, 0.95))} s |", "",
                  "挥剑、翻滚、逐锤分类依赖动作提交接线。未接线时相应计数为未观测。精准表示已计分的敲击距离判定中心 ≤80 ms，普通表示判定窗内的其余计分敲击。", "",
                  "## 武器铺调查", "", "| 物件 | 视角 | 到达可调查阶段会话 | 调查会话 | 触发率 |", "| --- | --- | ---: | ---: | ---: |"])
    for key in sorted(inspect_targets.keys() | inspect_seen.keys()):
        eligible = inspect_targets[key]
        viewed = inspect_seen[key] & eligible
        lines.append(f"| {cell(key[0])} | {cell(key[1])} | {len(eligible)} | {len(viewed)} | {percentage(len(viewed), len(eligible))} |")
    lines.extend(["", "分母为每视角到达对应铺内阶段的独立会话。分子需要物件调查提交接线。同一会话复查只计一次。", "", "## 玛莎 AI 回合", "",
                  "| 选择 | 次数 | 占比 | 远端 | 本地兜底 | 取消／未结束 | P50 ms | P95 ms |", "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"])
    reasons: Counter = Counter()
    for choice, count in sorted(choices.items()):
        endings = choice_done[choice]
        sources = Counter(source for source, _, _ in endings)
        reasons.update(reason for _, reason, _ in endings if reason)
        latencies = [duration for source, _, duration in endings if source != "cancelled" and duration is not None]
        lines.append(f"| {cell(choice)} | {count} | {percentage(count, sum(choices.values()))} | {sources['remote']} | {sources['local']} | {sources['cancelled'] + unfinished_ai[choice]} | {format_number(percentile(latencies, 0.5))} | {format_number(percentile(latencies, 0.95))} |")
    if reasons:
        lines.extend(["", "终止原因统计（`provider_disabled` 为离线模式的本地应答）。", ""])
        lines.extend(f"- `{cell(reason)}` {count}" for reason, count in sorted(reasons.items()))
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path, nargs="+", help="Session JSONL files or directories")
    parser.add_argument("--out", type=Path, help="Markdown output file. Default: stdout")
    args = parser.parse_args()
    try:
        sources = input_paths(args.inputs)
        if not sources:
            parser.error("No JSONL files found")
        if args.out and args.out.resolve() in sources:
            parser.error("Output must differ from the input logs")
        sessions, skipped = load_sessions(sources)
        if not sessions:
            parser.error("No valid sessions found")
        result = report(sessions, skipped)
        if args.out:
            args.out.write_text(result, encoding="utf-8")
        else:
            if hasattr(sys.stdout, "reconfigure"):
                sys.stdout.reconfigure(encoding="utf-8")
            print(result, end="")
    except (OSError, ValueError, TypeError, KeyError) as exc:
        parser.exit(2, f"Cannot summarize logs: {exc}\n")


if __name__ == "__main__":
    main()
