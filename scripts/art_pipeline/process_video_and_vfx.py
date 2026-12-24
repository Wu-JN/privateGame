"""Video & Hi-Bit VFX Asset Processing Pipeline for Rift Clash (OpenCV / NumPy / Pillow).

Supports two processing modes (or both):
  py scripts/art_pipeline/process_video_and_vfx.py --fighter caiwei --mode character
  py scripts/art_pipeline/process_video_and_vfx.py --fighter caiwei --mode vfx
  py scripts/art_pipeline/process_video_and_vfx.py --fighter caiwei --mode all

Character Mode (--mode character):
  - Evenly samples frames from I2V green-screen (#00FF00) .mp4 videos via OpenCV.
  - Uses HSV narrow-band green detection + 4-border-connected flood-fill so interior
    teal-cyan Bagua jade centers, green cuff knots, and yellow skirt edges stay protected.
  - Applies gentle border-only Despill (only where G exceeds max(R,B)+12) so bright
    yellow skirt edges (where R ≈ G) are never eaten.
  - Removes isolated pixel specks with area <= 3 px using cv2.connectedComponentsWithStats.
  - Uniformly normalizes standing height (56 px) into 96x96 frames anchored to pivot [48, 86],
    emits spritesheet.png, meta.json (with pivot + anchor), and preview GIF/PNG.

VFX Mode (--mode vfx):
  - Processes black-background static Hi-Bit VFX images (tight crop + clean black floor
    + aspect-preserving resize) and character portraits (avatar.jpg, ult_cutin.jpg).
  - Fails loudly with exact file path if any required source asset is missing.
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
RAW_DIR = ROOT / "raw_assets" / "fighters"
CONTENT_DIR = ROOT / "content" / "fighters"
PREVIEW_DIR = ROOT / "preview"

FRAME_W = 96
FRAME_H = 96
PIVOT_X = 48
PIVOT_Y = 86
SHEET_COLS = 8
TARGET_BODY_H = 56.0


def fail_loud(msg: str) -> None:
    print(f"[ERROR] {msg}", file=sys.stderr)
    raise FileNotFoundError(msg)


# ---------------------------------------------------------------------------
# HSV 4-Border Flood-Fill Chroma-Key + Gentle Border Despill + Speck Cleanup
# ---------------------------------------------------------------------------

def key_green_hsv_protected(bgr: np.ndarray) -> np.ndarray:
    """Return RGBA uint8 array after protected HSV #00FF00 removal.

    Key design:
      1. Narrow HSV green band (H in [42, 80], S >= 90, V >= 75) avoids yellow
         skirt (H ~ 18-35) and cyan-jade Bagua disc (H ~ 82-102).
      2. Only connected components touching the 4 outer image borders are removed,
         so the waist Bagua jade center and green cuff knots stay 100% intact.
      3. Cautious inner-pocket check removes enclosed pure neon #00FF00 gaps
         (H in [54, 66], S >= 200, V >= 195) such as between arm and skirt.
      4. Gentle border-only Despill suppresses green bounce ONLY on 2px ring
         adjacent to transparency where G > max(R,B) + 12 (never hurts yellow!).
      5. Isolated opaque specks with area <= 3 px are removed.
    """
    h, w = bgr.shape[:2]
    hsv = cv2.cvtColor(bgr, cv2.COLOR_BGR2HSV)
    H, S, V = hsv[:, :, 0], hsv[:, :, 1], hsv[:, :, 2]

    # OpenCV HSV: H in [0, 179] where pure green (#00FF00) is H=60
    green_cand = ((H >= 42) & (H <= 80) & (S >= 90) & (V >= 75)).astype(np.uint8)

    # 4-border-connected flood-fill: keep ONLY green regions connected to outer edges
    num_labels, labels = cv2.connectedComponents(green_cand, connectivity=4)
    border_labels = set()
    border_labels.update(np.unique(labels[0, :]).tolist())
    border_labels.update(np.unique(labels[h - 1, :]).tolist())
    border_labels.update(np.unique(labels[:, 0]).tolist())
    border_labels.update(np.unique(labels[:, w - 1]).tolist())
    border_labels.discard(0)

    bg_mask = np.isin(labels, list(border_labels))

    # Cautious check for enclosed PURE neon #00FF00 pockets (e.g. armpit / sleeve loop)
    pure_neon = (H >= 54) & (H <= 66) & (S >= 205) & (V >= 195)
    bg_mask = bg_mask | pure_neon

    alpha = np.where(bg_mask, 0, 255).astype(np.uint8)

    # Clean tiny isolated opaque specks (area <= 3 px at source res)
    alpha = remove_small_alpha_specks(alpha, min_area=4)

    rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB).astype(np.int16)

    # Gentle border-only despill (2px morphological ring touching transparent pixels)
    bg_u8 = (alpha == 0).astype(np.uint8)
    kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
    dilated_bg = cv2.dilate(bg_u8, kernel, iterations=1)
    edge_ring = (dilated_bg > 0) & (alpha > 0)

    r_ch = rgb[:, :, 0]
    g_ch = rgb[:, :, 1]
    b_ch = rgb[:, :, 2]
    max_rb = np.maximum(r_ch, b_ch)
    # Only suppress pixels that clearly lean green (yellow skirt has R ≈ G, so protected!)
    spill_mask = edge_ring & (g_ch > max_rb + 12)
    g_ch[spill_mask] = np.minimum(g_ch[spill_mask], max_rb[spill_mask] + 6)
    rgb[:, :, 1] = g_ch

    # Zero RGB of fully transparent pixels so LANCZOS never pulls green fringe inward
    rgb[alpha == 0] = 0

    rgba = np.dstack([np.clip(rgb, 0, 255).astype(np.uint8), alpha])
    return rgba


def remove_small_alpha_specks(alpha: np.ndarray, min_area: int = 4) -> np.ndarray:
    """Remove isolated opaque components with area < min_area (i.e. <= 3 px)."""
    fg = (alpha >= 110).astype(np.uint8)
    num_labels, labels, stats, _ = cv2.connectedComponentsWithStats(fg, connectivity=8)
    out = alpha.copy()
    for lbl in range(1, num_labels):
        if int(stats[lbl, cv2.CC_STAT_AREA]) < min_area:
            out[labels == lbl] = 0
    return out


# ---------------------------------------------------------------------------
# Video Uniform Frame Sampling
# ---------------------------------------------------------------------------

def sample_video_frames(video_path: Path, target_count: int, trim_end_ratio: float = 0.0) -> list[np.ndarray]:
    if not video_path.exists():
        fail_loud(f"Missing required action video: {video_path}")
    cap = cv2.VideoCapture(str(video_path))
    if not cap.isOpened():
        fail_loud(f"Failed to open video file: {video_path}")
    total_frames = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
    if total_frames <= 0:
        cap.release()
        fail_loud(f"Video contains zero frames: {video_path}")
    usable_end = max(1, int(round(total_frames * (1.0 - trim_end_ratio))))
    if target_count == 1:
        indices = [0]
    else:
        indices = [min(usable_end - 1, int(round(i * (usable_end - 1) / float(target_count - 1)))) for i in range(target_count)]

    sampled: list[np.ndarray] = []
    for idx in indices:
        cap.set(cv2.CAP_PROP_POS_FRAMES, idx)
        ok, frame = cap.read()
        if not ok or frame is None:
            cap.release()
            fail_loud(f"Failed to decode frame {idx} from {video_path}")
        sampled.append(frame)
    cap.release()
    return sampled


def _body_bbox_from_rgba(rgba: np.ndarray) -> tuple[int, int, int, int] | None:
    ys, xs = np.where(rgba[:, :, 3] >= 110)
    if len(xs) == 0:
        return None
    return (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)


def _foot_centroid_x(crop_rgba: np.ndarray) -> int:
    """Compute horizontal centroid from bottom 22% opaque pixels (shoes/hem center)."""
    h, w = crop_rgba.shape[:2]
    y0 = max(0, int(h * 0.78))
    ys, xs = np.where(crop_rgba[y0:, :, 3] >= 110)
    if len(xs) == 0:
        ys, xs = np.where(crop_rgba[:, :, 3] >= 110)
    if len(xs) == 0:
        return w // 2
    return int(round(float(xs.mean())))


def scale_and_align_frame(
    rgba: np.ndarray,
    global_scale: float,
    canvas_size: tuple[int, int] = (FRAME_W, FRAME_H),
    pivot_xy: tuple[int, int] = (PIVOT_X, PIVOT_Y),
    max_colors: int = 96,
    vertical_lift: int = 0,
    squish_height_scale: float = 1.0,
    rotate_deg: float = 0.0,
    extra_dx: int = 0,
    extra_low_sweep: bool = False,
) -> Image.Image:
    bb = _body_bbox_from_rgba(rgba)
    if bb is None:
        return Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    x0, y0, x1, y1 = bb
    crop = rgba[y0:y1, x0:x1]
    ch, cw = crop.shape[:2]

    # Optionally transform derived pose (e.g. crouch squish / knockdown rotation)
    pil_crop = Image.fromarray(crop, mode="RGBA")
    if abs(rotate_deg) > 0.1:
        pil_crop = pil_crop.rotate(rotate_deg, resample=Image.Resampling.BICUBIC, expand=True)
        crop = np.array(pil_crop)
        bb2 = _body_bbox_from_rgba(crop)
        if bb2 is not None:
            crop = crop[bb2[1]:bb2[3], bb2[0]:bb2[2]]
        ch, cw = crop.shape[:2]
        pil_crop = Image.fromarray(crop, mode="RGBA")

    scale = global_scale
    max_w = canvas_size[0] - 4
    max_h = canvas_size[1] - 4
    target_w = cw * scale
    target_h = ch * scale * squish_height_scale
    if target_w > max_w or target_h > max_h:
        clamp_f = min(max_w / max(1.0, target_w), max_h / max(1.0, target_h))
        target_w *= clamp_f
        target_h *= clamp_f

    nw = max(1, int(round(target_w)))
    nh = max(1, int(round(target_h)))

    # Premultiplied-alpha LANCZOS resize prevents dark/green edge halos completely
    arr_f = crop.astype(np.float32)
    a_f = arr_f[:, :, 3:4] / 255.0
    pm_rgb = np.clip(arr_f[:, :, :3] * a_f, 0, 255).astype(np.uint8)
    pm_rgb_rs = np.array(Image.fromarray(pm_rgb, "RGB").resize((nw, nh), Image.Resampling.LANCZOS), dtype=np.float32)
    a_rs = np.array(Image.fromarray(crop[:, :, 3], "L").resize((nw, nh), Image.Resampling.BILINEAR), dtype=np.float32)

    un_rgb = np.zeros_like(pm_rgb_rs)
    nz = a_rs >= 16.0
    un_rgb[nz] = np.clip(pm_rgb_rs[nz] * (255.0 / a_rs[nz, None]), 0, 255)
    a_bin = np.where(a_rs >= 115.0, 255, 0).astype(np.uint8)
    a_bin = remove_small_alpha_specks(a_bin, min_area=4)

    # Quantize to crisp 96-color Hi-Bit palette preserving pure alpha
    q_rgb = Image.fromarray(un_rgb.astype(np.uint8), "RGB").quantize(
        colors=max_colors, method=Image.Quantize.MEDIANCUT
    ).convert("RGB")
    q_arr = np.dstack([np.array(q_rgb, dtype=np.uint8), a_bin])
    q_arr[a_bin == 0] = 0

    bb3 = _body_bbox_from_rgba(q_arr)
    if bb3 is None:
        return Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    q_crop = q_arr[bb3[1]:bb3[3], bb3[0]:bb3[2]]
    sh, sw = q_crop.shape[:2]
    foot_cx = _foot_centroid_x(q_crop)

    canvas = Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    paste_x = max(2, min(canvas_size[0] - sw - 2, pivot_xy[0] - foot_cx + extra_dx))
    paste_y = max(2, min(canvas_size[1] - sh - 2, pivot_xy[1] - sh - vertical_lift))
    scaled_img = Image.fromarray(q_crop, "RGBA")
    canvas.paste(scaled_img, (paste_x, paste_y), scaled_img)

    if extra_low_sweep:
        fx = Image.new("RGBA", canvas_size, (0, 0, 0, 0))
        fd = ImageDraw.Draw(fx)
        sy = pivot_xy[1] - 7
        sx0 = min(canvas_size[0] - 8, pivot_xy[0] + 6)
        sx1 = min(canvas_size[0] - 2, pivot_xy[0] + 42)
        fd.polygon([(sx0, sy - 4), (sx1, sy), (sx0, sy + 4)], fill=(255, 198, 66, 235))
        fd.line([(sx0, sy), (sx1 - 1, sy)], fill=(255, 250, 220, 255), width=2)
        canvas.alpha_composite(fx)

    return canvas


def pack_spritesheet(frames: list[Image.Image], frame_size: tuple[int, int], columns: int) -> Image.Image:
    fw, fh = frame_size
    rows = math.ceil(len(frames) / columns)
    sheet = Image.new("RGBA", (columns * fw, rows * fh), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        col = i % columns
        row = i // columns
        sheet.paste(f, (col * fw, row * fh), f)
    return sheet


def save_gif_preview(
    frames: list[Image.Image],
    animations: dict[str, dict],
    out_path: Path,
    frame_size: tuple[int, int],
    pivot_y: int,
    scale: int = 2,
) -> None:
    fw, fh = frame_size
    out_path.parent.mkdir(parents=True, exist_ok=True)
    order = ["idle", "walk", "dash", "light", "heavy", "special_ranged", "special_forward", "super"]
    gif_frames: list[Image.Image] = []
    durations: list[int] = []
    for name in order:
        if name not in animations:
            continue
        info = animations[name]
        ms = max(60, int(1000 / max(1, info["fps"])))
        for idx in info["frames"]:
            tile = Image.new("RGBA", (fw, fh), (22, 20, 38, 255))
            d = ImageDraw.Draw(tile)
            d.line([(4, pivot_y), (fw - 4, pivot_y)], fill=(76, 66, 114, 255))
            tile.paste(frames[idx], (0, 0), frames[idx])
            tile = tile.resize((fw * scale, fh * scale), Image.Resampling.NEAREST)
            gif_frames.append(tile.convert("P", palette=Image.Palette.ADAPTIVE, colors=96))
            durations.append(ms)
    if gif_frames:
        gif_frames[0].save(out_path, save_all=True, append_images=gif_frames[1:], duration=durations, loop=0)


# ---------------------------------------------------------------------------
# Mode 1: Character Video Extraction & Packing
# ---------------------------------------------------------------------------

def build_character_from_videos(fighter_id: str) -> None:
    raw_dir = RAW_DIR / fighter_id
    out_dir = CONTENT_DIR / fighter_id / "assets"
    out_dir.mkdir(parents=True, exist_ok=True)
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)

    # Extract evenly spaced frames from all 8 I2V action videos
    v_idle = [key_green_hsv_protected(f) for f in sample_video_frames(raw_dir / "idle.mp4", 6)]
    v_walk = [key_green_hsv_protected(f) for f in sample_video_frames(raw_dir / "walk.mp4", 6)]
    v_dash = [key_green_hsv_protected(f) for f in sample_video_frames(raw_dir / "dash.mp4", 4)]
    v_light = [key_green_hsv_protected(f) for f in sample_video_frames(raw_dir / "attack_light.mp4", 5)]
    v_heavy = [key_green_hsv_protected(f) for f in sample_video_frames(raw_dir / "attack_heavy.mp4", 5)]
    v_s1 = [key_green_hsv_protected(f) for f in sample_video_frames(raw_dir / "skill1.mp4", 6)]
    v_s2 = [key_green_hsv_protected(f) for f in sample_video_frames(raw_dir / "skill2.mp4", 6)]
    v_s3 = [key_green_hsv_protected(f) for f in sample_video_frames(raw_dir / "skill3.mp4", 6)]

    # Compute uniform global scale from idle frame 0 body height -> TARGET_BODY_H (56px)
    idle_bb = _body_bbox_from_rgba(v_idle[0])
    if idle_bb is None:
        fail_loud(f"idle.mp4 keyed frame 0 is completely empty for {fighter_id}")
    idle_h = idle_bb[3] - idle_bb[1]
    global_scale = TARGET_BODY_H / float(max(1, idle_h))
    print(f"[character] {fighter_id}: idle_h={idle_h}px -> global_scale={global_scale:.4f}")

    def mk(rgba: np.ndarray, **kw) -> Image.Image:
        return scale_and_align_frame(rgba, global_scale, (FRAME_W, FRAME_H), (PIVOT_X, PIVOT_Y), max_colors=96, **kw)

    # Assemble all 17 canonical fighting-game animations
    anim_frames: list[tuple[str, list[Image.Image], int, bool]] = [
        ("idle", [mk(f) for f in v_idle], 8, True),
        ("walk", [mk(f) for f in v_walk], 10, True),
        ("jump", [mk(v_dash[1], vertical_lift=6), mk(v_dash[2], vertical_lift=8)], 6, False),
        ("crouch", [mk(v_dash[0], squish_height_scale=0.84), mk(v_dash[0], squish_height_scale=0.78)], 8, False),
        ("dash", [mk(f) for f in v_dash], 12, False),
        ("guard", [mk(v_heavy[0]), mk(v_heavy[1])], 8, False),
        ("light", [mk(f) for f in v_light], 16, False),
        ("crouch_light", [
            mk(v_dash[0], squish_height_scale=0.80),
            mk(v_dash[0], squish_height_scale=0.78, extra_dx=4, extra_low_sweep=True),
        ], 12, False),
        ("air_attack", [mk(v_light[0], vertical_lift=5), mk(v_light[3], vertical_lift=4)], 10, False),
        ("heavy", [mk(f) for f in v_heavy], 12, False),
        ("special_ranged", [mk(f) for f in v_s1], 12, False),
        ("special_forward", [mk(f) for f in v_s2], 12, False),
        ("special_up", [mk(v_s1[1]), mk(v_s1[3], vertical_lift=6), mk(v_s1[4], vertical_lift=4)], 11, False),
        ("super", [mk(f) for f in v_s3], 11, False),
        ("hitstun", [mk(v_heavy[0], extra_dx=-3), mk(v_dash[0], extra_dx=-5)], 8, False),
        ("knockdown", [
            mk(v_dash[0], rotate_deg=55.0, vertical_lift=2),
            mk(v_dash[0], rotate_deg=88.0),
        ], 6, False),
        ("victory", [mk(v_s1[4]), mk(v_s1[5])], 6, True),
    ]

    all_frames: list[Image.Image] = []
    animations: dict[str, dict] = {}
    cursor = 0
    for anim_name, flist, fps, loop in anim_frames:
        indices: list[int] = []
        for im in flist:
            all_frames.append(im)
            indices.append(cursor)
            cursor += 1
        animations[anim_name] = {"frames": indices, "fps": fps, "loop": loop}

    sheet = pack_spritesheet(all_frames, (FRAME_W, FRAME_H), SHEET_COLS)
    sheet_path = out_dir / "spritesheet.png"
    sheet.save(sheet_path)

    meta = {
        "frame_size": [FRAME_W, FRAME_H],
        "pivot": [PIVOT_X, PIVOT_Y],
        "anchor": [PIVOT_X, PIVOT_Y],
        "columns": SHEET_COLS,
        "total_frames": len(all_frames),
        "shader_outline_width": 0.0,
        "animations": animations,
    }
    meta_path = out_dir / "meta.json"
    meta_path.write_text(json.dumps(meta, indent=2, ensure_ascii=False), encoding="utf-8")

    # Export preview GIF + sheet preview PNG
    save_gif_preview(all_frames, animations, PREVIEW_DIR / f"{fighter_id}_preview.gif", (FRAME_W, FRAME_H), PIVOT_Y, scale=2)
    preview_bg = Image.new("RGBA", sheet.size, (22, 20, 38, 255))
    preview_bg.alpha_composite(sheet)
    preview_bg.save(PREVIEW_DIR / f"{fighter_id}_sheet_preview.png")
    print(f"[character] Packed {len(all_frames)} frames -> {sheet_path}")


# ---------------------------------------------------------------------------
# Mode 2: Black-Background Hi-Bit VFX & Portrait Processing
# ---------------------------------------------------------------------------

def process_black_bg_vfx(src_path: Path, dst_path: Path, target_box: tuple[int, int], black_floor: int = 12) -> None:
    if not src_path.exists():
        fail_loud(f"Missing required VFX source image: {src_path}")
    img = Image.open(src_path).convert("RGB")
    arr = np.array(img, dtype=np.uint8)
    luma = arr.max(axis=2)
    ys, xs = np.where(luma > black_floor)
    if len(xs) == 0:
        fail_loud(f"VFX image appears completely black/empty: {src_path}")
    pad = 10
    h, w = arr.shape[:2]
    x0 = max(0, int(xs.min()) - pad)
    y0 = max(0, int(ys.min()) - pad)
    x1 = min(w, int(xs.max()) + pad + 1)
    y1 = min(h, int(ys.max()) + pad + 1)
    cropped = arr[y0:y1, x0:x1].copy()
    # Clamp faint JPEG compression noise near black cleanly to pure (0,0,0) for Additive blend
    cropped[cropped.max(axis=2) < black_floor] = 0

    ch, cw = cropped.shape[:2]
    tw, th = target_box
    scale = min((tw - 2) / max(1, cw), (th - 2) / max(1, ch))
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    resized = Image.fromarray(cropped, "RGB").resize((nw, nh), Image.Resampling.LANCZOS)
    r_arr = np.array(resized, dtype=np.uint8)
    r_arr[r_arr.max(axis=2) < black_floor] = 0

    canvas = Image.new("RGB", (tw, th), (0, 0, 0))
    canvas.paste(Image.fromarray(r_arr, "RGB"), ((tw - nw) // 2, (th - nh) // 2))
    dst_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(dst_path)
    print(f"[vfx] Processed {src_path.name} -> {dst_path} ({tw}x{th})")


def process_portrait(src_path: Path, dst_path: Path, target_size: tuple[int, int], square_crop: bool) -> None:
    if not src_path.exists():
        fail_loud(f"Missing required portrait image: {src_path}")
    img = Image.open(src_path).convert("RGB")
    if square_crop and img.width != img.height:
        side = min(img.width, img.height)
        lx = (img.width - side) // 2
        ty = (img.height - side) // 2
        img = img.crop((lx, ty, lx + side, ty + side))
    out = img.resize(target_size, Image.Resampling.LANCZOS).quantize(
        colors=128, method=Image.Quantize.MEDIANCUT
    ).convert("RGBA")
    dst_path.parent.mkdir(parents=True, exist_ok=True)
    out.save(dst_path)
    print(f"[portrait] Processed {src_path.name} -> {dst_path} {target_size}")


def build_vfx_and_portraits(fighter_id: str) -> None:
    raw_dir = RAW_DIR / fighter_id
    out_dir = CONTENT_DIR / fighter_id / "assets"
    vfx_dir = out_dir / "vfx"

    vfx_specs = [
        ("yellow_talisman.jpg", "yellow_talisman.png", (32, 64)),
        ("yellow_talisman_fly.jpg", "yellow_talisman_fly.png", (64, 36)),
        ("sleeve_seal_flash.jpg", "sleeve_seal_flash.png", (64, 64)),
        ("bagua_disc.jpg", "bagua_disc.png", (96, 96)),
        ("cinnabar_seal.jpg", "cinnabar_seal.png", (96, 96)),
        ("spirit_bell.jpg", "spirit_bell.png", (64, 64)),
    ]
    for src_name, dst_name, box in vfx_specs:
        process_black_bg_vfx(raw_dir / src_name, vfx_dir / dst_name, box, black_floor=12)

    process_portrait(raw_dir / "avatar.jpg", out_dir / "portrait.png", (96, 96), square_crop=True)
    process_portrait(raw_dir / "ult_cutin.jpg", out_dir / "ult_cutin.png", (240, 135), square_crop=False)


def main() -> None:
    parser = argparse.ArgumentParser(description="Process I2V green-screen character videos & black-bg Hi-Bit VFX.")
    parser.add_argument("--fighter", required=True, help="Fighter ID directory under raw_assets/fighters/")
    parser.add_argument("--mode", choices=["character", "vfx", "all"], default="all")
    args = parser.parse_args()

    if args.mode in ("character", "all"):
        build_character_from_videos(args.fighter)
    if args.mode in ("vfx", "all"):
        build_vfx_and_portraits(args.fighter)
    print(f"Done ({args.fighter}, mode={args.mode}).")


if __name__ == "__main__":
    main()
