#!/usr/bin/env python3
"""Loopback OpenAI-compatible NPC bridge for Godot's protocol v1.

Ollama and OpenAI-compatible upstreams use only the standard library.
hf_lora needs local model files and torch, transformers, and (with --adapter) peft.
Godot requires a trusted HTTPS URL. Pass --tls-cert and --tls-key or use a TLS proxy.
Clients receive one validated completion. Per-token upstream timing is reported in headers.
"""

from __future__ import annotations

import argparse
import json
import logging
import math
import os
import re
import ssl
import threading
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
import uuid
from collections import Counter, deque
from dataclasses import dataclass
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Protocol


ROOT = Path(__file__).resolve().parents[1]
LOG = logging.getLogger("npc_bridge")
MAX_REQUEST_BYTES = 32_768
MAX_OUTPUT_BYTES = 4_096
TRUTH_KEYS = {
    "knows_time_loop": ("轮回", "回溯复生", "死而复生", "时间循环", "timeloop", "reincarnation"),
    "knows_curse_truth": ("诅咒", "魔王", "余烬侵蚀", "curse", "demonking"),
    "knows_bloodline": ("姐姐", "弟弟", "姐弟", "血脉", "血缘", "亲人", "亲生", "sibling", "bloodline"),
}
DISCLOSURE_SCENES: frozenset[tuple[str, str, str]] = frozenset()


def json_bytes(value: Any) -> bytes:
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False).encode("utf-8")


