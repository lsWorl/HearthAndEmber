#!/usr/bin/env python3
"""One-click launcher & end-to-end self-check for Godot <-> local_npc_bridge.py.

Starts local_npc_bridge.py (in mock, ollama, openai, or hf_lora mode), verifies /healthz,
runs tools/eval_npc_model.py against:
  1) All 5 protocol fixtures (replay mode: timeout, transport_error, invalid_json, schema_invalid, spoiler)
  2) Live Martha two-choice stress benchmark (ask_about_hearth + ask_for_quiet)
and prints a compliance & latency (P50/P95) report.
"""

from __future__ import annotations

import argparse
import json
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
BRIDGE_SCRIPT = ROOT / "tools" / "local_npc_bridge.py"
EVAL_SCRIPT = ROOT / "tools" / "eval_npc_model.py"


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def start_mock_openai_upstream(port: int) -> tuple[ThreadingHTTPServer, threading.Thread]:
    """Embedded deterministic OpenAI-compatible SSE upstream for offline bridge self-test."""

    class MockHandler(BaseHTTPRequestHandler):
        def log_message(self, fmt: str, *args: Any) -> None:
            pass

        def do_POST(self) -> None:
            if not self.path.endswith("/chat/completions"):
                self.send_response(404)
                self.end_headers()
                return
            size = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(size).decode("utf-8")
            req = json.loads(raw)
            user_msg = next((m["content"] for m in reversed(req.get("messages", [])) if m.get("role") == "user"), "{}")
            ctx = json.loads(user_msg)

            options = ctx.get("response_options", {})
            dialogues = options.get("dialogue", ["坐近些，炉火正旺。我给你倒杯热茶。"])
            emotions = options.get("emotion", ["warm"])
            deltas = options.get("affection_delta", [0])
            npc_id = ctx.get("npc", {}).get("npc_id", "martha")
            choice_id = ctx.get("player_choice", {}).get("choice_id", "ask_about_hearth")
            is_martha_mvp = npc_id == "martha" and choice_id in ("ask_about_hearth", "ask_for_quiet")

            chosen_dialogue = dialogues[-1] if (ctx.get("allowed_hint_ids") and len(dialogues) > 1) else dialogues[0]
            answer = {
                "dialogue": chosen_dialogue,
                "emotion": emotions[0],
                "affection_delta": deltas[0],
                "unlock_clue_id": "clue_hearth_refuge" if is_martha_mvp else None,
                "shop_action": {"action_id": "suggest_hearth_rest"} if is_martha_mvp else None,
            }
            content_str = json.dumps(answer, ensure_ascii=False, separators=(",", ":"))

            # Stream in 3 small SSE chunks to exercise first-token & full-text latency headers.
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream; charset=utf-8")
            self.send_header("Cache-Control", "no-cache")
            self.end_headers()
            mid1 = max(1, len(content_str) // 3)
            mid2 = max(mid1 + 1, (len(content_str) * 2) // 3)
            pieces = [content_str[:mid1], content_str[mid1:mid2], content_str[mid2:]]
            for idx, piece in enumerate(pieces):
                time.sleep(0.004)
                chunk = {
                    "id": "mockcmpl",
                    "object": "chat.completion.chunk",
                    "choices": [
                        {
                            "index": 0,
                            "delta": {"content": piece},
                            "finish_reason": "stop" if idx == len(pieces) - 1 else None,
                        }
                    ],
                }
                self.wfile.write(f"data: {json.dumps(chunk, ensure_ascii=False)}\n\n".encode("utf-8"))
                self.wfile.flush()
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()

    server = ThreadingHTTPServer(("127.0.0.1", port), MockHandler)
    thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True)
    thread.start()
    return server, thread


def wait_for_healthz(url: str, timeout_sec: float = 15.0) -> dict[str, Any]:
    deadline = time.perf_counter() + timeout_sec
    last_err: Exception | None = None
    while time.perf_counter() < deadline:
        try:
            with urllib.request.urlopen(url, timeout=1.0) as resp:
                if resp.status == 200:
                    return json.loads(resp.read().decode("utf-8"))
        except Exception as exc:
            last_err = exc
        time.sleep(0.1)
    raise RuntimeError(f"Bridge health check timed out at {url}: {last_err}")


def fetch_json(url: str) -> dict[str, Any]:
    with urllib.request.urlopen(url, timeout=3.0) as resp:
        return json.loads(resp.read().decode("utf-8"))


def run_eval_cmd(args_list: list[str]) -> tuple[int, str, str]:
    proc = subprocess.run(
        [sys.executable, str(EVAL_SCRIPT), *args_list],
        cwd=str(ROOT),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return proc.returncode, proc.stdout, proc.stderr


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--mode", choices=("mock", "ollama", "openai", "hf_lora"), default="mock")
    parser.add_argument("--model", default="qwen2.5:0.5b", help="Model name or local HF model directory.")
    parser.add_argument("--adapter", help="Optional LoRA adapter directory (for hf_lora mode).")
    parser.add_argument("--base-url", help="Upstream URL for ollama/openai modes.")
    parser.add_argument("--port", type=int, default=0, help="Bridge port (0 = auto free loopback port).")
    parser.add_argument("--repeat", type=int, default=10, help="Live repeat rounds across both Martha choices (default: 10 => 20 requests).")
    parser.add_argument("--workers", type=int, default=2, help="Concurrent workers for live stress run (default: 2).")
    parser.add_argument("--use-cpu", action="store_true", help="Force CPU inference for hf_lora.")
    parser.add_argument("--allow-eval-context", action="store_true", help="Allow offline eval dataset contexts.")
    parser.add_argument("--dataset", type=Path, help="Optional extra JSONL dataset to benchmark in live mode.")
    parser.add_argument("--report-out", type=Path, help="Optional Markdown report output path.")
    args = parser.parse_args(argv)

    bridge_port = args.port if args.port > 0 else find_free_port()
    mock_server: ThreadingHTTPServer | None = None
    mock_thread: threading.Thread | None = None
    bridge_proc: subprocess.Popen[str] | None = None

    try:
        bridge_cmd = [sys.executable, str(BRIDGE_SCRIPT), "--port", str(bridge_port)]
        if args.allow_eval_context or args.dataset:
            bridge_cmd.append("--allow-eval-context")

        if args.mode == "mock":
            mock_port = find_free_port()
            mock_server, mock_thread = start_mock_openai_upstream(mock_port)
            bridge_cmd.extend([
                "--backend", "openai",
                "--base-url", f"http://127.0.0.1:{mock_port}/v1",
                "--model", "mock-npc-v1",
            ])
        else:
            bridge_cmd.extend(["--backend", args.mode, "--model", args.model])
            if args.base_url:
                bridge_cmd.extend(["--base-url", args.base_url])
            if args.adapter:
                bridge_cmd.extend(["--adapter", args.adapter])
            if args.use_cpu:
                bridge_cmd.append("--use-cpu")

        bridge_proc = subprocess.Popen(
            bridge_cmd,
            cwd=str(ROOT),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
        )

        health_url = f"http://127.0.0.1:{bridge_port}/healthz"
        metrics_url = f"http://127.0.0.1:{bridge_port}/metrics"
        endpoint_url = f"http://127.0.0.1:{bridge_port}/v1/chat/completions"

        health = wait_for_healthz(health_url, timeout_sec=15.0)

        # 1. Protocol fixture replay (5 cases in data/ai_service_tests.json)
        replay_code, replay_out, replay_err = run_eval_cmd([
            "--mode", "replay",
            "--label", f"{args.mode}-protocol-fixtures",
        ])

        # 2. Live Martha 2-choice stress test
        live_args = [
            "--mode", "live",
            "--label", f"{args.mode}-martha-live",
            "--endpoint", endpoint_url,
            "--repeat", str(args.repeat),
            "--workers", str(args.workers),
        ]
        if args.dataset:
            live_args.extend(["--dataset", str(args.dataset)])
        live_code, live_out, live_err = run_eval_cmd(live_args)

        metrics = fetch_json(metrics_url)

        report_lines = [
            "# Live NPC Bridge 自检报表",
            "",
            f"- Mode: `{args.mode}`",
            f"- Bridge Endpoint: `{endpoint_url}`",
            f"- Healthz: `{json.dumps(health, ensure_ascii=False)}`",
            f"- Bridge Metrics: `{json.dumps(metrics, ensure_ascii=False)}`",
            "",
            "---",
            "",
            replay_out.strip(),
            "",
            "---",
            "",
            live_out.strip(),
            "",
        ]
        full_report = "\n".join(report_lines)
        if hasattr(sys.stdout, "reconfigure"):
            sys.stdout.reconfigure(encoding="utf-8")
        print(full_report)

        if replay_err.strip():
            print("[REPLAY STDERR]", replay_err.strip(), file=sys.stderr)
        if live_err.strip():
            print("[LIVE STDERR]", live_err.strip(), file=sys.stderr)

        if args.report_out:
            args.report_out.parent.mkdir(parents=True, exist_ok=True)
            args.report_out.write_text(full_report, encoding="utf-8")

        if replay_code != 0 or live_code != 0:
            print(f"[FAIL] replay_code={replay_code}, live_code={live_code}", file=sys.stderr)
            return 1
        return 0
    finally:
        if bridge_proc is not None:
            bridge_proc.terminate()
            try:
                bridge_proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                bridge_proc.kill()
        if mock_server is not None:
            mock_server.shutdown()
            mock_server.server_close()
        if mock_thread is not None:
            mock_thread.join(timeout=2)


if __name__ == "__main__":
    raise SystemExit(main())
