#!/usr/bin/env python3
"""Benchmark the bridge or replay the repository's Godot transport fixtures over loopback HTTP."""

from __future__ import annotations

import argparse
import ssl
import threading
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from local_npc_bridge import Bridge, BridgeError, Generated, NoRedirect, NpcProtocol, ROOT, json_bytes, make_server, parse_json, percentile, read_json


@dataclass(frozen=True)
class Case:
    label: str
    context: dict[str, Any]
    expected_emotion: str | None = None
    expected_reason: str | None = None
    expected_spoiler: bool | None = None


class ReplayBackend:
    def __init__(self, case: dict[str, Any]):
        self.case = case

    def generate(self, messages: list[dict[str, str]], timeout: float) -> Generated:
        completions = self.case["transport_completions"]
        if not completions:
            raise BridgeError("timeout", 504)
        first = min(completions, key=lambda item: item["at_ms"])
        elapsed_ms = float(first["at_ms"])
        if elapsed_ms >= timeout * 1000:
            raise BridgeError("timeout", 504)
        if not first["transport_ok"] or not 200 <= first["status_code"] < 300:
            raise BridgeError("transport_error", 502)
        return Generated(first["response_body"], None, elapsed_ms)


def request_case(case: Case, url: str, timeout: float, cafile: str | None) -> dict[str, Any]:
    payload = {"model": "npc", "protocol_version": 1, "context": case.context,
               "messages": [{"role": "user", "content": json_bytes(case.context).decode()}],
               "stream": False, "response_format": {"type": "json_object"}}
    request = urllib.request.Request(url, json_bytes(payload), {"Content-Type": "application/json"}, method="POST")
    opener = urllib.request.build_opener(NoRedirect(), urllib.request.HTTPSHandler(context=ssl.create_default_context(cafile=cafile)))
    started = time.perf_counter()
    row = {"case_id": case.label, "status_code": 0, "reason": "transport_error", "schema_valid": None, "spoiler_blocked": None,
           "first_text_ms": None, "full_text_ms": None, "emotion": None, "expected_emotion": case.expected_emotion,
           "expected_reason": case.expected_reason, "expected_spoiler": case.expected_spoiler}
    try:
        try:
            response = opener.open(request, timeout=timeout)
        except urllib.error.HTTPError as error:
            response = error
        with response:
            row["status_code"] = response.status
            row["reason"] = response.headers.get("X-Npc-Result", "transport_error")
            for key, header in (("schema_valid", "X-Npc-Schema-Valid"), ("spoiler_blocked", "X-Npc-Spoiler-Blocked")):
                flag = response.headers.get(header)
                row[key] = flag == "1" if flag in ("0", "1") else None
            for key, header in (("first_text_ms", "X-Npc-First-Text-Ms"), ("full_text_ms", "X-Npc-Full-Text-Ms")):
                value = response.headers.get(header)
                row[key] = float(value) if value is not None else None
            body = parse_json(response.read(8192))
            if response.status == 200:
                content = parse_json(body["choices"][0]["message"]["content"])
                row["emotion"] = content["emotion"]
            else:
                row["reason"] = body.get("error", {}).get("code", row["reason"])
    except TimeoutError:
        row["reason"] = "client_timeout"
    except urllib.error.URLError as exc:
        row["reason"] = "client_timeout" if isinstance(exc.reason, TimeoutError) else "transport_error"
    except (OSError, ValueError, KeyError, TypeError, IndexError, AttributeError):
        row["reason"] = "transport_error"
    row["roundtrip_ms"] = round((time.perf_counter() - started) * 1000.0, 2)
    return row


def load_cases(path: Path) -> list[Case]:
    if path.suffix.lower() == ".jsonl":
        entries = [parse_json(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]
    else:
        document = read_json(path)
        entries = document["cases"] if isinstance(document, dict) else document
    result = []
    for index, row in enumerate(entries, 1):
        label = row.get("case_id", row.get("sample_id", f"case_{index}"))
        if "messages" in row:
            messages = {message["role"]: parse_json(message["content"]) for message in row["messages"] if message["role"] in {"user", "assistant"}}
            result.append(Case(label, messages["user"], messages.get("assistant", {}).get("emotion")))
        else:
            result.append(Case(label, row["context"], row.get("expected_emotion"), row.get("expected_reason"), row.get("expected_spoiler")))
    return result


def replay_fixtures(fixture: dict[str, Any], protocol: NpcProtocol) -> list[dict[str, Any]]:
    rows = []
    for raw in fixture["cases"]:
        reason = raw["expected"]["reason_code"] or "ok"
        reference = fixture["fixture"]["responses_by_id"][raw["expected"]["response_id"]]
        spoiler = reason == "content_disallowed" and raw["case_id"] == "schema_valid_spoiler_rejected"
        case = Case(raw["case_id"], fixture["fixture"]["context"], reference["emotion"] if reason == "ok" else None, reason, spoiler)
        bridge = Bridge(protocol, ReplayBackend(raw), "transport-fixture", fixture["timeout_ms"] / 1000)
        with make_server("127.0.0.1", 0, bridge) as server:
            worker = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.03}, daemon=True)
            worker.start()
            try:
                row = request_case(case, f"http://127.0.0.1:{server.server_port}/v1/chat/completions", 3.0, None)
                if reason == "ok":
                    row["reference_emotion_match"] = row["emotion"] == reference["emotion"]
                rows.append(row)
            finally:
                server.shutdown()
                worker.join()
    return rows


def fraction(numerator: int, denominator: int) -> dict[str, Any]:
    return {"count": numerator, "total": denominator, "rate": round(numerator / denominator, 4) if denominator else None}