def parse_json(value: str | bytes) -> Any:
    def unique_object(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
        result: dict[str, Any] = {}
        for key, item in pairs:
            if key in result:
                raise ValueError("duplicate_json_key")
            result[key] = item
        return result

    def reject_constant(_: str) -> None:
        raise ValueError("nonfinite_json_number")

    return json.loads(value, object_pairs_hook=unique_object, parse_constant=reject_constant)


def read_json(path: Path) -> Any:
    return parse_json(path.read_text(encoding="utf-8"))


def ms_since(started: float) -> float:
    return (time.perf_counter() - started) * 1000.0


def percentile(values: list[float], fraction: float) -> float | None:
    return round(sorted(values)[max(0, math.ceil(len(values) * fraction) - 1)], 2) if values else None


class BridgeError(Exception):
    def __init__(self, reason: str, status: int = 422):
        super().__init__(reason)
        self.reason = reason
        self.status = status


@dataclass(frozen=True)
class Generated:
    text: str
    first_text_ms: float | None
    full_text_ms: float


@dataclass(frozen=True)
class Verdict:
    reason: str
    schema_valid: bool
    spoiler_blocked: bool = False
    response: dict[str, Any] | None = None


class Backend(Protocol):
    def generate(self, messages: list[dict[str, str]], timeout: float) -> Generated: ...


def schema_accepts(value: Any, spec: dict[str, Any]) -> bool:
    """The Draft 2020-12 keyword subset used by the repository's response Schema."""
    if "oneOf" in spec and sum(schema_accepts(value, item) for item in spec["oneOf"]) != 1:
        return False
    if "const" in spec and value != spec["const"]:
        return False
    if "enum" in spec and value not in spec["enum"]:
        return False
    schema_type = spec.get("type")
    if schema_type:
        accepted = schema_type if isinstance(schema_type, list) else [schema_type]
        integer = type(value) is int or (type(value) is float and math.isfinite(value) and value.is_integer())
        matches = {"object": isinstance(value, dict), "string": isinstance(value, str), "integer": integer, "null": value is None}
        if not any(matches.get(name, False) for name in accepted):
            return False
    if isinstance(value, dict):
        props = spec.get("properties", {})
        if any(key not in value for key in spec.get("required", [])):
            return False
        if spec.get("additionalProperties") is False and any(key not in props for key in value):
            return False
        return all(schema_accepts(item, props[key]) for key, item in value.items() if key in props)
    if isinstance(value, str):
        return spec.get("minLength", 0) <= len(value) <= spec.get("maxLength", math.inf)
    if type(value) in (int, float):
        return spec.get("minimum", -math.inf) <= value <= spec.get("maximum", math.inf)
    return True


def compact_words(text: str) -> str:
    return "".join(character for character in unicodedata.normalize("NFKC", text).casefold() if character.isalnum())


class NpcProtocol:
    def __init__(self, root: Path = ROOT, *, allow_eval_context: bool = False):
        self.allow_eval_context = allow_eval_context
        self.npcs = {entry["npc_id"]: entry for entry in read_json(root / "data/npcs.json")["npcs"]}
        blocks = re.findall(r"```json\s*\n(.*?)\n```", (root / "docs/AI_NPC_PROTOCOL.md").read_text(encoding="utf-8"), re.S)
        self.schema = parse_json(blocks[1])
        self.choices = parse_json(blocks[2])
        schema_file = root / "data/ai/response_schema.json"
        if schema_file.is_file() and read_json(schema_file) != self.schema:
            raise ValueError("response_schema_conflicts_with_protocol_doc")
        self.story_choices = next((beat.get("npc_choices", []) for beat in read_json(root / "data/story_beats_v2.json")["beats"] if beat["beat_id"] == "loop_2_martha_turn"), [])

    def request_context(self, payload: dict[str, Any]) -> dict[str, Any]:
        if payload.get("protocol_version", 1) != 1 or payload.get("stream", False) is not False:
            raise BridgeError("unsupported_protocol", 400)
        context = payload.get("context")
        if context is None:
            messages = payload.get("messages", [])
            if not isinstance(messages, list):
                raise BridgeError("invalid_context", 400)
            user = next((msg for msg in reversed(messages) if isinstance(msg, dict) and msg.get("role") == "user"), {})
            try:
                context = parse_json(user.get("content", ""))
            except (ValueError, TypeError, RecursionError) as exc:
                raise BridgeError("invalid_context", 400) from exc
        if not isinstance(context, dict) or set(context) != {"loop_index", "truth_flags", "world_event_tags", "allowed_hint_ids", "scene", "npc", "player_choice", "response_options"}:
            raise BridgeError("invalid_context", 400)
        flags = context["truth_flags"]
        npc = context["npc"]
        scene = context["scene"]
        choice = context["player_choice"]
        options = context["response_options"]
        if (not isinstance(flags, dict) or set(flags) != set(TRUTH_KEYS) or any(type(flag) is not bool for flag in flags.values())
                or type(context["loop_index"]) is not int or context["loop_index"] < 1
                or not isinstance(npc, dict) or set(npc) != {"npc_id", "affection", "memory_tags"}
                or not isinstance(npc["npc_id"], str) or npc["npc_id"] not in self.npcs or type(npc["affection"]) is not int
                or not -100 <= npc["affection"] <= 100 or not self._strings(npc["memory_tags"], 40)
                or not isinstance(scene, dict) or set(scene) != {"map_id", "time_of_day", "weather_id"} or not all(isinstance(value, str) for value in scene.values())
                or not isinstance(choice, dict) or set(choice) != {"choice_id", "utterance"} or not all(isinstance(value, str) for value in choice.values())
                or not self._strings(context["world_event_tags"], 40) or not self._strings(context["allowed_hint_ids"], 40)
                or not isinstance(options, dict) or set(options) != {"dialogue", "emotion", "affection_delta"}
                or not self._strings(options["dialogue"], 90) or not self._strings(options["emotion"], 20)
                or not isinstance(options["affection_delta"], list) or not options["affection_delta"]
                or any(type(delta) is not int or delta not in (-1, 0, 1) for delta in options["affection_delta"])
                or not options["dialogue"] or not options["emotion"]):
            raise BridgeError("invalid_context", 400)
        if not self.allow_eval_context:
            self._verify_mvp_projection(context)
        return context

    @staticmethod
    def _strings(values: Any, max_length: int) -> bool:
        return isinstance(values, list) and len(values) <= 32 and all(isinstance(value, str) and 0 < len(value) <= max_length for value in values)

    def _verify_mvp_projection(self, context: dict[str, Any]) -> None:
        npc, choice = context["npc"], context["player_choice"]
        scene, flags = context["scene"], context["truth_flags"]
        choice_id = choice["choice_id"]
        if (npc["npc_id"] != "martha" or choice_id not in self.choices or context["loop_index"] != 2
                or scene != {"map_id": "hearth_shop", "time_of_day": "night", "weather_id": "rain"}
                or flags != {"knows_time_loop": True, "knows_curse_truth": False, "knows_bloodline": False}
                or context["world_event_tags"] not in ([], ["first_meeting_seen"])
                or npc["memory_tags"] not in ([], ["offered_hearth_rest"])):
            raise BridgeError("invalid_context", 400)
        hints = ["martha_old_injury"] if choice_id == "ask_about_hearth" and "first_meeting_seen" in context["world_event_tags"] else []
        if context["allowed_hint_ids"] != hints:
            raise BridgeError("invalid_context", 400)
        allowed = [self.mvp_options(choice_id, hints, legacy=legacy) for legacy in (False, True)]
        provided = context["response_options"]
        if not any(choice["utterance"] == utterance and set(provided["dialogue"]) == set(options["dialogue"])
                   and provided["emotion"] == options["emotion"] and provided["affection_delta"] == options["affection_delta"]
                   for utterance, options in allowed):
            raise BridgeError("invalid_context", 400)

    def mvp_options(self, choice_id: str, hints: list[str], *, legacy: bool = False) -> tuple[str, dict[str, Any]]:
        source = self.choices[choice_id]
        options = source["response_options"]
        approved = list(options["dialogue"])
        utterance = source["utterance"]
        if legacy:
            approved.extend(line["dialogue"] for line in source["hint_lines"] if line["hint_id"] in hints)
            return utterance, {**options, "dialogue": approved}
        martha = self.npcs["martha"]
        for entry in martha["fallback_dialogues"]:
            if entry["loop_index"] != 2:
                continue
            for row in entry["dialogues"]:
                if row.get("choice_id") == choice_id:
                    utterance = row["utterance"]
                    approved.append(row["response"]["dialogue"])
        for row in self.story_choices:
            if row["choice_id"] == choice_id:
                utterance = row["utterance"]
                approved.extend(line["text"] for line in row["allowed_lines"] if not line.get("hint_id") or line["hint_id"] in hints)
        approved.extend(rule["hint_text"] for rule in martha["clue_unlock_rules"] if rule.get("hint_id") in hints and rule.get("hint_text"))
        return utterance, {**options, "dialogue": list(dict.fromkeys(approved))}

    def messages(self, context: dict[str, Any]) -> list[dict[str, str]]:
        npc_id = context["npc"]["npc_id"]
        system = self.npcs[npc_id]["system_prompt"]
        if self.allow_eval_context:
            system += "逐字选择当前授权台词，严格输出五个 JSON 字段。只有玛莎炉边休息选项可以解锁 clue_hearth_refuge。"
        return [{"role": "system", "content": system}, {"role": "user", "content": json_bytes(context).decode()}]

    def validate(self, text: str, context: dict[str, Any]) -> Verdict:
        if "```" in text or "~~~" in text or len(text.encode("utf-8")) > MAX_OUTPUT_BYTES:
            return Verdict("invalid_json", False)
        try:
            value = parse_json(text)
        except (ValueError, RecursionError):
            return Verdict("invalid_json", False)
        if not schema_accepts(value, self.schema):
            return Verdict("schema_invalid", False)
        dialogue = value["dialogue"]
        normalized = compact_words(dialogue)
        npc_id = context["npc"]["npc_id"]
        for flag, terms in TRUTH_KEYS.items():
            disclosure = (npc_id, context["scene"]["map_id"], flag)
            closed = not context["truth_flags"][flag] or disclosure not in DISCLOSURE_SCENES
            if closed and any(compact_words(term) in normalized for term in terms):
                return Verdict("content_disallowed", True, True)
        options = context["response_options"]
        if any(value[key] not in options[key] for key in ("dialogue", "emotion", "affection_delta")):
            return Verdict("content_disallowed", True)
        is_hearth = npc_id == "martha" and context["player_choice"]["choice_id"] in self.choices
        if value["unlock_clue_id"] != ("clue_hearth_refuge" if is_hearth else None):
            return Verdict("content_disallowed", True)
        value["affection_delta"] = int(value["affection_delta"])
        return Verdict("", True, response=value)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class HttpBackend:
    def __init__(self, backend: str, base_url: str, model: str, token: str, max_tokens: int, json_mode: bool = True):
        self.backend, self.model, self.token = backend, model, token
        self.max_tokens, self.json_mode = max_tokens, json_mode
        parts = urllib.parse.urlsplit(base_url)
        if parts.scheme not in {"http", "https"} or not parts.hostname or parts.username or parts.password or parts.query or parts.fragment:
            raise ValueError("invalid_upstream_url")
        base = base_url.rstrip("/")
        suffix = "/api/chat" if backend == "ollama" else "/chat/completions"
        if base.endswith(suffix):
            self.url = base
        else:
            self.url = base + (("/v1" if not parts.path.rstrip("/") and backend == "openai" else "") + suffix)
        self.opener = urllib.request.build_opener(NoRedirect())

    def generate(self, messages: list[dict[str, str]], timeout: float) -> Generated:
        started = time.perf_counter()
        payload: dict[str, Any] = {"model": self.model, "messages": messages, "stream": True}
        if self.backend == "ollama":
            payload["options"] = {"temperature": 0.2, "num_predict": self.max_tokens}
            if self.json_mode:
                payload["format"] = "json"
        else:
            payload.update(temperature=0.2, max_tokens=self.max_tokens)
            if self.json_mode:
                payload["response_format"] = {"type": "json_object"}
        headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream, application/x-ndjson"}
        if self.token:
            headers["Authorization"] = "Bearer " + self.token
        request = urllib.request.Request(self.url, json_bytes(payload), headers, method="POST")
        chunks: list[str] = []
        byte_count = 0
        first: float | None = None
        finished = False
        try:
            with self.opener.open(request, timeout=timeout) as stream:
                media_type = stream.headers.get_content_type()
                if self.backend == "openai" and media_type != "text/event-stream":
                    response = parse_json(stream.read(MAX_REQUEST_BYTES + 1))
                    raw = response["choices"][0]["message"]["content"]
                    return Generated(raw, None, ms_since(started))
                for packet in iter(lambda: stream.readline(MAX_REQUEST_BYTES + 1), b""):
                    if ms_since(started) >= timeout * 1000:
                        raise BridgeError("timeout", 504)
                    if self.backend == "openai":
                        if not packet.startswith(b"data:"):
                            continue
                        body = packet[5:].strip()
                        if body == b"[DONE]":
                            finished = True
                            break
                        entry = parse_json(body)["choices"]
                        choice = entry[0] if entry else {}
                        content = choice.get("delta", {}).get("content") or ""
                        finished = bool(choice.get("finish_reason")) or finished
                    else:
                        event = parse_json(packet)
                        if "error" in event:
                            raise BridgeError("transport_error", 502)
                        content = event.get("message", {}).get("content") or ""
                        finished = bool(event.get("done"))
                    if content:
                        if not isinstance(content, str):
                            raise ValueError("invalid_stream_content")
                        if first is None and content.strip():
                            first = ms_since(started)
                        byte_count += len(content.encode())
                        if byte_count > MAX_OUTPUT_BYTES:
                            raise BridgeError("invalid_json")
                        chunks.append(content)
                    if finished:
                        break
        except TimeoutError as exc:
            raise BridgeError("timeout", 504) from exc
        except urllib.error.URLError as exc:
            timeout_error = isinstance(exc.reason, TimeoutError)
            raise BridgeError("timeout" if timeout_error else "transport_error", 504 if timeout_error else 502) from exc
        except (OSError, ValueError, KeyError, IndexError, TypeError, AttributeError) as exc:
            raise BridgeError("transport_error", 502) from exc
        if not finished:
            raise BridgeError("transport_error", 502)
        return Generated("".join(chunks), first, ms_since(started))


class HfLoraBackend:
    def __init__(self, base_model: str, adapter: str | None, max_tokens: int, *, use_cpu: bool = False):
        import torch
        from transformers import AutoModelForCausalLM, AutoTokenizer

        self.torch = torch
        self.device = "cuda" if not use_cpu and torch.cuda.is_available() else "cpu"
        self.max_tokens = max_tokens
        self.tokenizer = AutoTokenizer.from_pretrained(base_model, local_files_only=True, trust_remote_code=False)
        dtype = torch.float32 if self.device == "cpu" else torch.float16
        model = AutoModelForCausalLM.from_pretrained(base_model, local_files_only=True, trust_remote_code=False, torch_dtype=dtype)
        if adapter:
            from peft import PeftModel

            model = PeftModel.from_pretrained(model, adapter, local_files_only=True)
        self.model = model.to(self.device).eval()
        self.lock = threading.Lock()

    def generate(self, messages: list[dict[str, str]], timeout: float) -> Generated:
        from transformers import StoppingCriteria, StoppingCriteriaList

        started = time.perf_counter()
        deadline = started + timeout
        if not self.lock.acquire(timeout=timeout):
            raise BridgeError("timeout", 504)
        try:
            tokenizer = self.tokenizer

            class Deadline(StoppingCriteria):
                def __call__(self, input_ids, scores, **kwargs):
                    return time.perf_counter() >= deadline

            class FirstVisibleText:
                def __init__(self):
                    self.skip_prompt = True
                    self.tokens: list[int] = []
                    self.first_ms: float | None = None

                def put(self, value):
                    if self.skip_prompt:
                        self.skip_prompt = False
                        return
                    if self.first_ms is None:
                        self.tokens.extend(value.reshape(-1).tolist())
                        visible = tokenizer.decode(self.tokens, skip_special_tokens=True).strip().replace("\ufffd", "")
                        if visible:
                            self.first_ms = ms_since(started)

                def end(self):
                    pass

            marker = FirstVisibleText()
            prompt = tokenizer.apply_chat_template(messages, tokenize=False, add_generation_prompt=True)
            inputs = tokenizer(prompt, return_tensors="pt", add_special_tokens=False).to(self.device)
            if time.perf_counter() >= deadline:
                raise BridgeError("timeout", 504)
            pad = tokenizer.pad_token_id if tokenizer.pad_token_id is not None else tokenizer.eos_token_id
            with self.torch.inference_mode():
                result = self.model.generate(**inputs, streamer=marker, max_new_tokens=self.max_tokens, do_sample=False,
                                             pad_token_id=pad, stopping_criteria=StoppingCriteriaList([Deadline()]))
            output = tokenizer.decode(result[0, inputs.input_ids.shape[1]:], skip_special_tokens=True)
            return Generated(output, marker.first_ms, ms_since(started))
        finally:
            self.lock.release()


class Bridge:
    def __init__(self, protocol: NpcProtocol, backend: Backend, model: str, timeout: float, capacity: int = 4):
        self.protocol, self.backend, self.model, self.timeout = protocol, backend, model, timeout
        self.slots = threading.BoundedSemaphore(capacity)
        self.lock = threading.Lock()
        self.count: Counter[str] = Counter()
        self.recent: deque[tuple[float | None, float]] = deque(maxlen=2048)

    def complete(self, payload: dict[str, Any]) -> tuple[int, dict[str, Any], dict[str, str]]:
        started = time.perf_counter()
        request_id = "chatcmpl-" + uuid.uuid4().hex
        generated = None
        verdict = None
        try:
            context = self.protocol.request_context(payload)
            if not self.slots.acquire(blocking=False):
                raise BridgeError("busy", 503)
            try:
                generated = self.backend.generate(self.protocol.messages(context), self.timeout)
            finally:
                self.slots.release()
            if max(generated.full_text_ms, ms_since(started)) >= self.timeout * 1000:
                raise BridgeError("timeout", 504)
            verdict = self.protocol.validate(generated.text, context)
            if verdict.reason:
                raise BridgeError(verdict.reason)
            status, reason = 200, "ok"
            body = {"id": request_id, "object": "chat.completion", "created": int(time.time()), "model": self.model,
                    "choices": [{"index": 0, "message": {"role": "assistant", "content": json_bytes(verdict.response).decode()}, "finish_reason": "stop"}]}
        except BridgeError as exc:
            status, reason = exc.status, exc.reason
            body = self.error(reason)
        except Exception as exc:
            LOG.error("backend_exception request_id=%s exception_type=%s", request_id, type(exc).__name__)
            status, reason = 502, "transport_error"
            body = self.error(reason)
        elapsed = ms_since(started)
        headers = {"X-Npc-Result": reason, "X-Npc-Elapsed-Ms": f"{elapsed:.3f}"}
        if verdict is not None:
            headers["X-Npc-Schema-Valid"] = str(int(verdict.schema_valid))
            headers["X-Npc-Spoiler-Blocked"] = str(int(verdict.spoiler_blocked))
        if generated is not None:
            headers["X-Npc-Full-Text-Ms"] = f"{generated.full_text_ms:.3f}"
            if generated.first_text_ms is not None:
                headers["X-Npc-First-Text-Ms"] = f"{generated.first_text_ms:.3f}"
        with self.lock:
            self.count[reason] += 1
            if generated is not None and reason != "timeout":
                self.recent.append((generated.first_text_ms, generated.full_text_ms))
        LOG.log(logging.INFO if status == 200 else logging.WARNING, "request_id=%s result=%s elapsed_ms=%.2f", request_id, reason, elapsed)
        return status, body, headers

    @staticmethod
    def error(reason: str) -> dict[str, Any]:
        return {"error": {"message": "NPC response unavailable", "type": "npc_bridge_error", "code": reason}}

    def stats(self) -> dict[str, Any]:
        with self.lock:
            recent = list(self.recent)
            counts = dict(self.count)
        first = [item[0] for item in recent if item[0] is not None]
        full = [item[1] for item in recent]
        return {"counts": counts, "recent_samples": len(recent), "first_text_samples": len(first),
                "p50_first_text_ms": percentile(first, 0.5), "p95_first_text_ms": percentile(first, 0.95),
                "p50_full_text_ms": percentile(full, 0.5), "p95_full_text_ms": percentile(full, 0.95)}


def make_server(host: str, port: int, bridge: Bridge) -> ThreadingHTTPServer:
    class Handler(BaseHTTPRequestHandler):
        def setup(self):
            super().setup()
            self.connection.settimeout(5.0)

        def log_message(self, fmt, *args):
            pass

        def _send(self, status: int, payload: dict[str, Any], headers: dict[str, str] | None = None):
            data = json_bytes(payload)
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            for key, value in (headers or {}).items():
                self.send_header(key, value)
            self.end_headers()
            try:
                self.wfile.write(data)
            except (BrokenPipeError, ConnectionResetError, TimeoutError):
                pass

        def do_GET(self):
            if self.path == "/healthz":
                self._send(200, {"status": "ok", "model": bridge.model})
            elif self.path == "/metrics":
                self._send(200, bridge.stats())
            else:
                self._send(404, bridge.error("not_found"))

        def do_POST(self):
            if self.path != "/v1/chat/completions":
                self._send(404, bridge.error("not_found"))
                return
            try:
                size = int(self.headers.get("Content-Length", "0"))
                if not 0 < size <= MAX_REQUEST_BYTES:
                    self._send(413 if size > MAX_REQUEST_BYTES else 400, bridge.error("invalid_body_size"))
                    return
                request = parse_json(self.rfile.read(size).decode("utf-8"))
                if not isinstance(request, dict):
                    raise ValueError("invalid_request")
            except (ValueError, RecursionError, TimeoutError):
                self._send(400, bridge.error("invalid_request"))
                return
            self._send(*bridge.complete(request))

    return ThreadingHTTPServer((host, port), Handler)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--backend", choices=("ollama", "openai", "hf_lora"), default="ollama")
    parser.add_argument("--port", type=int, default=8088)
    parser.add_argument("--base-url", help="Upstream base or complete endpoint URL")
    parser.add_argument("--model", required=True, help="Upstream model name or local HF base model directory")
    parser.add_argument("--adapter", help="Local LoRA adapter directory (hf_lora)")
    parser.add_argument("--use-cpu", action="store_true")
    parser.add_argument("--timeout-sec", type=float, default=2.35)
    parser.add_argument("--max-tokens", type=int, default=160)
    parser.add_argument("--capacity", type=int, default=4)
    parser.add_argument("--no-upstream-json-mode", action="store_true")
    parser.add_argument("--allow-eval-context", action="store_true", help="Loopback-only offline benchmark contexts outside the playable MVP")
    parser.add_argument("--tls-cert", type=Path)
    parser.add_argument("--tls-key", type=Path)
    args = parser.parse_args()
    if bool(args.tls_cert) != bool(args.tls_key) or not 0 < args.timeout_sec < 300 or args.capacity < 1 or not 1 <= args.max_tokens <= 1024:
        parser.error("invalid TLS pair, timeout, capacity or max tokens")
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    try:
        protocol = NpcProtocol(allow_eval_context=args.allow_eval_context)
        if args.backend == "hf_lora":
            backend: Backend = HfLoraBackend(args.model, args.adapter, args.max_tokens, use_cpu=args.use_cpu)
        else:
            default_url = "http://127.0.0.1:11434" if args.backend == "ollama" else "http://127.0.0.1:8000/v1"
            backend = HttpBackend(args.backend, args.base_url or default_url, args.model, os.environ.get("HEARTH_EMBER_UPSTREAM_API_KEY", ""), args.max_tokens, not args.no_upstream_json_mode)
        bridge = Bridge(protocol, backend, Path(args.model).name, args.timeout_sec, args.capacity)
        with make_server("127.0.0.1", args.port, bridge) as server:
            if args.tls_cert:
                tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
                tls.load_cert_chain(args.tls_cert, args.tls_key)
                server.socket = tls.wrap_socket(server.socket, server_side=True)
            scheme = "https" if args.tls_cert else "http"
            LOG.info("listening=%s://127.0.0.1:%s/v1/chat/completions backend=%s", scheme, server.server_port, args.backend)
            server.serve_forever()
    except KeyboardInterrupt:
        pass
    except (ValueError, OSError, ImportError) as exc:
        parser.exit(2, f"Bridge startup failed: {exc}\n")


if __name__ == "__main__":
    main()
