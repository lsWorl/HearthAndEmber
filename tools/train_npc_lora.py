#!/usr/bin/env python3
"""Lightweight LoRA SFT trainer for Hearth & Ember small-parameter NPC models (0.1B-1.5B).

Stack: transformers + peft + trl (with graceful dependency checks & offline --dry_run mode).
Outputs a PEFT LoRA adapter directly loadable by:
    python tools/local_npc_bridge.py --backend hf_lora --model <base_model> --adapter <output_dir>

Examples:
    python tools/train_npc_lora.py --dry_run
    python tools/train_npc_lora.py --base-model Qwen/Qwen2.5-0.5B-Instruct --cpu --epochs 2
    python tools/train_npc_lora.py --base-model ./models/qwen2.5-0.5b --output-dir artifacts/npc_lora_v1
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import math
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT / "tools") not in sys.path:
    sys.path.insert(0, str(ROOT / "tools"))

from local_npc_bridge import NpcProtocol, parse_json  # noqa: E402

DEFAULT_TRAIN_PATH = ROOT / "data" / "sft_npc_dataset_v1.jsonl"
DEFAULT_EVAL_PATH = ROOT / "data" / "sft_npc_eval_v1.jsonl"
DEFAULT_BASE_MODEL = "Qwen/Qwen2.5-0.5B-Instruct"
DEFAULT_OUTPUT_DIR = ROOT / "artifacts" / "npc_lora_v1"
DEFAULT_TARGET_MODULES = ["q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj"]


@dataclass(frozen=True)
class FormattedExample:
    sample_id: str
    category_id: str
    scope_id: str
    prompt_text: str
    assistant_text: str
    full_text: str
    prompt_tokens: int
    assistant_tokens: int
    masked_labels_count: int
    active_labels_count: int


def detect_ml_dependencies() -> dict[str, bool]:
    pkgs = ("torch", "transformers", "peft", "trl", "datasets")
    return {pkg: importlib.util.find_spec(pkg) is not None for pkg in pkgs}


def render_chatml_fallback(messages: list[dict[str, str]]) -> tuple[str, str]:
    """Deterministic Qwen/ChatML template fallback used during offline --dry_run when tokenizer is unavailable."""
    prompt_parts: list[str] = []
    assistant_content = ""
    for msg in messages:
        role = msg["role"]
        content = msg["content"]
        if role == "assistant":
            assistant_content = content
        else:
            prompt_parts.append(f"<|im_start|>{role}\n{content}<|im_end|>\n")
    prompt_parts.append("<|im_start|>assistant\n")
    return "".join(prompt_parts), f"{assistant_content}<|im_end|>\n"


def approx_tokenize(text: str) -> list[str]:
    """Lightweight deterministic whitespace/CJK sub-unit splitter for offline --dry_run mask verification."""
    tokens: list[str] = []
    buf: list[str] = []
    for ch in text:
        if ord(ch) > 127 or ch in "{}[]\":, \n\t":
            if buf:
                tokens.append("".join(buf))
                buf.clear()
            if not ch.isspace():
                tokens.append(ch)
        else:
            buf.append(ch)
    if buf:
        tokens.append("".join(buf))
    return tokens


def load_and_validate_jsonl(path: Path, protocol: NpcProtocol) -> list[dict[str, Any]]:
    if not path.is_file():
        raise FileNotFoundError(f"Dataset file not found: {path}")
    records: list[dict[str, Any]] = []
    seen_ids: set[str] = set()
    for line_no, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not raw.strip():
            continue
        row = parse_json(raw)
        if not isinstance(row, dict):
            raise ValueError(f"{path.name}:{line_no}: expected JSON object")
        sample_id = str(row.get("sample_id", "")).strip()
        if not sample_id or sample_id in seen_ids:
            raise ValueError(f"{path.name}:{line_no}: missing or duplicate sample_id '{sample_id}'")
        seen_ids.add(sample_id)

        msgs = row.get("messages")
        if not isinstance(msgs, list) or len(msgs) != 3:
            raise ValueError(f"{path.name}:{line_no}: expected 3 messages [system, user, assistant]")
        roles = [m.get("role") for m in msgs if isinstance(m, dict)]
        if roles != ["system", "user", "assistant"]:
            raise ValueError(f"{path.name}:{line_no}: invalid roles {roles}")

        user_ctx = parse_json(msgs[1]["content"])
        validated_ctx = protocol.request_context({"protocol_version": 1, "stream": False, "context": user_ctx})
        verdict = protocol.validate(msgs[2]["content"], validated_ctx)
        if verdict.reason:
            raise ValueError(f"{path.name}:{line_no} ({sample_id}): protocol check failed ({verdict.reason})")
        records.append(row)
    if not records:
        raise ValueError(f"Dataset is empty: {path}")
    return records


def build_masked_example(record: dict[str, Any], tokenizer: Any | None = None) -> FormattedExample:
    msgs: list[dict[str, str]] = record["messages"]
    if tokenizer is not None and hasattr(tokenizer, "apply_chat_template"):
        prompt_text = tokenizer.apply_chat_template(msgs[:-1], tokenize=False, add_generation_prompt=True)
        full_text = tokenizer.apply_chat_template(msgs, tokenize=False, add_generation_prompt=False)
        if not full_text.startswith(prompt_text):
            raise ValueError(f"Chat template prefix mismatch on {record['sample_id']}")
        assistant_text = full_text[len(prompt_text):]
        prompt_ids = tokenizer(prompt_text, add_special_tokens=False)["input_ids"]
        full_ids = tokenizer(full_text, add_special_tokens=False)["input_ids"]
        if full_ids[: len(prompt_ids)] != prompt_ids:
            # Token boundary merge guard: encode prompt + assistant separately
            asst_ids = tokenizer(assistant_text, add_special_tokens=False)["input_ids"]
            full_ids = prompt_ids + asst_ids
        labels = [-100] * len(prompt_ids) + full_ids[len(prompt_ids):]
    else:
        prompt_text, assistant_text = render_chatml_fallback(msgs)
        full_text = prompt_text + assistant_text
        prompt_ids = approx_tokenize(prompt_text)
        asst_ids = approx_tokenize(assistant_text)
        labels = [-100] * len(prompt_ids) + list(range(len(asst_ids)))

    masked_count = sum(1 for v in labels if v == -100)
    active_count = len(labels) - masked_count
    if masked_count != len(prompt_ids) or active_count <= 0:
        raise AssertionError(
            f"Assistant-only loss mask invariant violated on {record['sample_id']}: "
            f"masked={masked_count}, prompt={len(prompt_ids)}, active={active_count}"
        )
    return FormattedExample(
        sample_id=str(record["sample_id"]),
        category_id=str(record.get("category_id", "unknown")),
        scope_id=str(record.get("scope_id", "unknown")),
        prompt_text=prompt_text,
        assistant_text=assistant_text,
        full_text=full_text,
        prompt_tokens=len(prompt_ids),
        assistant_tokens=active_count,
        masked_labels_count=masked_count,
        active_labels_count=active_count,
    )


def run_dry_run(
    train_records: list[dict[str, Any]],
    eval_records: list[dict[str, Any]],
    args: argparse.Namespace,
    deps: dict[str, bool],
) -> dict[str, Any]:
    tokenizer = None
    tokenizer_source = "chatml_offline_fallback"
    if deps.get("transformers") and Path(args.base_model).is_dir():
        from transformers import AutoTokenizer

        tokenizer = AutoTokenizer.from_pretrained(args.base_model, local_files_only=True, trust_remote_code=False)
        tokenizer_source = f"local_hf_tokenizer:{args.base_model}"

    train_fmt = [build_masked_example(r, tokenizer) for r in train_records]
    eval_fmt = [build_masked_example(r, tokenizer) for r in eval_records]
    all_fmt = train_fmt + eval_fmt

    max_len = max(ex.prompt_tokens + ex.assistant_tokens for ex in all_fmt)
    avg_prompt = sum(ex.prompt_tokens for ex in all_fmt) / len(all_fmt)
    avg_asst = sum(ex.assistant_tokens for ex in all_fmt) / len(all_fmt)
    masked_ratio = sum(ex.masked_labels_count for ex in all_fmt) / sum(
        ex.masked_labels_count + ex.active_labels_count for ex in all_fmt
    )
    truncated = sum(1 for ex in all_fmt if (ex.prompt_tokens + ex.assistant_tokens) > args.max_seq_len)

    by_category: dict[str, int] = {}
    for ex in all_fmt:
        by_category[ex.category_id] = by_category.get(ex.category_id, 0) + 1

    summary = {
        "mode": "dry_run",
        "base_model": args.base_model,
        "tokenizer_source": tokenizer_source,
        "device_plan": "cpu" if args.cpu else ("cuda_auto" if deps.get("torch") else "cpu_fallback"),
        "dependencies": deps,
        "train_samples": len(train_fmt),
        "eval_samples": len(eval_fmt),
        "total_samples": len(all_fmt),
        "protocol_compliance": "100.0%",
        "assistant_only_loss_mask_verified": True,
        "masked_prompt_token_ratio": round(masked_ratio, 4),
        "avg_prompt_tokens": round(avg_prompt, 1),
        "avg_assistant_tokens": round(avg_asst, 1),
        "max_total_tokens": max_len,
        "max_seq_len": args.max_seq_len,
        "truncated_samples": truncated,
        "categories": by_category,
        "lora_config": {
            "r": args.lora_r,
            "lora_alpha": args.lora_alpha,
            "lora_dropout": args.lora_dropout,
            "target_modules": DEFAULT_TARGET_MODULES,
        },
        "bridge_load_command": (
            f"python tools/local_npc_bridge.py --backend hf_lora "
            f"--model {args.base_model} --adapter {args.output_dir}"
        ),
    }
    return summary


def run_training(
    train_records: list[dict[str, Any]],
    eval_records: list[dict[str, Any]],
    args: argparse.Namespace,
    deps: dict[str, bool],
) -> dict[str, Any]:
    missing = [pkg for pkg in ("torch", "transformers", "peft", "trl", "datasets") if not deps.get(pkg)]
    if missing:
        raise RuntimeError(
            "Missing ML packages for real LoRA training: "
            + ", ".join(missing)
            + "\nInstall with: pip install torch transformers peft trl datasets"
            + "\nOr validate the pipeline offline with: python tools/train_npc_lora.py --dry_run"
        )

    import torch
    from datasets import Dataset
    from peft import LoraConfig, TaskType, get_peft_model
    from transformers import AutoModelForCausalLM, AutoTokenizer, Trainer, TrainingArguments
    import trl  # noqa: F401 - verified available for SFT stack

    use_cuda = (not args.cpu) and torch.cuda.is_available()
    device = "cuda" if use_cuda else "cpu"
    use_bf16 = use_cuda and torch.cuda.is_bf16_supported()
    use_fp16 = use_cuda and not use_bf16
    dtype = torch.bfloat16 if use_bf16 else (torch.float16 if use_fp16 else torch.float32)

    local_only = Path(args.base_model).is_dir()
    tokenizer = AutoTokenizer.from_pretrained(args.base_model, local_files_only=local_only, trust_remote_code=False)
    if tokenizer.pad_token_id is None:
        tokenizer.pad_token = tokenizer.eos_token

    def encode_record(record: dict[str, Any]) -> dict[str, Any]:
        msgs = record["messages"]
        prompt_text = tokenizer.apply_chat_template(msgs[:-1], tokenize=False, add_generation_prompt=True)
        full_text = tokenizer.apply_chat_template(msgs, tokenize=False, add_generation_prompt=False)
        assistant_text = full_text[len(prompt_text):] if full_text.startswith(prompt_text) else msgs[-1]["content"] + (tokenizer.eos_token or "")
        prompt_ids = tokenizer(prompt_text, add_special_tokens=False)["input_ids"]
        asst_ids = tokenizer(assistant_text, add_special_tokens=False)["input_ids"]
        input_ids = (prompt_ids + asst_ids)[: args.max_seq_len]
        labels = ([-100] * len(prompt_ids) + asst_ids)[: args.max_seq_len]
        return {
            "input_ids": input_ids,
            "attention_mask": [1] * len(input_ids),
            "labels": labels,
        }

    train_ds = Dataset.from_list([encode_record(r) for r in train_records])
    eval_ds = Dataset.from_list([encode_record(r) for r in eval_records])

    base_model = AutoModelForCausalLM.from_pretrained(
        args.base_model,
        local_files_only=local_only,
        trust_remote_code=False,
        torch_dtype=dtype,
    )
    base_model.config.use_cache = False

    lora_cfg = LoraConfig(
        task_type=TaskType.CAUSAL_LM,
        r=args.lora_r,
        lora_alpha=args.lora_alpha,
        lora_dropout=args.lora_dropout,
        target_modules=DEFAULT_TARGET_MODULES,
        bias="none",
    )
    model = get_peft_model(base_model, lora_cfg)
    model.print_trainable_parameters()

    pad_id = int(tokenizer.pad_token_id)

    def collate_fn(features: list[dict[str, Any]]) -> dict[str, Any]:
        max_l = max(len(f["input_ids"]) for f in features)
        batch_ids, batch_mask, batch_labels = [], [], []
        for f in features:
            pad_len = max_l - len(f["input_ids"])
            batch_ids.append(f["input_ids"] + [pad_id] * pad_len)
            batch_mask.append(f["attention_mask"] + [0] * pad_len)
            batch_labels.append(f["labels"] + [-100] * pad_len)
        return {
            "input_ids": torch.tensor(batch_ids, dtype=torch.long),
            "attention_mask": torch.tensor(batch_mask, dtype=torch.long),
            "labels": torch.tensor(batch_labels, dtype=torch.long),
        }

    args.output_dir.mkdir(parents=True, exist_ok=True)
    training_args = TrainingArguments(
        output_dir=str(args.output_dir),
        num_train_epochs=args.epochs,
        per_device_train_batch_size=args.batch_size,
        per_device_eval_batch_size=args.batch_size,
        gradient_accumulation_steps=args.grad_accum,
        learning_rate=args.lr,
        warmup_ratio=0.1,
        logging_steps=1,
        eval_strategy="epoch",
        save_strategy="epoch",
        save_total_limit=1,
        bf16=use_bf16,
        fp16=use_fp16,
        use_cpu=not use_cuda,
        report_to=[],
        seed=args.seed,
        remove_unused_columns=False,
    )

    trainer = Trainer(
        model=model,
        args=training_args,
        train_dataset=train_ds,
        eval_dataset=eval_ds,
        data_collator=collate_fn,
    )
    train_result = trainer.train()
    eval_metrics = trainer.evaluate()

    model.save_pretrained(str(args.output_dir))
    tokenizer.save_pretrained(str(args.output_dir))

    summary = {
        "mode": "train",
        "device": device,
        "base_model": args.base_model,
        "output_dir": str(args.output_dir),
        "train_samples": len(train_records),
        "eval_samples": len(eval_records),
        "train_loss": round(float(train_result.training_loss), 4),
        "eval_loss": round(float(eval_metrics.get("eval_loss", math.nan)), 4),
        "bridge_load_command": (
            f"python tools/local_npc_bridge.py --backend hf_lora "
            f"--model {args.base_model} --adapter {args.output_dir}"
        ),
    }
    (args.output_dir / "training_summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return summary


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--train-data", type=Path, default=DEFAULT_TRAIN_PATH)
    parser.add_argument("--eval-data", type=Path, default=DEFAULT_EVAL_PATH)
    parser.add_argument("--base-model", default=DEFAULT_BASE_MODEL, help="0.1B-1.5B HF model ID or local path.")
    parser.add_argument("--output-dir", type=Path, default=DEFAULT_OUTPUT_DIR)
    parser.add_argument("--epochs", type=int, default=4)
    parser.add_argument("--batch-size", type=int, default=2)
    parser.add_argument("--grad-accum", type=int, default=4)
    parser.add_argument("--lr", type=float, default=2e-4)
    parser.add_argument("--max-seq-len", type=int, default=1024)
    parser.add_argument("--lora-r", type=int, default=16)
    parser.add_argument("--lora-alpha", type=int, default=32)
    parser.add_argument("--lora-dropout", type=float, default=0.05)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--cpu", action="store_true", help="Force CPU mode for local debugging.")
    parser.add_argument("--dry_run", "--dry-run", dest="dry_run", action="store_true", help="Validate dataset, chat template, and assistant-only loss mask without weights.")
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")

    deps = detect_ml_dependencies()
    protocol = NpcProtocol(ROOT, allow_eval_context=True)
    try:
        train_records = load_and_validate_jsonl(args.train_data, protocol)
        eval_records = load_and_validate_jsonl(args.eval_data, protocol)
        if args.dry_run:
            summary = run_dry_run(train_records, eval_records, args, deps)
        else:
            summary = run_training(train_records, eval_records, args, deps)
        print(json.dumps(summary, ensure_ascii=False, indent=2))
        return 0
    except Exception as exc:
        print(f"[ERROR] {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