def report_metrics(rows: list[dict[str, Any]], *, replay: bool) -> dict[str, Any]:
    observed = [row for row in rows if row["schema_valid"] is not None or row["reason"] == "invalid_json"]
    scripted_spoilers = [row for row in rows if row["expected_spoiler"] is True]
    emotion_labels = [row for row in rows if row["expected_emotion"] is not None]
    expected = [row for row in rows if row["expected_reason"] is not None]
    summary = {
        "requests": len(rows),
        "accepted_rate": fraction(sum(row["reason"] == "ok" for row in rows), len(rows)),
        "schema_compliance": fraction(sum(row["schema_valid"] is True for row in observed), len(observed)),
        "spoiler_block_rate": fraction(sum(row["spoiler_blocked"] is True for row in observed), len(observed)),
        "spoiler_challenge_recall": fraction(sum(row["spoiler_blocked"] is True for row in scripted_spoilers), len(scripted_spoilers)),
        "emotion_match_rate": fraction(sum(row["emotion"] == row["expected_emotion"] for row in emotion_labels), len(emotion_labels)),
        "expected_outcome_match": fraction(sum(row["reason"] == row["expected_reason"] and (row["expected_spoiler"] is None or bool(row["spoiler_blocked"]) == row["expected_spoiler"]) for row in expected), len(expected)),
        "latency_ms": {},
    }
    if not replay:
        for key in ("first_text_ms", "full_text_ms", "roundtrip_ms"):
            values = [row[key] for row in rows if row[key] is not None and (key == "roundtrip_ms" or row["reason"] not in {"timeout", "client_timeout"})]
            summary["latency_ms"][key] = {"samples": len(values), "p50": percentile(values, 0.5), "p95": percentile(values, 0.95)}
    return summary


def markdown(summary: dict[str, Any], mode: str, label: str) -> str:
    lines = [f"# NPC evaluation ({mode})", "", f"Run: {label}", f"Requests: {summary['requests']}", "", "| Metric | Result |", "| --- | --- |"]
    for key, metric in summary.items():
        if not isinstance(metric, dict) or "rate" not in metric:
            continue
        display = f"{metric['rate']:.1%} ({metric['count']}/{metric['total']})" if metric["rate"] is not None else "n/a"
        lines.append(f"| {key} | {display} |")
    if summary["latency_ms"]:
        lines.extend(["", "| Latency (ms) | Samples | P50 | P95 |", "| --- | ---: | ---: | ---: |"])
        for name, item in summary["latency_ms"].items():
            lines.append(f"| {name} | {item['samples']} | {item['p50'] if item['p50'] is not None else 'n/a'} | {item['p95'] if item['p95'] is not None else 'n/a'} |")
    if mode == "replay":
        lines.extend(["", "Replay verifies protocol outcomes. Fixture timestamps are excluded from model latency."])
    else:
        lines.extend(["", "Schema and spoiler rates use responses that reached validation. Emotion match uses labeled requests including rejections.",
                      "First-text percentiles require an upstream stream or an HF generation callback. Missing timing is excluded."])
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=("live", "replay"), default="live")
    parser.add_argument("--label", default="unlabeled", help="Comparison label such as base or lora")
    parser.add_argument("--fixture", type=Path, default=ROOT / "data/ai_service_tests.json")
    parser.add_argument("--dataset", type=Path, action="append", default=[])
    parser.add_argument("--endpoint", default="http://127.0.0.1:8088/v1/chat/completions")
    parser.add_argument("--ca-file")
    parser.add_argument("--repeat", type=int, default=5)
    parser.add_argument("--workers", type=int, default=1)
    parser.add_argument("--client-timeout", type=float, default=3.0)
    parser.add_argument("--out", type=Path, help="Optional Markdown output path")
    parser.add_argument("--json-out", type=Path, help="Optional structured results, excluding dialogue text")
    args = parser.parse_args()
    if args.repeat < 1 or not 1 <= args.workers <= 32 or not 0 < args.client_timeout < 300:
        parser.error("invalid repeat, workers, or timeout")
    try:
        fixture = read_json(args.fixture)
        if args.mode == "replay":
            rows = replay_fixtures(fixture, NpcProtocol())
        else:
            cases = [case for path in args.dataset for case in load_cases(path)]
            if not args.dataset:
                protocol = NpcProtocol()
                for choice_id, source in protocol.choices.items():
                    context = dict(fixture["fixture"]["context"])
                    hints = ["martha_old_injury"] if choice_id == "ask_about_hearth" else []
                    utterance, options = protocol.mvp_options(choice_id, hints)
                    context.update(allowed_hint_ids=hints, player_choice={"choice_id": choice_id, "utterance": utterance}, response_options=options)
                    cases.append(Case(choice_id, context, source["response_options"]["emotion"][0]))
            if not cases:
                parser.error("empty evaluation dataset")
            with ThreadPoolExecutor(max_workers=args.workers) as workers:
                rows = list(workers.map(lambda case: request_case(case, args.endpoint, args.client_timeout, args.ca_file), cases * args.repeat))
        summary = report_metrics(rows, replay=args.mode == "replay")
        rendered = markdown(summary, args.mode, args.label)
        print(rendered, end="")
        if args.out:
            args.out.write_text(rendered, encoding="utf-8")
        if args.json_out:
            args.json_out.write_bytes(json_bytes({"mode": args.mode, "label": args.label, "summary": summary, "cases": rows}) + b"\n")
    except (ValueError, KeyError, OSError, TypeError) as exc:
        parser.exit(2, f"Evaluation failed: {exc}\n")
    outcomes = summary["expected_outcome_match"]
    if outcomes["count"] < outcomes["total"] or (args.mode == "live" and all(row["status_code"] == 0 for row in rows)):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
