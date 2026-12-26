#!/usr/bin/env python3
"""
Hearth & Ember — Pixel Art Asset Cleaner & Batch Quantizer (HD 1920x1080 Ready)
===============================================================================
Converts high-resolution GPT-generated "pixel-style" illustrations into crisp,
game-ready transparent PNGs aligned to exact pixel-art grids.

HD Presets:
  - --preset portrait     : #FF00FF magenta key + 1px purple despill/defringe + center crop
                            onto 128x128 pixel grid -> 2x integer Nearest upscale to 256x256.
  - --preset cg           : 16:9 center-cover crop -> 960x540 crisp pixel grid -> 2x integer
                            Nearest upscale to 1920x1080 (override with --size 960x540 etc.).
  - --preset sprite_sheet : 3x4 grid split, per-frame tight bbox detection, uniform scale,
                            shared foot baseline alignment -> transparent sprite sheet PNG.

Legacy presets kept for compatibility: portrait96, portrait128, sprite, cg480, custom.

Examples:
  python tools/pixel_cleaner.py raw_assets/portraits/ --preset portrait -o assets/portraits/
  python tools/pixel_cleaner.py raw_assets/cg_01.png --preset cg -o assets/cg/pixel_cg_01.png
  python tools/pixel_cleaner.py raw_assets/erin_sheet.png --preset sprite_sheet -o assets/sprites/erin_walk.png
"""

from __future__ import annotations

import argparse
from collections import deque
from dataclasses import dataclass
from pathlib import Path
import sys
from typing import Iterable

import numpy as np
from PIL import Image


SUPPORTED_EXTENSIONS = {".png", ".jpg", ".jpeg", ".webp", ".bmp"}

PRESETS: dict[str, dict[str, object]] = {
    "portrait": {
        "size": (256, 256),
        "pixel_grid": (128, 128),
        "default_out_dir": Path("assets/portraits"),
        "default_bg": "magenta",
        "default_fit": "contain",
        "default_anchor": "center",
        "default_trim": True,
        "default_padding": 2,
        "default_despill": True,
        "sheet_grid": None,
    },
    "cg": {
        "size": (1920, 1080),
        "pixel_grid": (960, 540),
        "default_out_dir": Path("assets/cg"),
        "default_bg": "none",
        "default_fit": "cover",
        "default_anchor": "center",
        "default_trim": False,
        "default_padding": 0,
        "default_despill": False,
        "sheet_grid": None,
    },
    "cg960": {
        "size": (960, 540),
        "pixel_grid": None,
        "default_out_dir": Path("assets/cg"),
        "default_bg": "none",
        "default_fit": "cover",
        "default_anchor": "center",
        "default_trim": False,
        "default_padding": 0,
        "default_despill": False,
        "sheet_grid": None,
    },
    "cg480": {
        "size": (480, 270),
        "pixel_grid": None,
        "default_out_dir": Path("assets/cg"),
        "default_bg": "none",
        "default_fit": "cover",
        "default_anchor": "center",
        "default_trim": False,
        "default_padding": 0,
        "default_despill": False,
        "sheet_grid": None,
    },
    "sprite_sheet": {
        "size": (144, 192),  # 3x4 grid of 48x48 cells
        "pixel_grid": None,
        "default_out_dir": Path("assets/sprites"),
        "default_bg": "magenta",
        "default_fit": "contain",
        "default_anchor": "bottom",
        "default_trim": True,
        "default_padding": 2,
        "default_despill": True,
        "sheet_grid": (3, 4),
    },
    "portrait96": {
        "size": (96, 96),
        "pixel_grid": None,
        "default_out_dir": Path("assets/portraits"),
        "default_bg": "auto",
        "default_fit": "contain",
        "default_anchor": "center",
        "default_trim": True,
        "default_padding": 2,
        "default_despill": True,
        "sheet_grid": None,
    },
    "portrait128": {
        "size": (128, 128),
        "pixel_grid": None,
        "default_out_dir": Path("assets/portraits"),
        "default_bg": "auto",
        "default_fit": "contain",
        "default_anchor": "center",
        "default_trim": True,
        "default_padding": 2,
        "default_despill": True,
        "sheet_grid": None,
    },
    "sprite": {
        "size": (32, 48),
        "pixel_grid": None,
        "default_out_dir": Path("assets/sprites"),
        "default_bg": "auto",
        "default_fit": "contain",
        "default_anchor": "bottom",
        "default_trim": True,
        "default_padding": 1,
        "default_despill": True,
        "sheet_grid": None,
    },
}


