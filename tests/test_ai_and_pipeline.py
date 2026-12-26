#!/usr/bin/env python3
"""Unit tests for Hearth & Ember AI dataset, spoiler firewall, LoRA trainer dry-run,
live bridge self-check, playtest summarizer, and HD pixel_cleaner presets.
"""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

from local_npc_bridge import NpcProtocol, TRUTH_KEYS, compact_words, parse_json  # noqa: E402
import pixel_cleaner  # noqa: E402


class TestSftDatasetAndSpoilerFirewall(unittest.TestCase):
    def setUp(self) -> None:
        self.protocol = NpcProtocol(ROOT, allow_eval_context=True)
        self.train_path = ROOT / "data" / "sft_npc_dataset_v1.jsonl"
        self.eval_path = ROOT / "data" / "sft_npc_eval_v1.jsonl"

    def _load(self, path: Path) -> list[dict]:
        return [parse_json(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]

    def test_dataset_split_counts_and_unique_ids(self) -> None:
        train_rows = self._load(self.train_path)
        eval_rows = self._load(self.eval_path)
        self.assertEqual(len(train_rows), 36, "Expected 36 training samples")
        self.assertEqual(len(eval_rows), 12, "Expected 12 eval samples")
        ids = [r["sample_id"] for r in train_rows + eval_rows]
        self.assertEqual(len(ids), len(set(ids)), "All 48 sample_ids must be unique")

    def test_all_48_samples_pass_protocol_and_spoiler_firewall(self) -> None:
        train_rows = self._load(self.train_path)
        eval_rows = self._load(self.eval_path)
        all_rows = train_rows + eval_rows
        npcs_covered = set()
        robust_count = 0

        for row in all_rows:
            msgs = row["messages"]
            self.assertEqual([m["role"] for m in msgs], ["system", "user", "assistant"])
            ctx = parse_json(msgs[1]["content"])
            ans_text = msgs[2]["content"]
            self.assertNotIn("```", ans_text)

            validated_ctx = self.protocol.request_context({"protocol_version": 1, "stream": False, "context": ctx})
            verdict = self.protocol.validate(ans_text, validated_ctx)
            self.assertEqual(verdict.reason, "", f"{row['sample_id']} failed: {verdict}")
            self.assertTrue(verdict.schema_valid)
            self.assertFalse(verdict.spoiler_blocked)

            # Explicit zero-spoiler verification across all forbidden terms in assistant output
            ans_obj = parse_json(ans_text)
            norm = compact_words(ans_obj["dialogue"])
            for flag, terms in TRUTH_KEYS.items():
                for term in terms:
                    self.assertNotIn(
                        compact_words(term),
                        norm,
                        f"Forbidden spoiler term '{term}' ({flag}) leaked in {row['sample_id']}: {ans_obj['dialogue']}",
                    )

            npcs_covered.add(ctx["npc"]["npc_id"])
            if row.get("category_id") == "boundary_robustness":
                robust_count += 1

        self.assertEqual(npcs_covered, {"martha", "erin", "barton", "toby"})
        self.assertGreaterEqual(robust_count, 12, "Expected at least 12 anti-spoiler/injection robustness samples")


class TestTrainNpcLoraDryRun(unittest.TestCase):
    def test_dry_run_validates_dataset_and_assistant_only_mask(self) -> None:
        proc = subprocess.run(
            [sys.executable, str(ROOT / "tools" / "train_npc_lora.py"), "--dry_run"],
            cwd=str(ROOT),
            capture_output=True,
            text=True,
            encoding="utf-8",
        )
        self.assertEqual(proc.returncode, 0, msg=proc.stderr)
        summary = json.loads(proc.stdout)
        self.assertEqual(summary["train_samples"], 36)
        self.assertEqual(summary["eval_samples"], 12)
        self.assertEqual(summary["protocol_compliance"], "100.0%")
        self.assertTrue(summary["assistant_only_loss_mask_verified"])
        self.assertEqual(summary["truncated_samples"], 0)


class TestLiveBridgeSelfCheck(unittest.TestCase):
    def test_mock_bridge_and_protocol_fixtures_pass(self) -> None:
        proc = subprocess.run(
            [sys.executable, str(ROOT / "tools" / "verify_live_bridge.py"), "--mode", "mock", "--repeat", "3", "--workers", "2"],
            cwd=str(ROOT),
            capture_output=True,
            text=True,
            encoding="utf-8",
        )
        self.assertEqual(proc.returncode, 0, msg=proc.stderr + "\n" + proc.stdout)
        self.assertIn("expected_outcome_match | 100.0% (5/5)", proc.stdout)
        self.assertIn("accepted_rate | 100.0% (6/6)", proc.stdout)


class TestPixelCleanerPresets(unittest.TestCase):
    def test_preset_portrait_magenta_despill_and_2x_integer_grain(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            src_path = tmp_dir / "raw_portrait.png"
            out_path = tmp_dir / "clean_portrait.png"

            # Synthetic 512x512 magenta-background portrait with 1px magenta halo bleed
            arr = np.zeros((512, 512, 4), dtype=np.uint8)
            arr[:, :] = (255, 0, 255, 255)  # #FF00FF background
            # 1px contaminated fringe around subject
            arr[127:385, 127:385] = (230, 50, 230, 255)
            # Clean warm amber character body inside
            arr[128:384, 128:384] = (210, 140, 80, 255)
            Image.fromarray(arr, mode="RGBA").save(src_path)

            rc = pixel_cleaner.main([str(src_path), "--preset", "portrait", "-o", str(out_path)])
            self.assertEqual(rc, 0)
            out = np.asarray(Image.open(out_path).convert("RGBA"))
            self.assertEqual(out.shape, (256, 256, 4))
            # Binary alpha only
            self.assertTrue(set(np.unique(out[:, :, 3]).tolist()).issubset({0, 255}))
            # Corners must be transparent
            self.assertEqual(int(out[0, 0, 3]), 0)
            # Exact 2x2 integer pixel blocks (128x128 grain upscaled 2x)
            self.assertTrue(np.array_equal(out[0::2, 0::2], out[1::2, 0::2]))
            self.assertTrue(np.array_equal(out[0::2, 0::2], out[0::2, 1::2]))
            # Zero residual heavy magenta bleed on opaque pixels
            opaque = out[out[:, :, 3] == 255]
            self.assertGreater(len(opaque), 0)
            magenta_excess = np.minimum(opaque[:, 0].astype(int), opaque[:, 2].astype(int)) - opaque[:, 1].astype(int)
            self.assertLess(int(magenta_excess.max()), 75)

    def test_preset_cg_1920x1080_and_960x540(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            src_path = tmp_dir / "raw_cg.png"
            out_hd = tmp_dir / "cg_1080.png"
            out_half = tmp_dir / "cg_540.png"

            # Synthetic 1536x1024 (3:2) image -> must center-crop cleanly to 16:9
            arr = np.zeros((1024, 1536, 4), dtype=np.uint8)
            arr[:, :, :3] = (32, 48, 72)
            arr[:, :, 3] = 255
            arr[300:724, 400:1136, :3] = (240, 150, 70)
            Image.fromarray(arr, mode="RGBA").save(src_path)

            rc1 = pixel_cleaner.main([str(src_path), "--preset", "cg", "-o", str(out_hd)])
            self.assertEqual(rc1, 0)
            hd = np.asarray(Image.open(out_hd).convert("RGBA"))
            self.assertEqual(hd.shape, (1080, 1920, 4))
            # 2x integer pixel blocks from 960x540 grid
            self.assertTrue(np.array_equal(hd[0::2, 0::2], hd[1::2, 0::2]))
            self.assertTrue(np.array_equal(hd[0::2, 0::2], hd[0::2, 1::2]))

            rc2 = pixel_cleaner.main([str(src_path), "--preset", "cg", "--size", "960x540", "-o", str(out_half)])
            self.assertEqual(rc2, 0)
            half = np.asarray(Image.open(out_half).convert("RGBA"))
            self.assertEqual(half.shape, (540, 960, 4))

    def test_preset_sprite_sheet_3x4_baseline_alignment(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            src_path = tmp_dir / "raw_sheet.png"
            out_path = tmp_dir / "clean_sheet.png"

            # Synthetic 3x4 sprite sheet (300x400), frames intentionally offset vertically at different Y positions
            arr = np.zeros((400, 300, 4), dtype=np.uint8)
            arr[:, :] = (255, 0, 255, 255)  # magenta background
            for r in range(4):
                for c in range(3):
                    x0 = c * 100 + 30
                    y0 = r * 100 + 10 + (c * 12)  # deliberately misaligned vertical feet!
                    arr[y0 : y0 + 50, x0 : x0 + 36] = (90, 160, 220, 255)
            Image.fromarray(arr, mode="RGBA").save(src_path)

            rc = pixel_cleaner.main([str(src_path), "--preset", "sprite_sheet", "-o", str(out_path)])
            self.assertEqual(rc, 0)
            sheet = np.asarray(Image.open(out_path).convert("RGBA"))
            self.assertEqual(sheet.shape, (192, 144, 4))  # 3x4 of 48x48 cells
            self.assertTrue(set(np.unique(sheet[:, :, 3]).tolist()).issubset({0, 255}))

            # Verify every single one of the 12 frames shares the EXACT same bottom foot baseline row (48 - 2 - 1 = 45)
            for r in range(4):
                for c in range(3):
                    cell = sheet[r * 48 : (r + 1) * 48, c * 48 : (c + 1) * 48]
                    ys, _ = np.nonzero(cell[:, :, 3] == 255)
                    self.assertGreater(len(ys), 0, f"Empty frame at ({c},{r})")
                    self.assertEqual(int(ys.max()), 45, f"Foot baseline misaligned at ({c},{r}): max_y={int(ys.max())}")


class TestPlaytestReportGenerated(unittest.TestCase):
    def test_sample_playtest_report_exists_and_has_all_sections(self) -> None:
        report_path = ROOT / "docs" / "SAMPLE_PLAYTEST_REPORT.md"
        self.assertTrue(report_path.is_file())
        content = report_path.read_text(encoding="utf-8")
        for heading in ("# 试玩迭代摘要", "## 剧情停留", "## 锻造与战斗", "## 武器铺调查", "## 玛莎 AI 回合"):
            self.assertIn(heading, content)


if __name__ == "__main__":
    unittest.main(verbosity=2)