@dataclass(frozen=True)
class CleanOptions:
    target_size: tuple[int, int]
    pixel_grid: tuple[int, int] | None = None
    sheet_grid: tuple[int, int] | None = None
    bg_mode: str = "auto"
    tolerance: float = 42.0
    global_key: bool = False
    defringe_passes: int = 1
    despill_magenta: bool = True
    trim: bool = True
    padding: int = 2
    fit: str = "contain"
    anchor: str = "center"
    sample_mode: str = "nearest"
    colors: int = 0
    alpha_threshold: int = 128


def parse_size(size_str: str) -> tuple[int, int]:
    parts = size_str.lower().replace("×", "x").split("x")
    if len(parts) != 2:
        raise ValueError(f"Invalid size '{size_str}'. Expected WxH (e.g. 256x256, 1920x1080, 144x192).")
    w, h = int(parts[0]), int(parts[1])
    if w <= 0 or h <= 0:
        raise ValueError(f"Dimensions must be positive, got {w}x{h}.")
    return (w, h)


def parse_hex_color(value: str) -> tuple[int, int, int]:
    s = value.strip().lstrip("#")
    if len(s) != 6:
        raise ValueError(f"Invalid hex color '{value}'. Expected #RRGGBB.")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))


def detect_background_color(rgba: np.ndarray, bg_mode: str) -> tuple[int, int, int] | None:
    mode = bg_mode.strip().lower()
    if mode == "none":
        return None
    if mode == "white":
        return (255, 255, 255)
    if mode == "magenta":
        return (255, 0, 255)
    if mode.startswith("#"):
        return parse_hex_color(mode)
    if mode != "auto":
        raise ValueError(f"Unsupported --bg mode '{bg_mode}'. Use auto|white|magenta|none|#RRGGBB.")

    h, w, _ = rgba.shape
    patch = max(1, min(8, h // 16, w // 16))
    corners = np.concatenate(
        [
            rgba[:patch, :patch].reshape(-1, 4),
            rgba[:patch, w - patch :].reshape(-1, 4),
            rgba[h - patch :, :patch].reshape(-1, 4),
            rgba[h - patch :, w - patch :].reshape(-1, 4),
        ],
        axis=0,
    )

    if float(np.mean(corners[:, 3] < 128)) >= 0.5:
        return None

    opaque_corners = corners[corners[:, 3] >= 128][:, :3].astype(np.float32)
    median_rgb = np.median(opaque_corners, axis=0)

    white = np.array([255.0, 255.0, 255.0], dtype=np.float32)
    magenta = np.array([255.0, 0.0, 255.0], dtype=np.float32)
    if float(np.linalg.norm(median_rgb - magenta)) <= 45.0:
        return (255, 0, 255)
    if float(np.linalg.norm(median_rgb - white)) <= 35.0:
        return (255, 255, 255)
    return (int(round(float(median_rgb[0]))), int(round(float(median_rgb[1]))), int(round(float(median_rgb[2]))))


def flood_fill_border_mask(candidate_mask: np.ndarray) -> np.ndarray:
    """Fast scanline 4-connected flood fill starting from all True border pixels."""
    h, w = candidate_mask.shape
    cand_rows = [row.tolist() for row in candidate_mask]
    vis_rows = [[False] * w for _ in range(h)]

    queue: deque[tuple[int, int]] = deque()
    for x in range(w):
        if cand_rows[0][x] and not vis_rows[0][x]:
            queue.append((0, x))
        if h > 1 and cand_rows[h - 1][x] and not vis_rows[h - 1][x]:
            queue.append((h - 1, x))
    for y in range(1, h - 1):
        if cand_rows[y][0] and not vis_rows[y][0]:
            queue.append((y, 0))
        if w > 1 and cand_rows[y][w - 1] and not vis_rows[y][w - 1]:
            queue.append((y, w - 1))

    while queue:
        y, x = queue.popleft()
        c_row = cand_rows[y]
        v_row = vis_rows[y]
        if v_row[x] or not c_row[x]:
            continue

        left = x
        while left > 0 and c_row[left - 1] and not v_row[left - 1]:
            left -= 1
        right = x
        while right + 1 < w and c_row[right + 1] and not v_row[right + 1]:
            right += 1

        for cx in range(left, right + 1):
            v_row[cx] = True

        for ny in (y - 1, y + 1):
            if 0 <= ny < h:
                nc_row = cand_rows[ny]
                nv_row = vis_rows[ny]
                in_span = False
                for cx in range(left, right + 1):
                    if nc_row[cx] and not nv_row[cx]:
                        if not in_span:
                            queue.append((ny, cx))
                            in_span = True
                    else:
                        in_span = False

    return np.asarray(vis_rows, dtype=bool)


def despill_magenta_edges(rgba: np.ndarray, alpha_threshold: int = 128) -> np.ndarray:
    """Remove 1px magenta/purple chroma bleed along the opaque perimeter."""
    out = rgba.copy()
    opaque = out[:, :, 3] >= alpha_threshold
    if not np.any(opaque):
        return out
    transparent = ~opaque
    if not np.any(transparent):
        return out

    # 1px opaque ring adjacent to transparent background
    adj_trans = np.zeros_like(opaque)
    adj_trans[1:, :] |= transparent[:-1, :]
    adj_trans[:-1, :] |= transparent[1:, :]
    adj_trans[:, 1:] |= transparent[:, :-1]
    adj_trans[:, :-1] |= transparent[:, 1:]
    edge_ring = opaque & adj_trans

    r = out[:, :, 0].astype(np.int16)
    g = out[:, :, 1].astype(np.int16)
    b = out[:, :, 2].astype(np.int16)
    # Magenta spill signature: both R and B strongly exceed G
    magenta_excess = np.minimum(r, b) - g
    spilled = edge_ring & (magenta_excess >= 28)

    if np.any(spilled):
        # Strongly contaminated edge fringe -> key to transparent; mild spill -> clamp R/B toward G
        heavy_spill = spilled & (magenta_excess >= 75)
        out[heavy_spill, 3] = 0
        out[heavy_spill, :3] = 0

        mild_spill = spilled & (~heavy_spill)
        if np.any(mild_spill):
            cap = np.clip(g + 24, 0, 255)
            out[mild_spill, 0] = np.minimum(r[mild_spill], cap[mild_spill]).astype(np.uint8)
            out[mild_spill, 2] = np.minimum(b[mild_spill], cap[mild_spill]).astype(np.uint8)
    return out


def remove_background(
    rgba: np.ndarray,
    key_rgb: tuple[int, int, int] | None,
    tolerance: float,
    global_key: bool,
    defringe_passes: int,
    despill_magenta: bool = True,
) -> np.ndarray:
    out = rgba.copy()
    if key_rgb is None:
        return out

    rgb = out[:, :, :3].astype(np.float32)
    key_vec = np.array(key_rgb, dtype=np.float32)
    dist = np.linalg.norm(rgb - key_vec, axis=2)

    candidate = (dist <= tolerance) | (out[:, :, 3] < 128)
    bg_mask = candidate if global_key else flood_fill_border_mask(candidate)

    if defringe_passes > 0 and np.any(bg_mask):
        fringe_tol = min(255.0, tolerance * 1.65)
        for _ in range(defringe_passes):
            dilated = bg_mask.copy()
            dilated[1:, :] |= bg_mask[:-1, :]
            dilated[:-1, :] |= bg_mask[1:, :]
            dilated[:, 1:] |= bg_mask[:, :-1]
            dilated[:, :-1] |= bg_mask[:, 1:]
            border_ring = dilated & (~bg_mask)
            fringe = border_ring & (dist <= fringe_tol)
            if not np.any(fringe):
                break
            bg_mask |= fringe

    out[bg_mask, 3] = 0
    out[out[:, :, 3] == 0, :3] = 0

    is_magenta_key = key_rgb[0] >= 200 and key_rgb[1] <= 60 and key_rgb[2] >= 200
    if despill_magenta and is_magenta_key:
        out = despill_magenta_edges(out)
    return out


def trim_transparent(rgba: np.ndarray, alpha_threshold: int) -> np.ndarray:
    opaque = rgba[:, :, 3] >= alpha_threshold
    if not np.any(opaque):
        return rgba
    ys, xs = np.nonzero(opaque)
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    return rgba[y0:y1, x0:x1]


def downsample_grid_aligned(rgba: np.ndarray, target_w: int, target_h: int, sample_mode: str) -> np.ndarray:
    """Center-cell Nearest-Neighbor or inner-core median/majority resampling."""
    src_h, src_w, _ = rgba.shape
    if src_w == target_w and src_h == target_h:
        return rgba.copy()

    if sample_mode == "nearest" or src_w < target_w or src_h < target_h:
        ys = np.clip(np.floor((np.arange(target_h) + 0.5) * (src_h / target_h)).astype(np.int32), 0, src_h - 1)
        xs = np.clip(np.floor((np.arange(target_w) + 0.5) * (src_w / target_w)).astype(np.int32), 0, src_w - 1)
        return rgba[np.ix_(ys, xs)].copy()

    out = np.zeros((target_h, target_w, 4), dtype=np.uint8)
    y_edges = np.linspace(0, src_h, target_h + 1)
    x_edges = np.linspace(0, src_w, target_w + 1)

    for ty in range(target_h):
        sy0 = int(np.floor(y_edges[ty]))
        sy1 = max(sy0 + 1, int(np.ceil(y_edges[ty + 1])))
        span_y = sy1 - sy0
        cy0 = sy0 + span_y // 4
        cy1 = max(cy0 + 1, sy1 - span_y // 4)
        for tx in range(target_w):
            sx0 = int(np.floor(x_edges[tx]))
            sx1 = max(sx0 + 1, int(np.ceil(x_edges[tx + 1])))
            span_x = sx1 - sx0
            cx0 = sx0 + span_x // 4
            cx1 = max(cx0 + 1, sx1 - span_x // 4)
            patch = rgba[cy0:cy1, cx0:cx1].reshape(-1, 4)
            opaque_pixels = patch[patch[:, 3] >= 128]
            if len(opaque_pixels) * 2 >= len(patch):
                med = np.median(opaque_pixels[:, :3], axis=0)
                out[ty, tx, 0] = int(round(float(med[0])))
                out[ty, tx, 1] = int(round(float(med[1])))
                out[ty, tx, 2] = int(round(float(med[2])))
                out[ty, tx, 3] = 255
            else:
                out[ty, tx] = (0, 0, 0, 0)
    return out


def integer_upscale_nearest(rgba: np.ndarray, target_w: int, target_h: int) -> np.ndarray:
    """Exact integer Nearest-Neighbor upscale when target is an exact multiple of source."""
    src_h, src_w, _ = rgba.shape
    if src_w == target_w and src_h == target_h:
        return rgba.copy()
    if target_w % src_w == 0 and target_h % src_h == 0:
        sx = target_w // src_w
        sy = target_h // src_h
        return np.repeat(np.repeat(rgba, sy, axis=0), sx, axis=1).copy()
    return downsample_grid_aligned(rgba, target_w, target_h, "nearest")


def fit_to_canvas(rgba: np.ndarray, target_size: tuple[int, int], opts: CleanOptions) -> np.ndarray:
    target_w, target_h = target_size
    src_h, src_w, _ = rgba.shape

    if opts.fit == "stretch":
        return downsample_grid_aligned(rgba, target_w, target_h, opts.sample_mode)

    if opts.fit == "cover":
        scale = max(target_w / src_w, target_h / src_h)
        crop_w = max(1, int(round(target_w / scale)))
        crop_h = max(1, int(round(target_h / scale)))
        x0 = max(0, (src_w - crop_w) // 2)
        y0 = max(0, (src_h - crop_h) // 2)
        cropped = rgba[y0 : y0 + crop_h, x0 : x0 + crop_w]
        return downsample_grid_aligned(cropped, target_w, target_h, opts.sample_mode)

    pad = max(0, min(opts.padding, (min(target_w, target_h) - 1) // 2))
    avail_w = max(1, target_w - 2 * pad)
    avail_h = max(1, target_h - 2 * pad)
    scale = min(avail_w / src_w, avail_h / src_h)
    new_w = max(1, min(avail_w, int(round(src_w * scale))))
    new_h = max(1, min(avail_h, int(round(src_h * scale))))

    resized = downsample_grid_aligned(rgba, new_w, new_h, opts.sample_mode)
    canvas = np.zeros((target_h, target_w, 4), dtype=np.uint8)
    offset_x = (target_w - new_w) // 2
    if opts.anchor == "bottom":
        offset_y = target_h - pad - new_h
    else:
        offset_y = (target_h - new_h) // 2
    canvas[offset_y : offset_y + new_h, offset_x : offset_x + new_w] = resized
    return canvas


def clean_sprite_sheet_array(rgba: np.ndarray, opts: CleanOptions) -> tuple[np.ndarray, tuple[int, int, int] | None, int]:
    """Split a C x R sprite sheet, key each frame, detect tight bboxes, and align feet to a shared baseline."""
    assert opts.sheet_grid is not None
    cols, rows = opts.sheet_grid
    out_w, out_h = opts.target_size
    if out_w % cols != 0 or out_h % rows != 0:
        raise ValueError(f"Output size {out_w}x{out_h} must be divisible by grid {cols}x{rows}.")
    cell_w = out_w // cols
    cell_h = out_h // rows

    src_h, src_w, _ = rgba.shape
    key_rgb = detect_background_color(rgba, opts.bg_mode)
    y_bounds = np.linspace(0, src_h, rows + 1).round().astype(int)
    x_bounds = np.linspace(0, src_w, cols + 1).round().astype(int)

    frame_crops: list[tuple[int, int, np.ndarray | None]] = []
    max_crop_w = 1
    max_crop_h = 1
    non_empty_frames = 0

    for r in range(rows):
        for c in range(cols):
            cell = rgba[y_bounds[r] : y_bounds[r + 1], x_bounds[c] : x_bounds[c + 1]]
            cleaned = remove_background(
                rgba=cell,
                key_rgb=key_rgb,
                tolerance=opts.tolerance,
                global_key=opts.global_key,
                defringe_passes=opts.defringe_passes if key_rgb is not None else 0,
                despill_magenta=opts.despill_magenta,
            )
            opaque = cleaned[:, :, 3] >= opts.alpha_threshold
            if not np.any(opaque):
                frame_crops.append((c, r, None))
                continue
            ys, xs = np.nonzero(opaque)
            crop = cleaned[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
            max_crop_h = max(max_crop_h, crop.shape[0])
            max_crop_w = max(max_crop_w, crop.shape[1])
            non_empty_frames += 1
            frame_crops.append((c, r, crop))

    pad = max(0, min(opts.padding, (min(cell_w, cell_h) - 1) // 2))
    avail_w = max(1, cell_w - 2 * pad)
    avail_h = max(1, cell_h - 2 * pad)
    uniform_scale = min(avail_w / max_crop_w, avail_h / max_crop_h)

    sheet = np.zeros((out_h, out_w, 4), dtype=np.uint8)
    for c, r, crop in frame_crops:
        if crop is None:
            continue
        new_w = max(1, min(avail_w, int(round(crop.shape[1] * uniform_scale))))
        new_h = max(1, min(avail_h, int(round(crop.shape[0] * uniform_scale))))
        resized = downsample_grid_aligned(crop, new_w, new_h, opts.sample_mode)
        dst_x = c * cell_w + (cell_w - new_w) // 2
        # Foot baseline alignment: every frame stands on the exact same bottom baseline row
        dst_y = r * cell_h + (cell_h - pad - new_h)
        sheet[dst_y : dst_y + new_h, dst_x : dst_x + new_w] = resized

    return sheet, key_rgb, non_empty_frames


def quantize_opaque_colors(rgba: np.ndarray, num_colors: int) -> np.ndarray:
    if num_colors <= 0:
        return rgba
    opaque_mask = rgba[:, :, 3] > 0
    if not np.any(opaque_mask):
        return rgba
    img_rgb = Image.fromarray(rgba[:, :, :3], mode="RGB")
    quantized = img_rgb.quantize(
        colors=num_colors,
        method=Image.Quantize.MEDIANCUT,
        dither=Image.Dither.NONE,
    ).convert("RGB")
    out = rgba.copy()
    out[:, :, :3] = np.asarray(quantized, dtype=np.uint8)
    out[~opaque_mask, :3] = 0
    return out


def clean_pixel_image(input_path: Path, output_path: Path, opts: CleanOptions) -> dict[str, object]:
    with Image.open(input_path) as img:
        orig_size = img.size
        rgba = np.asarray(img.convert("RGBA"), dtype=np.uint8)

    frames_detected = 1
    if opts.sheet_grid is not None:
        rgba, key_rgb, frames_detected = clean_sprite_sheet_array(rgba, opts)
    else:
        key_rgb = detect_background_color(rgba, opts.bg_mode)
        rgba = remove_background(
            rgba=rgba,
            key_rgb=key_rgb,
            tolerance=opts.tolerance,
            global_key=opts.global_key,
            defringe_passes=opts.defringe_passes if key_rgb is not None else 0,
            despill_magenta=opts.despill_magenta,
        )

        if opts.trim:
            rgba = trim_transparent(rgba, opts.alpha_threshold)

        # If a crisp pixel_grid is configured (e.g. 128x128 -> 256x256 or 960x540 -> 1920x1080),
        # fit onto the pixel grid first, then integer-upscale Nearest Neighbor with zero blur.
        work_size = opts.pixel_grid if opts.pixel_grid is not None else opts.target_size
        rgba = fit_to_canvas(rgba, work_size, opts)
        if work_size != opts.target_size:
            rgba = integer_upscale_nearest(rgba, opts.target_size[0], opts.target_size[1])

    alpha = rgba[:, :, 3]
    hard_opaque = alpha >= opts.alpha_threshold
    rgba[:, :, 3] = np.where(hard_opaque, 255, 0).astype(np.uint8)
    rgba[~hard_opaque, :3] = 0

    if opts.colors > 0:
        rgba = quantize_opaque_colors(rgba, opts.colors)

    output_path.parent.mkdir(parents=True, exist_ok=True)
    out_img = Image.fromarray(rgba, mode="RGBA")
    out_img.save(output_path, format="PNG", optimize=True)

    unique_alpha = sorted(int(v) for v in np.unique(rgba[:, :, 3]))
    transparent_ratio = float(np.mean(rgba[:, :, 3] == 0))
    return {
        "input": str(input_path),
        "output": str(output_path),
        "orig_size": orig_size,
        "output_size": out_img.size,
        "pixel_grid": opts.pixel_grid,
        "sheet_grid": opts.sheet_grid,
        "frames_detected": frames_detected,
        "key_rgb": key_rgb,
        "unique_alpha": unique_alpha,
        "transparent_ratio": round(transparent_ratio, 4),
    }


def collect_input_files(input_path: Path, recursive: bool) -> list[Path]:
    if input_path.is_file():
        return [input_path]
    if not input_path.is_dir():
        raise FileNotFoundError(f"Input path does not exist: {input_path}")
    iterator: Iterable[Path] = input_path.rglob("*") if recursive else input_path.iterdir()
    files = [p for p in iterator if p.is_file() and p.suffix.lower() in SUPPORTED_EXTENSIONS]
    return sorted(files)


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Clean GPT-generated pixel-art images: magenta keying, despill, grid quantization, and sprite-sheet baseline alignment."
    )
    parser.add_argument("input", type=Path, help="Input image file or folder.")
    parser.add_argument(
        "-o",
        "--output",
        type=Path,
        default=None,
        help="Output PNG path (single file) or output directory (batch). Defaults to assets/<preset_dir>/.",
    )
    parser.add_argument(
        "--preset",
        choices=list(PRESETS.keys()) + ["custom"],
        default="portrait",
        help="Batch preset: portrait (256x256 @128x128 grain), cg (1920x1080 @960x540 grain), sprite_sheet (3x4 baseline aligned), etc.",
    )
    parser.add_argument(
        "--size",
        type=str,
        default=None,
        help="Custom output resolution WxH (e.g. 256x256, 1920x1080, 960x540, 144x192). Overrides preset size.",
    )
    parser.add_argument(
        "--pixel-grid",
        type=str,
        default=None,
        help="Optional logical pixel grid WxH sampled before integer Nearest upscale (e.g. 128x128 for 256x256 output).",
    )
    parser.add_argument(
        "--grid",
        type=str,
        default=None,
        help="Sprite sheet columns x rows (e.g. 3x4) for --preset sprite_sheet.",
    )
    parser.add_argument(
        "--bg",
        type=str,
        default=None,
        help="Background keying mode: auto, white, magenta (#FF00FF), none, or #RRGGBB.",
    )
    parser.add_argument(
        "--tolerance",
        type=float,
        default=42.0,
        help="Euclidean RGB tolerance for background keying (default: 42.0).",
    )
    parser.add_argument(
        "--global-key",
        action="store_true",
        help="Key matching background color globally instead of border-connected flood fill.",
    )
    parser.add_argument(
        "--defringe",
        type=int,
        default=1,
        help="1px edge defringe passes before downsampling (default: 1, set 0 to disable).",
    )
    parser.add_argument(
        "--no-despill",
        action="store_true",
        help="Disable 1px magenta/purple edge color despill.",
    )
    parser.add_argument(
        "--trim",
        dest="trim",
        action="store_true",
        default=None,
        help="Trim transparent margins before fitting to target resolution.",
    )
    parser.add_argument(
        "--no-trim",
        dest="trim",
        action="store_false",
        help="Disable transparent margin trimming.",
    )
    parser.add_argument(
        "--padding",
        type=int,
        default=None,
        help="Pixel padding inside target canvas/grid when using --fit contain.",
    )
    parser.add_argument(
        "--fit",
        choices=["contain", "cover", "stretch"],
        default=None,
        help="Aspect-ratio fitting mode.",
    )
    parser.add_argument(
        "--anchor",
        choices=["center", "bottom"],
        default=None,
        help="Vertical anchor for --fit contain.",
    )
    parser.add_argument(
        "--sample",
        choices=["nearest", "mode"],
        default="nearest",
        help="Downsampling strategy: 'nearest' or 'mode'.",
    )
    parser.add_argument(
        "--colors",
        type=int,
        default=0,
        help="Optional undithered palette quantization color count (0 disables).",
    )
    parser.add_argument(
        "--alpha-threshold",
        type=int,
        default=128,
        help="Binary alpha cutoff [0..255] for crisp edges (default: 128).",
    )
    parser.add_argument(
        "--recursive",
        action="store_true",
        help="Recursively scan input directory.",
    )
    return parser


def resolve_options(args: argparse.Namespace) -> tuple[CleanOptions, Path]:
    if args.preset == "custom":
        if not args.size:
            raise ValueError("--preset custom requires --size WxH.")
        target_size = parse_size(args.size)
        pixel_grid = parse_size(args.pixel_grid) if args.pixel_grid else None
        sheet_grid = parse_size(args.grid) if args.grid else None
        default_out_dir = Path("assets/pixel")
        default_bg = "auto"
        default_fit = "contain"
        default_anchor = "center"
        default_trim = True
        default_padding = 0
        default_despill = True
    else:
        preset_cfg = PRESETS[args.preset]
        target_size = parse_size(args.size) if args.size else preset_cfg["size"]  # type: ignore[assignment]
        if args.pixel_grid:
            pixel_grid = parse_size(args.pixel_grid)
        elif args.size:
            pixel_grid = None
        else:
            pixel_grid = preset_cfg["pixel_grid"]  # type: ignore[assignment]
        sheet_grid = parse_size(args.grid) if args.grid else preset_cfg["sheet_grid"]  # type: ignore[assignment]
        default_out_dir = preset_cfg["default_out_dir"]  # type: ignore[assignment]
        default_bg = str(preset_cfg["default_bg"])
        default_fit = str(preset_cfg["default_fit"])
        default_anchor = str(preset_cfg["default_anchor"])
        default_trim = bool(preset_cfg["default_trim"])
        default_padding = int(preset_cfg["default_padding"])  # type: ignore[arg-type]
        default_despill = bool(preset_cfg["default_despill"])

    opts = CleanOptions(
        target_size=target_size,
        pixel_grid=pixel_grid,
        sheet_grid=sheet_grid,
        bg_mode=args.bg if args.bg is not None else default_bg,
        tolerance=float(args.tolerance),
        global_key=bool(args.global_key),
        defringe_passes=max(0, int(args.defringe)),
        despill_magenta=(not bool(args.no_despill)) and default_despill,
        trim=default_trim if args.trim is None else bool(args.trim),
        padding=default_padding if args.padding is None else max(0, int(args.padding)),
        fit=args.fit if args.fit is not None else default_fit,
        anchor=args.anchor if args.anchor is not None else default_anchor,
        sample_mode=str(args.sample),
        colors=max(0, int(args.colors)),
        alpha_threshold=max(0, min(255, int(args.alpha_threshold))),
    )
    return opts, default_out_dir


def main(argv: list[str] | None = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)

    try:
        opts, default_out_dir = resolve_options(args)
        files = collect_input_files(args.input, args.recursive)
    except Exception as exc:
        print(f"[ERROR] {exc}", file=sys.stderr)
        return 1

    if not files:
        print(f"[WARN] No supported images found under {args.input}", file=sys.stderr)
        return 1

    is_single_file = args.input.is_file()
    for src in files:
        if args.output is None:
            dst = default_out_dir / f"{src.stem}.png"
        elif is_single_file and args.output.suffix.lower() == ".png":
            dst = args.output
        else:
            dst = args.output / f"{src.stem}.png"

        info = clean_pixel_image(src, dst, opts)
        extra = f" | grid={info['sheet_grid']} frames={info['frames_detected']}" if info["sheet_grid"] else ""
        if info["pixel_grid"]:
            extra += f" | pixel_grid={info['pixel_grid'][0]}x{info['pixel_grid'][1]}"
        print(
            f"[OK] {info['input']} ({info['orig_size'][0]}x{info['orig_size'][1]}) "
            f"-> {info['output']} ({info['output_size'][0]}x{info['output_size'][1]})"
            f"{extra} | bg={info['key_rgb']} | alpha={info['unique_alpha']} | transparent={info['transparent_ratio']:.1%}"
        )

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
