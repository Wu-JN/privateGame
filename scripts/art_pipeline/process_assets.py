"""Asset Processing & Packaging Pipeline for Rift Clash.

Reusable image-processing steps:
  1. remove_chroma_bg(img, key_color, tolerance)
  2. despeckle_alpha(img)
  3. pixelate_and_quantize(img, target_size, max_colors)
  4. align_foot_anchor(img, canvas_size, anchor_xy)
  5. pack_spritesheet(frames, frame_size, columns)
  6. emit meta.json + animated preview GIF + sheet preview PNG

External AI-generated artwork placed in raw_assets/ is AUTOMATICALLY picked up
and processed:
  - raw_assets/qingfeng_portrait.png
  - raw_assets/iron_striker_portrait.png
  - raw_assets/rift_shrine_bg.png
  - raw_assets/fighters/<id>/frames/<anim>_<idx>.png

If any raw source file is not yet provided externally, richly shaded pixel-art
sources are synthesized into raw_assets/ and fed through the exact same
pipeline so the project is immediately playable and visually cohesive.
"""

from __future__ import annotations

import argparse
import json
import math
import random
from pathlib import Path
from typing import Iterable

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
RAW_DIR = ROOT / "raw_assets"
PREVIEW_DIR = ROOT / "preview"

FRAME_W = 64
FRAME_H = 64
ANCHOR_X = 32
ANCHOR_Y = 60
SHEET_COLS = 8
CHROMA_GREEN = (0, 255, 0)
CHROMA_MAGENTA = (255, 0, 255)
STAGE_W = 512
STAGE_H = 270
VALID_TARGET_BODY_H = 52

ANIM_SPECS: list[tuple[str, int, int, bool]] = [
    ("idle", 4, 6, True),
    ("walk", 4, 9, True),
    ("jump", 2, 6, False),
    ("crouch", 2, 8, False),
    ("dash", 2, 10, False),
    ("guard", 2, 6, False),
    ("light", 3, 14, False),
    ("crouch_light", 2, 12, False),
    ("air_attack", 2, 10, False),
    ("heavy", 3, 8, False),
    ("special_ranged", 3, 10, False),
    ("special_dash", 3, 12, False),
    ("special_up", 3, 11, False),
    ("super", 4, 8, False),
    ("hitstun", 2, 8, False),
    ("knockdown", 2, 6, False),
    ("victory", 2, 6, True),
]


# ---------------------------------------------------------------------------
# Core Reusable Image-Processing Functions
# ---------------------------------------------------------------------------

def detect_chroma_key(img: Image.Image) -> tuple[int, int, int]:
    """Auto-detect flat chroma background from the 4 corners (supports #FF00FF & #00FF00)."""
    rgba = img.convert("RGBA")
    w, h = rgba.size
    px = rgba.load()
    corners = [px[0, 0][:3], px[w - 1, 0][:3], px[0, h - 1][:3], px[w - 1, h - 1][:3]]
    r = sum(c[0] for c in corners) // 4
    g = sum(c[1] for c in corners) // 4
    b = sum(c[2] for c in corners) // 4
    return (r, g, b)


def remove_chroma_bg(
    img: Image.Image,
    key_color: tuple[int, int, int] | None = None,
    tolerance: int = 75,
) -> Image.Image:
    """Smart chroma-key removal + edge despill.
    For magenta/green external AI art: removes matching background globally AND
    performs a 1-pass border despill so ZERO pink/green halo bleeds onto dark outlines
    or glowing cyan sword energy."""
    rgba = img.convert("RGBA")
    if key_color is None:
        key_color = detect_chroma_key(rgba)
    px = rgba.load()
    w, h = rgba.size
    kr, kg, kb = key_color
    is_magenta = (min(kr, kb) - kg) > 80
    is_green = (kg - max(kr, kb)) > 80

    if is_magenta:
        for y in range(h):
            for x in range(w):
                r, g, b, a = px[x, y]
                if a == 0:
                    continue
                mag = min(r, b) - g
                if mag > 52:
                    px[x, y] = (0, 0, 0, 0)
        # 1-pass border despill on pixels touching transparency
        src = rgba.copy()
        spx = src.load()
        for y in range(h):
            for x in range(w):
                r, g, b, a = spx[x, y]
                if a == 0:
                    continue
                touches_bg = False
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if nx < 0 or nx >= w or ny < 0 or ny >= h or spx[nx, ny][3] == 0:
                        touches_bg = True
                        break
                if touches_bg:
                    mag = min(r, b) - g
                    if mag > 26:
                        px[x, y] = (0, 0, 0, 0)
                    elif mag > 10:
                        # Suppress magenta spill cleanly without changing hue of cyan/white
                        cap = g + 10
                        px[x, y] = (min(r, cap), g, min(b, cap), a)
        return rgba

    if is_green:
        for y in range(h):
            for x in range(w):
                r, g, b, a = px[x, y]
                if a == 0:
                    continue
                dist = abs(r - kr) + abs(g - kg) + abs(b - kb)
                if dist <= tolerance:
                    px[x, y] = (0, 0, 0, 0)
        return rgba

    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            dist = abs(r - kr) + abs(g - kg) + abs(b - kb)
            if dist <= tolerance:
                px[x, y] = (0, 0, 0, 0)
    return rgba


def despeckle_alpha(img: Image.Image) -> Image.Image:
    """Remove isolated 1px stray opaque pixels with zero opaque 4-neighbors."""
    rgba = img.convert("RGBA")
    src = rgba.load()
    out = rgba.copy()
    dst = out.load()
    w, h = rgba.size
    for y in range(h):
        for x in range(w):
            if src[x, y][3] == 0:
                continue
            neighbors = 0
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and src[nx, ny][3] > 20:
                    neighbors += 1
            if neighbors == 0:
                dst[x, y] = (0, 0, 0, 0)
    return out


def pixelate_and_quantize(
    img: Image.Image,
    target_size: tuple[int, int],
    max_colors: int = 48,
    preserve_alpha: bool = True,
) -> Image.Image:
    rgba = img.convert("RGBA")
    if rgba.size != target_size:
        rgba = rgba.resize(target_size, Image.Resampling.NEAREST)
    if not preserve_alpha:
        rgb = rgba.convert("RGB").quantize(colors=max_colors, method=Image.Quantize.MEDIANCUT)
        return rgb.convert("RGBA")
    alpha = rgba.getchannel("A")
    rgb = rgba.convert("RGB").quantize(colors=max_colors, method=Image.Quantize.MEDIANCUT).convert("RGBA")
    rgb.putalpha(alpha.point(lambda v: 255 if v >= 128 else 0))
    return rgb


def align_foot_anchor(
    img: Image.Image,
    canvas_size: tuple[int, int] = (FRAME_W, FRAME_H),
    anchor_xy: tuple[int, int] = (ANCHOR_X, ANCHOR_Y),
    preserve_native_x: bool = False,
) -> Image.Image:
    """Crop tight opaque bounds BEFORE aspect-preserving scale to target canvas,
    then anchor feet cleanly to anchor_xy (prevents jitter & shrinking on external AI art)."""
    rgba = img.convert("RGBA")
    bbox = rgba.getbbox()
    if bbox is None:
        return Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    crop = rgba.crop(bbox)
    cw, ch = crop.size
    # If input came from higher-resolution external art, scale proportionally before alignment
    max_w = canvas_size[0] - 4
    max_h = anchor_xy[1] - 2
    if rgba.size != canvas_size or cw > max_w or ch > max_h:
        scale = min(max_w / max(1, cw), min(VALID_TARGET_BODY_H, max_h) / max(1, ch))
        nw = max(1, int(round(cw * scale)))
        nh = max(1, int(round(ch * scale)))
        crop = crop.resize((nw, nh), Image.Resampling.NEAREST)
        cw, ch = crop.size
    canvas = Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    if preserve_native_x and rgba.size == canvas_size:
        paste_x = max(0, min(canvas_size[0] - cw, bbox[0]))
    else:
        paste_x = max(0, min(canvas_size[0] - cw, anchor_xy[0] - cw // 2))
    paste_y = max(0, min(canvas_size[1] - ch, anchor_xy[1] - ch))
    canvas.paste(crop, (paste_x, paste_y), crop)
    return canvas


def pack_spritesheet(
    frames: list[Image.Image],
    frame_size: tuple[int, int] = (FRAME_W, FRAME_H),
    columns: int = SHEET_COLS,
) -> Image.Image:
    fw, fh = frame_size
    rows = math.ceil(len(frames) / columns)
    sheet = Image.new("RGBA", (columns * fw, rows * fh), (0, 0, 0, 0))
    for i, frame in enumerate(frames):
        col = i % columns
        row = i // columns
        sheet.paste(frame, (col * fw, row * fh), frame)
    return sheet


def _downsample_and_quantize_sprite(
    img: Image.Image,
    target_size: tuple[int, int],
    max_colors: int = 96,
) -> Image.Image:
    """High-clarity downsampling for external pixel art: LANCZOS on premultiplied RGB
    + crisp alpha threshold + generous 96-color arcade quantization."""
    rgba = img.convert("RGBA")
    if rgba.size != target_size:
        w, h = rgba.size
        # Fill transparent pixels with nearby neutral color before LANCZOS to avoid black/pink halos
        alpha = rgba.getchannel("A")
        rgb_resized = rgba.convert("RGB").resize(target_size, Image.Resampling.LANCZOS)
        a_resized = alpha.resize(target_size, Image.Resampling.BILINEAR)
        a_bin = a_resized.point(lambda v: 255 if v >= 110 else 0)
        q_rgb = rgb_resized.quantize(colors=max_colors, method=Image.Quantize.MEDIANCUT).convert("RGBA")
        q_rgb.putalpha(a_bin)
        return q_rgb
    alpha = rgba.getchannel("A")
    q_rgb = rgba.convert("RGB").quantize(colors=max_colors, method=Image.Quantize.MEDIANCUT).convert("RGBA")
    q_rgb.putalpha(alpha.point(lambda v: 255 if v >= 110 else 0))
    return q_rgb


def _is_vfx_pixel(r: int, g: int, b: int) -> bool:
    """Detect high-brightness cyan/white energy sword VFX pixels so they never skew
    character scale or boot centroid alignment."""
    cyan_energy = (b > 165 and g > 165 and (b - r) > 30)
    white_glow = (r > 215 and g > 230 and b > 230)
    return cyan_energy or white_glow


def _non_vfx_body_bbox(img: Image.Image) -> tuple[int, int, int, int] | None:
    rgba = img.convert("RGBA")
    px = rgba.load()
    w, h = rgba.size
    x0, y0, x1, y1 = w, h, -1, -1
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a < 110:
                continue
            if not _is_vfx_pixel(r, g, b):
                if x < x0:
                    x0 = x
                if x > x1:
                    x1 = x
                if y < y0:
                    y0 = y
                if y > y1:
                    y1 = y
    if x1 < x0:
        return rgba.getbbox()
    return (x0, y0, x1 + 1, y1 + 1)


def _foot_centroid_x_and_bottom_y(crop: Image.Image) -> tuple[int, int]:
    """Compute horizontal boot/body centroid X and non-VFX body bottom Y.
    Excludes bright cyan/white energy sword arcs so wide/low slashes never
    teleport the fighter backward or push feet off the floor."""
    w, h = crop.size
    px = crop.load()
    body_bb = _non_vfx_body_bbox(crop)
    if body_bb is None:
        return (w // 2, h)
    bx0, by0, bx1, by1 = body_bb
    bh = max(1, by1 - by0)
    band_y0 = by0 + int(bh * 0.65)
    # Prefer dark boot/leg pixels in the bottom 35% of the body bbox
    dark_sx, dark_cnt = 0, 0
    body_sx, body_cnt = 0, 0
    for y in range(band_y0, by1):
        for x in range(bx0, bx1):
            r, g, b, a = px[x, y]
            if a < 110 or _is_vfx_pixel(r, g, b):
                continue
            body_sx += x
            body_cnt += 1
            if (r + g + b) < 360:
                dark_sx += x
                dark_cnt += 1
    if dark_cnt >= 12:
        return (dark_sx // dark_cnt, by1)
    if body_cnt > 0:
        return (body_sx // body_cnt, by1)
    # Sparse bottom fallback (e.g. tucked airborne pose): use full non-VFX body centroid X
    all_sx, all_cnt = 0, 0
    for y in range(by0, by1):
        for x in range(bx0, bx1):
            r, g, b, a = px[x, y]
            if a < 110 or _is_vfx_pixel(r, g, b):
                continue
            all_sx += x
            all_cnt += 1
    if all_cnt > 0:
        return (all_sx // all_cnt, by1)
    return (w // 2, by1)


def remove_small_components(img: Image.Image, min_pixels: int = 5) -> Image.Image:
    """Drop tiny stray 1-4px disconnected binarization specks while keeping ribbons/blades."""
    rgba = img.convert("RGBA")
    w, h = rgba.size
    px = rgba.load()
    visited = bytearray(w * h)
    for sy in range(h):
        for sx in range(w):
            idx = sy * w + sx
            if visited[idx] or px[sx, sy][3] < 110:
                continue
            stack = [(sx, sy)]
            comp = []
            visited[idx] = 1
            while stack:
                cx, cy = stack.pop()
                comp.append((cx, cy))
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = cx + dx, cy + dy
                    if 0 <= nx < w and 0 <= ny < h:
                        nidx = ny * w + nx
                        if not visited[nidx] and px[nx, ny][3] >= 110:
                            visited[nidx] = 1
                            stack.append((nx, ny))
            if len(comp) < min_pixels:
                for cx, cy in comp:
                    px[cx, cy] = (0, 0, 0, 0)
    return rgba


def align_external_frame_uniform(
    img: Image.Image,
    global_scale: float,
    canvas_size: tuple[int, int] = (96, 96),
    anchor_xy: tuple[int, int] = (48, 86),
    max_colors: int = 96,
    extra_dx: int = 0,
    extra_vfx_sweep: bool = False,
) -> Image.Image:
    """Apply per-sheet uniform scale, downsample cleanly, remove tiny specks,
    and lock non-VFX boot centroid X + non-VFX bottom Y to anchor_xy."""
    rgba = img.convert("RGBA")
    bbox = rgba.getbbox()
    if bbox is None:
        return Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    crop = rgba.crop(bbox)
    cw, ch = crop.size
    scale = global_scale
    max_w = canvas_size[0] - 4
    max_h = canvas_size[1] - 4
    if cw * scale > max_w or ch * scale > max_h:
        scale = min(max_w / max(1, cw), max_h / max(1, ch))
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    scaled = _downsample_and_quantize_sprite(crop, (nw, nh), max_colors=max_colors)
    scaled = remove_small_components(scaled, min_pixels=5)
    sbbox = scaled.getbbox()
    if sbbox is None:
        return Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    scaled = scaled.crop(sbbox)
    sw, sh = scaled.size
    foot_cx, body_bottom_y = _foot_centroid_x_and_bottom_y(scaled)
    canvas = Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    paste_x = max(2, min(canvas_size[0] - sw - 2, anchor_xy[0] - foot_cx + extra_dx))
    paste_y = max(2, min(canvas_size[1] - sh - 2, anchor_xy[1] - body_bottom_y))
    canvas.paste(scaled, (paste_x, paste_y), scaled)

    if extra_vfx_sweep:
        # Crisp ankle-height horizontal low-sweep cyan sword slash matching hit_level: "low"
        fx = Image.new("RGBA", canvas_size, (0, 0, 0, 0))
        fd = ImageDraw.Draw(fx)
        sy = anchor_xy[1] - 7
        sx0 = min(canvas_size[0] - 6, anchor_xy[0] + 6)
        sx1 = min(canvas_size[0] - 2, anchor_xy[0] + 44)
        fd.polygon([(sx0, sy - 4), (sx1, sy), (sx0, sy + 4)], fill=(72, 232, 248, 225))
        fd.line([(sx0, sy), (sx1 - 1, sy)], fill=(235, 255, 255, 255), width=2)
        fd.arc((sx0 - 4, sy - 6, sx1 - 4, sy + 6), start=295, end=65, fill=(140, 248, 255, 210), width=2)
        canvas.alpha_composite(fx)

    return canvas


def save_gif_preview(
    frames: list[Image.Image],
    animations: dict[str, dict],
    out_path: Path,
    scale: int = 3,
    frame_size: tuple[int, int] = (FRAME_W, FRAME_H),
    anchor_y: int = ANCHOR_Y,
) -> None:
    fw, fh = frame_size
    out_path.parent.mkdir(parents=True, exist_ok=True)
    preview_order = ["idle", "walk", "light", "heavy", "special_ranged", "special_dash", "super"]
    gif_frames: list[Image.Image] = []
    durations: list[int] = []
    bg = (22, 20, 38, 255)
    for anim_name in preview_order:
        if anim_name not in animations:
            continue
        info = animations[anim_name]
        ms = max(60, int(1000 / max(1, info["fps"])))
        for idx in info["frames"]:
            tile = Image.new("RGBA", (fw, fh), bg)
            draw = ImageDraw.Draw(tile)
            draw.line([(4, anchor_y), (fw - 4, anchor_y)], fill=(70, 62, 108, 255))
            tile.paste(frames[idx], (0, 0), frames[idx])
            tile = tile.resize((fw * scale, fh * scale), Image.Resampling.NEAREST)
            gif_frames.append(tile.convert("P", palette=Image.Palette.ADAPTIVE, colors=96))
            durations.append(ms)
    if gif_frames:
        gif_frames[0].save(
            out_path,
            save_all=True,
            append_images=gif_frames[1:],
            duration=durations,
            loop=0,
        )


def add_pixel_outline(img: Image.Image, color: tuple[int, int, int, int] = (18, 16, 28, 255)) -> Image.Image:
    w, h = img.size
    src = img.load()
    out = img.copy()
    dst = out.load()
    for y in range(h):
        for x in range(w):
            if src[x, y][3] > 0:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and src[nx, ny][3] > 128:
                    dst[x, y] = color
                    break
    return out


# ---------------------------------------------------------------------------
# Articulated Pixel-Art Character Helpers (64x64 on chroma-key green)
# ---------------------------------------------------------------------------

def _draw_thick_line(
    draw: ImageDraw.ImageDraw,
    p0: tuple[float, float],
    p1: tuple[float, float],
    color: tuple[int, int, int, int],
    width: int = 3,
) -> None:
    draw.line([(round(p0[0]), round(p0[1])), (round(p1[0]), round(p1[1]))], fill=color, width=width)
    r = width // 2
    if r >= 1:
        draw.ellipse((round(p0[0]) - r, round(p0[1]) - r, round(p0[0]) + r, round(p0[1]) + r), fill=color)
        draw.ellipse((round(p1[0]) - r, round(p1[1]) - r, round(p1[0]) + r, round(p1[1]) + r), fill=color)


def _draw_qingfeng_frame(anim: str, idx: int) -> Image.Image:
    img = Image.new("RGBA", (FRAME_W, FRAME_H), CHROMA_GREEN + (255,))
    # Draw character on transparent layer then add crisp outline, composite over chroma green
    fg = Image.new("RGBA", (FRAME_W, FRAME_H), (0, 0, 0, 0))
    d = ImageDraw.Draw(fg)

    # Palette (Xianxia jade, white robe, indigo sash, glowing cyan spirit sword)
    SKIN = (244, 210, 178, 255)
    SKIN_SH = (208, 166, 134, 255)
    HAIR = (28, 32, 52, 255)
    HAIR_HI = (68, 86, 128, 255)
    ROBE_W = (232, 244, 242, 255)
    ROBE_SH = (158, 198, 196, 255)
    JADE = (42, 168, 152, 255)
    JADE_DK = (22, 102, 102, 255)
    JADE_HI = (112, 232, 210, 255)
    GOLD = (242, 206, 98, 255)
    SASH = (48, 66, 128, 255)
    BOOT = (44, 52, 74, 255)
    BLADE = (210, 255, 250, 255)
    BLADE_GLOW = (78, 242, 210, 255)
    BLADE_DARK = (32, 168, 166, 255)

    # Base pose parameters
    cx = 30
    hip_y = 42
    lean = 0
    bob = 0
    crouch = 0
    leg_l = (-6, 58)
    leg_r = (6, 58)
    arm_pose = "ready"
    sword_p0 = (26, 36)
    sword_p1 = (10, 28)
    ribbon_dy = 0
    slash_fx = None
    aura = False
    knockdown = False

    if anim == "idle":
        bob = [0, 1, 2, 1][idx]
        ribbon_dy = [-1, 0, 2, 1][idx]
        sword_p0 = (24, 34 + bob)
        sword_p1 = (9, 25 + bob)
    elif anim == "walk":
        lean = 2
        sw = [-8, -2, 8, 2][idx]
        leg_l = (-sw, 58 - (2 if idx in (1, 3) else 0))
        leg_r = (sw, 58 - (2 if idx in (0, 2) else 0))
        bob = [0, -1, 0, -1][idx]
        sword_p0 = (25, 35 + bob)
        sword_p1 = (8, 30 + bob)
        ribbon_dy = [2, 1, 3, 1][idx]
    elif anim == "jump":
        bob = -4 if idx == 0 else -6
        leg_l = (-7, 50)
        leg_r = (5, 47)
        sword_p0 = (24, 30 + bob)
        sword_p1 = (10, 18 + bob)
        ribbon_dy = 4
    elif anim == "crouch":
        crouch = 11 if idx == 1 else 6
        leg_l = (-8, 58)
        leg_r = (9, 58)
        sword_p0 = (25, 38 + crouch // 2)
        sword_p1 = (8, 34 + crouch // 2)
    elif anim == "dash":
        lean = 8
        leg_l = (-12, 56)
        leg_r = (6, 56)
        bob = 3
        sword_p0 = (32, 37)
        sword_p1 = (10, 38)
        ribbon_dy = -2
        slash_fx = ("speed_lines", 0)
    elif anim == "guard":
        lean = -2
        crouch = 3
        sword_p0 = (37, 44)
        sword_p1 = (40, 18)
        arm_pose = "guard"
        slash_fx = ("guard_glow", idx)
    elif anim == "light":
        if idx == 0:
            lean = -2
            sword_p0 = (22, 34)
            sword_p1 = (12, 29)
        elif idx == 1:
            lean = 6
            leg_l = (-8, 58)
            leg_r = (9, 58)
            sword_p0 = (36, 30)
            sword_p1 = (60, 29)
            arm_pose = "thrust"
            slash_fx = ("thrust", 0)
        else:
            lean = 3
            sword_p0 = (32, 32)
            sword_p1 = (50, 31)
    elif anim == "crouch_light":
        crouch = 10
        leg_l = (-9, 58)
        leg_r = (11, 58)
        if idx == 0:
            sword_p0 = (28, 46)
            sword_p1 = (46, 50)
        else:
            sword_p0 = (32, 49)
            sword_p1 = (61, 52)
            arm_pose = "thrust"
            slash_fx = ("low_slash", 0)
    elif anim == "air_attack":
        bob = -4
        leg_l = (-6, 50)
        leg_r = (7, 48)
        if idx == 0:
            sword_p0 = (26, 26)
            sword_p1 = (16, 10)
        else:
            sword_p0 = (34, 30)
            sword_p1 = (58, 48)
            slash_fx = ("arc_down", 0)
    elif anim == "heavy":
        if idx == 0:
            lean = -4
            sword_p0 = (24, 24)
            sword_p1 = (8, 8)
            arm_pose = "raise"
        elif idx == 1:
            lean = 8
            leg_l = (-10, 58)
            leg_r = (11, 58)
            sword_p0 = (38, 30)
            sword_p1 = (61, 44)
            arm_pose = "slash"
            slash_fx = ("arc_heavy", 0)
        else:
            lean = 5
            sword_p0 = (35, 38)
            sword_p1 = (56, 49)
    elif anim == "special_ranged":
        if idx == 0:
            lean = -4
            sword_p0 = (23, 30)
            sword_p1 = (10, 14)
            aura = True
        elif idx == 1:
            lean = 6
            sword_p0 = (38, 32)
            sword_p1 = (58, 28)
            arm_pose = "thrust"
            slash_fx = ("crescent", 0)
            aura = True
        else:
            lean = 3
            sword_p0 = (35, 33)
            sword_p1 = (52, 32)
    elif anim == "special_dash":
        lean = 10 if idx >= 1 else -4
        leg_l = (-14, 58) if idx >= 1 else (-6, 58)
        leg_r = (10, 58) if idx >= 1 else (6, 58)
        bob = 3
        aura = True
        if idx == 0:
            sword_p0 = (22, 35)
            sword_p1 = (8, 36)
        elif idx == 1:
            sword_p0 = (38, 33)
            sword_p1 = (62, 32)
            slash_fx = ("dash_slash", 0)
        else:
            sword_p0 = (36, 35)
            sword_p1 = (58, 22)
            slash_fx = ("arc_heavy", 1)
    elif anim == "special_up":
        aura = True
        if idx == 0:
            crouch = 9
            sword_p0 = (26, 40)
            sword_p1 = (12, 46)
        elif idx == 1:
            bob = -7
            leg_l = (-5, 48)
            leg_r = (6, 43)
            sword_p0 = (36, 22)
            sword_p1 = (44, 2)
            slash_fx = ("rising_arc", 0)
        else:
            bob = -5
            leg_l = (-4, 50)
            leg_r = (6, 47)
            sword_p0 = (34, 26)
            sword_p1 = (50, 8)
    elif anim == "super":
        aura = True
        if idx == 0:
            lean = -5
            sword_p0 = (28, 22)
            sword_p1 = (18, 4)
            slash_fx = ("super_ring", 0)
        elif idx == 1:
            lean = 8
            sword_p0 = (36, 30)
            sword_p1 = (62, 20)
            slash_fx = ("arc_heavy", 0)
        elif idx == 2:
            lean = 9
            sword_p0 = (38, 34)
            sword_p1 = (62, 44)
            slash_fx = ("super_burst", 0)
        else:
            lean = 6
            sword_p0 = (36, 24)
            sword_p1 = (58, 6)
            slash_fx = ("super_ring", 1)
    elif anim == "hitstun":
        lean = -7 if idx == 0 else -5
        bob = 2
        sword_p0 = (20, 38)
        sword_p1 = (8, 46)
        ribbon_dy = -3
    elif anim == "knockdown":
        knockdown = True
    elif anim == "victory":
        bob = 0 if idx == 0 else -1
        sword_p0 = (34, 26 + bob)
        sword_p1 = (38, 5 + bob)
        ribbon_dy = -2 if idx == 0 else 2
        aura = True

    if knockdown:
        if idx == 0:
            # falling back
            d.rectangle((14, 42, 46, 52), fill=ROBE_W)
            d.rectangle((18, 44, 42, 49), fill=JADE)
            d.ellipse((10, 38, 20, 48), fill=SKIN)
            d.rectangle((10, 37, 19, 42), fill=HAIR)
            _draw_thick_line(d, (36, 48), (52, 54), BOOT, 4)
            _draw_thick_line(d, (26, 46), (48, 38), BLADE_GLOW, 2)
        else:
            # lying flat
            d.rectangle((14, 51, 49, 57), fill=ROBE_W)
            d.rectangle((22, 51, 44, 56), fill=JADE)
            d.ellipse((9, 49, 19, 57), fill=SKIN)
            d.rectangle((8, 48, 17, 53), fill=HAIR)
            d.rectangle((46, 52, 54, 57), fill=BOOT)
            _draw_thick_line(d, (20, 58), (52, 58), BLADE_DARK, 2)
    else:
        hy = hip_y + bob + crouch
        tx = cx + lean
        sh_y = hy - 14
        head_y = sh_y - 9

        # Optional spirit aura is rendered dynamically by the engine shader
        if aura:
            pass

        # Back flowing hair ribbon
        rx0, ry0 = tx - 3, head_y + 2
        _draw_thick_line(d, (rx0, ry0), (rx0 - 11, ry0 + 3 + ribbon_dy), JADE_HI, 3)
        _draw_thick_line(d, (rx0 - 11, ry0 + 3 + ribbon_dy), (rx0 - 18, ry0 + 1 + ribbon_dy), BLADE_GLOW, 2)

        # Back flowing robe tail
        d.polygon([
            (tx - 6, hy - 2),
            (tx - 14 - lean // 2, 54),
            (tx - 4, 55),
            (tx + 2, hy + 2),
        ], fill=ROBE_SH)

        # Legs & boots
        _draw_thick_line(d, (cx - 3, hy), (cx + leg_l[0], leg_l[1] - 4), ROBE_SH, 5)
        _draw_thick_line(d, (cx + 3, hy), (cx + leg_r[0], leg_r[1] - 4), ROBE_W, 5)
        d.rectangle((cx + leg_l[0] - 3, leg_l[1] - 4, cx + leg_l[0] + 4, leg_l[1] + 1), fill=BOOT)
        d.rectangle((cx + leg_r[0] - 3, leg_r[1] - 4, cx + leg_r[0] + 5, leg_r[1] + 1), fill=BOOT)

        # Skirt / lower robe panels
        d.polygon([
            (cx - 7, hy - 2),
            (cx + 7, hy - 2),
            (cx + 9, hy + 10 - crouch // 2),
            (cx - 9, hy + 10 - crouch // 2),
        ], fill=ROBE_W)
        d.polygon([
            (cx - 5, hy),
            (cx + 2, hy),
            (cx + 1, hy + 10 - crouch // 2),
            (cx - 7, hy + 10 - crouch // 2),
        ], fill=JADE)

        # Torso (jade & white cross-collar Xianxia tunic)
        d.polygon([
            (tx - 7, sh_y),
            (tx + 7, sh_y),
            (cx + 6, hy),
            (cx - 6, hy),
        ], fill=ROBE_W)
        d.polygon([
            (tx - 7, sh_y),
            (tx + 1, sh_y),
            (cx + 3, hy),
            (cx - 6, hy),
        ], fill=JADE)
        d.line([(tx + 1, sh_y), (cx - 1, hy - 3)], fill=JADE_DK, width=2)
        d.line([(tx + 4, sh_y), (cx + 2, hy - 4)], fill=GOLD, width=1)
        # Sash belt
        d.rectangle((cx - 7, hy - 3, cx + 7, hy + 1), fill=SASH)
        d.rectangle((cx - 2, hy - 3, cx + 2, hy + 1), fill=GOLD)

        # Head + hair + eyes
        d.ellipse((tx - 5, head_y - 3, tx + 6, head_y + 8), fill=SKIN)
        d.rectangle((tx - 5, head_y + 4, tx - 1, head_y + 7), fill=SKIN_SH)
        d.polygon([
            (tx - 6, head_y + 2),
            (tx - 5, head_y - 5),
            (tx + 6, head_y - 5),
            (tx + 7, head_y + 1),
            (tx + 2, head_y - 1),
            (tx - 2, head_y + 1),
        ], fill=HAIR)
        d.line([(tx - 3, head_y - 4), (tx + 3, head_y - 4)], fill=HAIR_HI, width=1)
        # Hair topknot + jade pin
        d.rectangle((tx - 4, head_y - 8, tx + 2, head_y - 4), fill=HAIR)
        d.line([(tx - 6, head_y - 6), (tx + 4, head_y - 6)], fill=GOLD, width=1)
        # Sharp eyes
        d.point((tx + 2, head_y + 3), fill=(18, 22, 34, 255))
        d.point((tx + 4, head_y + 3), fill=(18, 22, 34, 255))

        # Arms
        if arm_pose == "guard":
            _draw_thick_line(d, (tx + 3, sh_y + 2), (tx + 10, sh_y + 6), JADE_HI, 4)
            _draw_thick_line(d, (tx - 2, sh_y + 3), (tx + 9, sh_y + 1), ROBE_W, 4)
        elif arm_pose in ("thrust", "slash"):
            _draw_thick_line(d, (tx + 2, sh_y + 2), (sword_p0[0], sword_p0[1]), ROBE_W, 4)
            _draw_thick_line(d, (tx - 4, sh_y + 3), (tx - 10, sh_y + 9), JADE, 4)
        elif arm_pose == "raise":
            _draw_thick_line(d, (tx + 2, sh_y + 2), (sword_p0[0], sword_p0[1]), ROBE_W, 4)
        else:
            _draw_thick_line(d, (tx + 2, sh_y + 2), (sword_p0[0], sword_p0[1]), ROBE_W, 4)
            _draw_thick_line(d, (tx - 4, sh_y + 2), (tx - 9, sh_y + 10), JADE, 4)

        # Spirit sword hilt + glowing blade
        _draw_thick_line(d, sword_p0, sword_p1, BLADE_GLOW, 4)
        _draw_thick_line(d, sword_p0, sword_p1, BLADE, 2)
        d.ellipse((sword_p0[0] - 2, sword_p0[1] - 2, sword_p0[0] + 2, sword_p0[1] + 2), fill=GOLD)

    # Unified outer 1px outline is drawn dynamically by unified_character.gdshader (no double outline!)

    # Draw slash arcs / energy FX cleanly on top
    fx = Image.new("RGBA", (FRAME_W, FRAME_H), (0, 0, 0, 0))
    fd = ImageDraw.Draw(fx)
    if slash_fx:
        kind, sub = slash_fx
        if kind == "thrust":
            fd.polygon([(38, 25), (63, 29), (38, 33)], fill=(78, 242, 210, 220))
            fd.line([(40, 29), (63, 29)], fill=(255, 255, 255, 255), width=2)
        elif kind == "low_slash":
            fd.polygon([(34, 46), (63, 52), (34, 56)], fill=(78, 242, 210, 215))
            fd.line([(36, 51), (62, 52)], fill=(255, 255, 255, 255), width=1)
        elif kind == "arc_heavy":
            fd.arc((22, 6, 62, 54), start=280, end=65, fill=(78, 242, 210, 235), width=6)
            fd.arc((25, 9, 60, 51), start=285, end=60, fill=(240, 255, 252, 255), width=2)
        elif kind == "arc_down":
            fd.arc((20, 10, 62, 52), start=295, end=75, fill=(78, 242, 210, 230), width=5)
            fd.arc((24, 14, 58, 48), start=300, end=68, fill=(255, 255, 255, 255), width=2)
        elif kind == "crescent":
            fd.arc((36, 12, 63, 46), start=280, end=80, fill=(78, 242, 210, 245), width=6)
            fd.arc((40, 15, 62, 43), start=290, end=70, fill=(255, 255, 255, 255), width=2)
        elif kind == "dash_slash":
            for y in (22, 30, 38):
                fd.line([(4, y), (30, y)], fill=(78, 242, 210, 180), width=2)
            fd.polygon([(34, 24), (63, 32), (34, 40)], fill=(180, 255, 245, 235))
        elif kind == "rising_arc":
            fd.arc((18, 2, 56, 52), start=250, end=40, fill=(135, 255, 238, 240), width=6)
            fd.arc((22, 5, 52, 48), start=260, end=30, fill=(255, 255, 255, 255), width=2)
        elif kind == "speed_lines":
            for y in (24, 34, 44):
                fd.line([(2, y), (22, y)], fill=(120, 245, 225, 190), width=2)
        elif kind == "guard_glow":
            fd.line([(42, 16), (42, 48)], fill=(120, 230, 255, 220), width=3)
            fd.line([(45, 20), (45, 44)], fill=(255, 255, 255, 200), width=1)
        elif kind == "super_ring":
            fd.ellipse((8, 4, 56, 58), outline=(78, 242, 210, 235), width=3)
            fd.ellipse((14, 10, 50, 52), outline=(255, 255, 255, 210), width=1)
        elif kind == "super_burst":
            for ang in (-35, -12, 10, 32):
                rad = math.radians(ang)
                x1 = 34 + math.cos(rad) * 29
                y1 = 30 + math.sin(rad) * 24
                fd.line([(30, 30), (x1, y1)], fill=(78, 242, 210, 240), width=3)
                fd.line([(32, 30), (x1, y1)], fill=(255, 255, 255, 255), width=1)

    img.alpha_composite(fg)
    img.alpha_composite(fx)
    return img


def _draw_iron_striker_frame(anim: str, idx: int) -> Image.Image:
    img = Image.new("RGBA", (FRAME_W, FRAME_H), CHROMA_GREEN + (255,))
    fg = Image.new("RGBA", (FRAME_W, FRAME_H), (0, 0, 0, 0))
    d = ImageDraw.Draw(fg)

    # Palette (Cyber wasteland gunmetal, safety-orange exo-armor, glowing amber visor/plasma)
    STEEL = (84, 92, 110, 255)
    STEEL_DK = (48, 52, 66, 255)
    STEEL_HI = (142, 152, 174, 255)
    ORANGE = (232, 118, 36, 255)
    ORANGE_DK = (164, 68, 20, 255)
    ORANGE_HI = (255, 172, 74, 255)
    VISOR = (255, 216, 72, 255)
    CORE = (255, 143, 50, 255)
    CORE_HOT = (255, 244, 180, 255)
    HYD = (118, 128, 146, 255)

    cx = 30
    hip_y = 41
    lean = 0
    bob = 0
    crouch = 0
    leg_l = (-8, 58)
    leg_r = (8, 58)
    fist_l = (20, 32)
    fist_r = (40, 33)
    fist_fx = None
    aura = False
    knockdown = False

    if anim == "idle":
        bob = [0, 1, 2, 1][idx]
        fist_l = (20, 32 + bob)
        fist_r = (41, 30 + bob)
    elif anim == "walk":
        lean = 2
        sw = [-9, -3, 9, 3][idx]
        leg_l = (-sw, 58 - (2 if idx in (1, 3) else 0))
        leg_r = (sw, 58 - (2 if idx in (0, 2) else 0))
        bob = [0, -1, 1, -1][idx]
        fist_l = (20, 31 + bob)
        fist_r = (41, 32 + bob)
    elif anim == "jump":
        bob = -4 if idx == 0 else -6
        leg_l = (-9, 50)
        leg_r = (8, 47)
        fist_l = (22, 28 + bob)
        fist_r = (40, 26 + bob)
    elif anim == "crouch":
        crouch = 11 if idx == 1 else 6
        leg_l = (-10, 58)
        leg_r = (11, 58)
        fist_l = (21, 37 + crouch // 2)
        fist_r = (42, 37 + crouch // 2)
    elif anim == "dash":
        lean = 9
        leg_l = (-13, 56)
        leg_r = (8, 56)
        bob = 2
        fist_l = (26, 33)
        fist_r = (48, 32)
        fist_fx = ("jet_back", 0)
    elif anim == "guard":
        lean = -2
        crouch = 3
        fist_l = (37, 26)
        fist_r = (41, 32)
        fist_fx = ("shield", idx)
    elif anim == "light":
        if idx == 0:
            fist_l = (18, 30)
            fist_r = (35, 32)
        elif idx == 1:
            lean = 5
            fist_l = (20, 34)
            fist_r = (55, 29)
            fist_fx = ("jab_pop", 0)
        else:
            lean = 2
            fist_r = (46, 31)
    elif anim == "crouch_light":
        crouch = 10
        leg_l = (-10, 58)
        leg_r = (14 if idx == 1 else 10, 58)
        fist_l = (22, 42)
        fist_r = (44, 42)
        if idx == 1:
            fist_fx = ("low_kick", 0)
    elif anim == "air_attack":
        bob = -4
        leg_l = (-8, 50)
        leg_r = (8, 48)
        if idx == 0:
            fist_r = (38, 18)
        else:
            fist_r = (53, 42)
            fist_fx = ("slam_pop", 0)
    elif anim == "heavy":
        if idx == 0:
            lean = -6
            fist_r = (16, 16)
            fist_l = (24, 30)
            aura = True
        elif idx == 1:
            lean = 9
            leg_l = (-11, 58)
            leg_r = (12, 58)
            fist_r = (57, 34)
            fist_fx = ("hammer_blast", 0)
        else:
            lean = 6
            fist_r = (50, 38)
    elif anim == "special_ranged":
        aura = True
        if idx == 0:
            lean = -3
            fist_l = (32, 29)
            fist_r = (38, 33)
        elif idx == 1:
            lean = 5
            fist_l = (46, 28)
            fist_r = (49, 32)
            fist_fx = ("plasma_orb", 0)
        else:
            lean = 2
            fist_r = (44, 31)
    elif anim == "special_dash":
        aura = True
        lean = 10 if idx >= 1 else -4
        leg_l = (-14, 58) if idx >= 1 else (-8, 58)
        leg_r = (11, 58) if idx >= 1 else (8, 58)
        fist_r = (55, 31) if idx >= 1 else (36, 33)
        if idx >= 1:
            fist_fx = ("jet_charge", 0)
    elif anim == "special_up":
        aura = True
        if idx == 0:
            crouch = 9
            fist_r = (36, 44)
        elif idx == 1:
            bob = -7
            leg_l = (-6, 48)
            leg_r = (8, 43)
            fist_r = (44, 9)
            fist_fx = ("upper_blast", 0)
        else:
            bob = -5
            fist_r = (42, 16)
    elif anim == "super":
        aura = True
        if idx == 0:
            lean = -6
            fist_r = (18, 22)
            fist_fx = ("super_charge", 0)
        elif idx == 1:
            lean = 9
            fist_r = (57, 29)
            fist_fx = ("hammer_blast", 0)
        elif idx == 2:
            lean = 10
            fist_r = (59, 32)
            fist_fx = ("super_blast", 0)
        else:
            lean = 6
            fist_r = (50, 34)
    elif anim == "hitstun":
        lean = -7 if idx == 0 else -4
        bob = 2
        fist_l = (16, 36)
        fist_r = (33, 38)
    elif anim == "knockdown":
        knockdown = True
    elif anim == "victory":
        bob = 0 if idx == 0 else -1
        fist_l = (18, 12 + bob)
        fist_r = (44, 12 + bob)
        aura = True

    if knockdown:
        if idx == 0:
            d.rectangle((14, 38, 46, 52), fill=STEEL)
            d.rectangle((22, 39, 40, 48), fill=ORANGE)
            d.rectangle((10, 36, 20, 46), fill=STEEL_DK)
            d.rectangle((12, 39, 18, 42), fill=VISOR)
            d.rectangle((44, 48, 56, 56), fill=STEEL_DK)
        else:
            d.rectangle((12, 48, 48, 57), fill=STEEL)
            d.rectangle((20, 48, 38, 55), fill=ORANGE)
            d.rectangle((7, 48, 17, 56), fill=STEEL_DK)
            d.rectangle((9, 51, 15, 53), fill=VISOR)
            d.rectangle((45, 50, 56, 57), fill=STEEL_DK)
    else:
        hy = hip_y + bob + crouch
        tx = cx + lean
        sh_y = hy - 16
        head_y = sh_y - 7

        if aura:
            pass

        # Back jetpack / steam vents
        d.rectangle((tx - 15, sh_y + 1, tx - 8, hy - 2), fill=STEEL_DK)
        d.rectangle((tx - 14, sh_y + 2, tx - 10, sh_y + 6), fill=ORANGE)

        # Heavy armored legs
        _draw_thick_line(d, (cx - 5, hy), (cx + leg_l[0], leg_l[1] - 5), STEEL_DK, 7)
        _draw_thick_line(d, (cx + 5, hy), (cx + leg_r[0], leg_r[1] - 5), STEEL, 7)
        # Knee pads
        d.rectangle((cx + leg_r[0] - 2, (hy + leg_r[1]) // 2 - 2, cx + leg_r[0] + 4, (hy + leg_r[1]) // 2 + 2), fill=ORANGE)
        # Heavy boots
        d.rectangle((cx + leg_l[0] - 5, leg_l[1] - 5, cx + leg_l[0] + 6, leg_l[1] + 2), fill=STEEL_DK)
        d.rectangle((cx + leg_r[0] - 5, leg_r[1] - 5, cx + leg_r[0] + 7, leg_r[1] + 2), fill=STEEL_HI)
        d.rectangle((cx + leg_r[0] + 1, leg_r[1] - 2, cx + leg_r[0] + 7, leg_r[1] + 1), fill=ORANGE)

        # Broad cyber torso + chest reactor core
        d.polygon([
            (tx - 11, sh_y),
            (tx + 12, sh_y),
            (cx + 8, hy),
            (cx - 8, hy),
        ], fill=STEEL)
        d.rectangle((tx - 10, sh_y + 2, tx + 10, sh_y + 10), fill=ORANGE)
        d.rectangle((tx - 9, sh_y + 2, tx + 9, sh_y + 4), fill=ORANGE_HI)
        d.rectangle((tx - 2, sh_y + 4, tx + 4, sh_y + 9), fill=CORE_HOT)
        d.rectangle((tx - 1, sh_y + 5, tx + 3, sh_y + 8), fill=CORE)
        # Waist belt
        d.rectangle((cx - 9, hy - 3, cx + 9, hy + 2), fill=STEEL_DK)
        d.rectangle((cx - 3, hy - 2, cx + 4, hy + 1), fill=ORANGE_HI)

        # Massive shoulder pauldrons
        d.ellipse((tx - 16, sh_y - 3, tx - 5, sh_y + 8), fill=STEEL_HI)
        d.ellipse((tx - 14, sh_y - 1, tx - 7, sh_y + 6), fill=ORANGE_DK)
        d.ellipse((tx + 5, sh_y - 4, tx + 17, sh_y + 8), fill=ORANGE)
        d.line([(tx + 7, sh_y - 2), (tx + 14, sh_y - 2)], fill=ORANGE_HI, width=2)

        # Armored helmet + glowing amber visor
        d.rectangle((tx - 6, head_y - 4, tx + 7, head_y + 7), fill=STEEL_HI)
        d.rectangle((tx - 5, head_y - 3, tx + 6, head_y + 1), fill=STEEL)
        d.rectangle((tx - 1, head_y + 1, tx + 7, head_y + 4), fill=VISOR)
        d.line([(tx + 1, head_y + 2), (tx + 6, head_y + 2)], fill=CORE_HOT, width=1)
        d.rectangle((tx - 6, head_y - 6, tx - 2, head_y - 3), fill=ORANGE)

        # Hydraulic arms + oversized plasma gauntlets
        _draw_thick_line(d, (tx - 9, sh_y + 4), fist_l, HYD, 5)
        d.ellipse((fist_l[0] - 5, fist_l[1] - 5, fist_l[0] + 5, fist_l[1] + 5), fill=STEEL_DK)
        d.rectangle((fist_l[0] - 2, fist_l[1] - 2, fist_l[0] + 3, fist_l[1] + 2), fill=ORANGE)

        _draw_thick_line(d, (tx + 9, sh_y + 4), fist_r, HYD, 6)
        d.ellipse((fist_r[0] - 7, fist_r[1] - 6, fist_r[0] + 7, fist_r[1] + 6), fill=ORANGE)
        d.ellipse((fist_r[0] - 4, fist_r[1] - 3, fist_r[0] + 5, fist_r[1] + 3), fill=ORANGE_HI)
        d.rectangle((fist_r[0] + 1, fist_r[1] - 2, fist_r[0] + 6, fist_r[1] + 2), fill=CORE_HOT)

    # Unified outer 1px outline is drawn dynamically by unified_character.gdshader (no double outline!)

    fx = Image.new("RGBA", (FRAME_W, FRAME_H), (0, 0, 0, 0))
    fd = ImageDraw.Draw(fx)
    if fist_fx:
        kind, sub = fist_fx
        if kind == "jab_pop":
            fd.ellipse((50, 22, 63, 36), fill=(255, 178, 72, 225))
            fd.ellipse((54, 25, 61, 33), fill=(255, 250, 210, 255))
        elif kind == "low_kick":
            fd.polygon([(38, 46), (62, 54), (38, 58)], fill=(255, 143, 50, 220))
        elif kind == "slam_pop":
            fd.ellipse((44, 34, 63, 52), fill=(255, 143, 50, 230))
        elif kind == "hammer_blast":
            fd.ellipse((42, 16, 63, 50), fill=(255, 143, 50, 235))
            fd.ellipse((47, 22, 61, 44), fill=(255, 232, 150, 255))
        elif kind == "plasma_orb":
            fd.ellipse((45, 19, 63, 39), fill=(255, 143, 50, 230))
            fd.ellipse((49, 23, 59, 35), fill=(255, 245, 185, 255))
        elif kind == "jet_back":
            fd.polygon([(2, 28), (18, 22), (18, 36)], fill=(255, 172, 74, 225))
            fd.polygon([(8, 29), (18, 25), (18, 33)], fill=(255, 248, 200, 255))
        elif kind == "jet_charge":
            fd.polygon([(0, 26), (18, 20), (18, 40)], fill=(255, 143, 50, 235))
            fd.ellipse((44, 20, 63, 42), fill=(255, 190, 88, 235))
        elif kind == "upper_blast":
            fd.polygon([(34, 36), (44, 2), (56, 36)], fill=(255, 170, 64, 230))
            fd.line([(44, 34), (44, 4)], fill=(255, 248, 200, 255), width=3)
        elif kind == "shield":
            fd.line([(46, 14), (46, 48)], fill=(255, 192, 92, 235), width=4)
            fd.line([(49, 18), (49, 44)], fill=(255, 250, 220, 220), width=1)
        elif kind == "super_charge":
            fd.ellipse((4, 6, 54, 56), outline=(255, 143, 50, 240), width=3)
            fd.ellipse((10, 12, 48, 50), outline=(255, 244, 180, 220), width=1)
        elif kind == "super_blast":
            fd.polygon([(0, 28), (18, 16), (18, 46)], fill=(255, 120, 40, 235))
            fd.ellipse((38, 10, 63, 54), fill=(255, 168, 60, 240))
            fd.ellipse((44, 18, 62, 46), fill=(255, 250, 205, 255))

    img.alpha_composite(fg)
    img.alpha_composite(fx)
    return img


# ---------------------------------------------------------------------------
# Portraits (96x96 fallback when raw_assets/*_portrait.png not supplied)
# ---------------------------------------------------------------------------

def _gen_qingfeng_portrait(path: Path) -> None:
    w, h = 96, 96
    img = Image.new("RGBA", (w, h), (18, 24, 43, 255))
    d = ImageDraw.Draw(img)

    # Diagonal subtle energy aura backdrop
    for i in range(0, 96, 2):
        ratio = i / 96.0
        col = (
            int(18 + 20 * ratio),
            int(28 + 56 * (1.0 - abs(ratio - 0.5) * 1.4)),
            int(52 + 46 * (1.0 - abs(ratio - 0.5) * 1.2)),
            255,
        )
        d.line([(0, i), (w, i)], fill=col)

    # Glowing spirit sword diagonally behind shoulder
    _draw_thick_line(d, (16, 86), (82, 10), (78, 242, 210, 255), 8)
    _draw_thick_line(d, (16, 86), (82, 10), (225, 255, 250, 255), 3)

    fg = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    fd = ImageDraw.Draw(fg)

    # Robe shoulders
    fd.polygon([(12, 95), (26, 62), (48, 56), (72, 64), (86, 95)], fill=(230, 244, 242, 255))
    fd.polygon([(12, 95), (26, 62), (50, 56), (44, 95)], fill=(38, 162, 148, 255))
    fd.polygon([(38, 60), (50, 56), (62, 64), (48, 86)], fill=(18, 92, 92, 255))
    fd.line([(36, 62), (49, 86)], fill=(242, 206, 98, 255), width=2)
    fd.line([(60, 62), (48, 86)], fill=(112, 232, 210, 255), width=2)

    # Neck & jaw
    fd.rectangle((40, 48, 55, 62), fill=(214, 174, 142, 255))
    fd.polygon([(34, 24), (61, 24), (63, 45), (54, 55), (42, 55), (33, 44)], fill=(244, 210, 178, 255))
    fd.polygon([(33, 28), (40, 28), (40, 53), (33, 44)], fill=(214, 174, 142, 255))

    # Hair + flowing ribbon
    fd.polygon([(14, 34), (32, 24), (30, 32), (8, 42)], fill=(78, 242, 210, 255))
    fd.polygon([(26, 20), (35, 10), (62, 11), (68, 24), (64, 38), (58, 26), (45, 29), (34, 25), (32, 42), (24, 36)], fill=(26, 30, 50, 255))
    fd.polygon([(34, 11), (56, 12), (50, 18), (34, 18)], fill=(66, 86, 128, 255))
    # Topknot & hairpin
    fd.rectangle((37, 4, 52, 13), fill=(26, 30, 50, 255))
    fd.line([(29, 8), (60, 8)], fill=(242, 206, 98, 255), width=2)

    # Confident sharp eyes + brows + subtle smile
    fd.line([(40, 33), (47, 35)], fill=(22, 24, 38, 255), width=2)
    fd.line([(53, 35), (60, 33)], fill=(22, 24, 38, 255), width=2)
    fd.rectangle((42, 37, 47, 40), fill=(24, 34, 54, 255))
    fd.rectangle((54, 37, 59, 40), fill=(24, 34, 54, 255))
    fd.point((45, 38), fill=(112, 248, 224, 255))
    fd.point((57, 38), fill=(112, 248, 224, 255))
    fd.line([(46, 48), (54, 47)], fill=(182, 122, 104, 255), width=1)

    fg = add_pixel_outline(fg, (12, 16, 28, 255))
    img.alpha_composite(fg)
    # Floating cyan motes
    for mx, my in ((18, 22), (76, 34), (24, 58), (74, 56), (64, 16)):
        d.rectangle((mx, my, mx + 2, my + 2), fill=(180, 255, 244, 255))
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)


def _gen_iron_striker_portrait(path: Path) -> None:
    w, h = 96, 96
    img = Image.new("RGBA", (w, h), (22, 25, 34, 255))
    d = ImageDraw.Draw(img)

    for i in range(0, 96, 2):
        ratio = i / 96.0
        col = (
            int(28 + 42 * (1.0 - abs(ratio - 0.55) * 1.4)),
            int(24 + 24 * (1.0 - abs(ratio - 0.55) * 1.4)),
            int(34 + 18 * (1.0 - ratio)),
            255,
        )
        d.line([(0, i), (w, i)], fill=col)

    # Diagonal hazard stripes in background corner
    for k in range(-20, 120, 14):
        d.line([(k, 0), (k - 40, 96)], fill=(48, 42, 46, 255), width=3)

    fg = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    fd = ImageDraw.Draw(fg)

    # Massive shoulder pauldrons & exo torso
    fd.polygon([(4, 95), (10, 56), (34, 48), (64, 48), (88, 56), (92, 95)], fill=(80, 88, 108, 255))
    fd.polygon([(8, 60), (28, 50), (32, 74), (8, 78)], fill=(232, 118, 36, 255))
    fd.polygon([(68, 50), (88, 60), (88, 78), (64, 74)], fill=(232, 118, 36, 255))
    fd.line([(12, 59), (26, 53)], fill=(255, 192, 100, 255), width=2)
    fd.line([(70, 53), (84, 59)], fill=(255, 192, 100, 255), width=2)
    # Chest armor + glowing core
    fd.polygon([(26, 62), (70, 62), (66, 95), (30, 95)], fill=(52, 56, 70, 255))
    fd.rectangle((38, 70, 58, 88), fill=(232, 118, 36, 255))
    fd.ellipse((42, 73, 54, 85), fill=(255, 236, 150, 255))
    fd.ellipse((45, 76, 51, 82), fill=(255, 143, 50, 255))

    # Armored helmet head facing slightly left
    fd.polygon([(28, 22), (40, 12), (60, 13), (68, 26), (66, 52), (54, 58), (36, 57), (27, 46)], fill=(122, 132, 154, 255))
    fd.polygon([(30, 24), (42, 14), (58, 15), (63, 25), (34, 28)], fill=(166, 176, 198, 255))
    fd.rectangle((56, 10, 65, 22), fill=(232, 118, 36, 255))
    # Jaw grille
    fd.rectangle((34, 44, 58, 56), fill=(48, 52, 66, 255))
    for gx in (38, 44, 50, 54):
        fd.line([(gx, 46), (gx, 54)], fill=(108, 116, 134, 255), width=2)
    # Glowing amber visor
    fd.polygon([(28, 30), (58, 31), (56, 40), (29, 39)], fill=(255, 152, 36, 255))
    fd.polygon([(30, 32), (54, 33), (52, 37), (31, 36)], fill=(255, 244, 176, 255))

    # Raised heavy gauntlet edge on lower left
    fd.polygon([(4, 70), (26, 68), (28, 95), (2, 95)], fill=(232, 118, 36, 255))
    fd.rectangle((8, 74, 22, 82), fill=(255, 232, 148, 255))

    fg = add_pixel_outline(fg, (14, 14, 20, 255))
    img.alpha_composite(fg)
    # Floating sparks
    for mx, my in ((18, 28), (78, 24), (72, 46), (22, 48)):
        d.rectangle((mx, my, mx + 2, my + 2), fill=(255, 200, 96, 255))
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)


# ---------------------------------------------------------------------------
# Stage Assets: Rift Shrine (480x270)
# ---------------------------------------------------------------------------

def _gen_rift_shrine_bg_far(path: Path) -> None:
    w, h = STAGE_W, STAGE_H
    img = Image.new("RGBA", (w, h), (16, 14, 34, 255))
    d = ImageDraw.Draw(img)
    rng = random.Random(42)

    # Twilight indigo -> violet -> magenta-horizon gradient (banded for crisp pixel feel)
    for y in range(h):
        band = (y // 4) * 4
        t = band / float(h)
        if t < 0.55:
            u = t / 0.55
            r = int(14 + 34 * u)
            g = int(12 + 16 * u)
            b = int(38 + 52 * u)
        else:
            u = (t - 0.55) / 0.45
            r = int(48 + 46 * u)
            g = int(28 + 18 * u)
            b = int(90 - 22 * u)
        d.line([(0, y), (w, y)], fill=(r, g, b, 255))

    # Crisp pixel stars
    for _ in range(110):
        sx = rng.randint(0, w - 1)
        sy = rng.randint(0, 165)
        col = rng.choice([(220, 232, 255, 255), (140, 240, 255, 255), (255, 190, 240, 255)])
        d.point((sx, sy), fill=col)
        if rng.random() < 0.14:
            d.rectangle((sx, sy, sx + 1, sy + 1), fill=col)

    # Vertical glowing dimensional rift tear in sky center
    cx = STAGE_W // 2
    for y in range(14, 208, 2):
        sway = math.sin(y * 0.06) * 8.0 + math.sin(y * 0.13) * 3.0
        half_w = int(6 + 18 * math.sin(min(1.0, (y - 14) / 194.0) * math.pi))
        rx = int(cx + sway)
        d.line([(rx - half_w - 14, y), (rx + half_w + 14, y)], fill=(96, 48, 148, 95), width=2)
        d.line([(rx - half_w - 6, y), (rx + half_w + 6, y)], fill=(255, 85, 163, 145), width=2)
        d.line([(rx - half_w, y), (rx + half_w, y)], fill=(78, 242, 210, 210), width=2)
        inner = max(2, half_w // 2)
        d.line([(rx - inner, y), (rx + inner, y)], fill=(238, 255, 252, 255), width=2)

    # Cracked sky lightning branches from rift
    for side in (-1, 1):
        for y0 in (52, 96, 138):
            px, py = cx, y0
            for _ in range(6):
                nx = px + side * rng.randint(10, 22)
                ny = py + rng.randint(-12, 12)
                d.line([(px, py), (nx, ny)], fill=(182, 128, 255, 180), width=1)
                px, py = nx, ny

    # Distant floating monolith islands
    islands = [
        (46, 98, 56, 20),
        (382, 86, 62, 22),
        (132, 134, 42, 16),
        (316, 126, 46, 16),
    ]
    for ix, iy, iw, ih in islands:
        d.polygon([
            (ix, iy),
            (ix + iw, iy),
            (ix + iw - 10, iy + ih),
            (ix + iw // 2, iy + ih + 14),
            (ix + 10, iy + ih),
        ], fill=(32, 26, 56, 255))
        d.line([(ix, iy), (ix + iw, iy)], fill=(96, 86, 142, 255), width=2)
        # tiny neon conduit on island
        d.line([(ix + iw // 2, iy), (ix + iw // 2, iy + ih + 4)], fill=(78, 242, 210, 175), width=1)

    # Distant mountain/ruin silhouette horizon
    pts = [(0, 228), (0, 188), (44, 170), (92, 184), (144, 164), (192, 192), (240, 178), (294, 194), (344, 162), (398, 182), (440, 168), (480, 186), (480, 228)]
    d.polygon(pts, fill=(24, 20, 44, 255))
    # Subtle glowing horizon fog band
    for y in range(204, 236):
        alpha = int(45 * (1.0 - abs(y - 222) / 18.0))
        d.line([(0, y), (w, y)], fill=(128, 72, 184, max(0, alpha)))

    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)


def _gen_rift_shrine_bg_mid(path: Path) -> None:
    """Mid-layer parallax: ancient stone torii gates intertwined with cyber neon conduits."""
    w, h = STAGE_W, STAGE_H
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    STONE = (48, 42, 68, 255)
    STONE_HI = (82, 74, 114, 255)
    STONE_DK = (28, 24, 42, 255)
    NEON_C = (78, 242, 210, 255)
    NEON_M = (255, 85, 163, 255)
    LANTERN = (255, 196, 98, 255)

    # Grand center-back Torii gate framing the dimensional rift
    d.rectangle((164, 102, 180, 236), fill=STONE)
    d.rectangle((300, 102, 316, 236), fill=STONE)
    d.rectangle((164, 102, 168, 236), fill=STONE_HI)
    d.rectangle((312, 102, 316, 236), fill=STONE_HI)
    # Cross beams
    d.rectangle((132, 92, 348, 106), fill=STONE_DK)
    d.rectangle((132, 86, 348, 94), fill=STONE_HI)
    d.rectangle((146, 120, 334, 130), fill=STONE)
    # Cyber neon conduits running along torii pillars
    d.line([(172, 106), (172, 234)], fill=NEON_C, width=2)
    d.line([(308, 106), (308, 234)], fill=NEON_C, width=2)
    d.line([(148, 125), (332, 125)], fill=NEON_M, width=2)
    # Center plaque
    d.rectangle((230, 104, 250, 124), fill=STONE_DK)
    d.rectangle((233, 107, 247, 121), outline=NEON_C, width=1)

    # Side broken pillars + floating stone lanterns
    for px, top_y in ((52, 122), (408, 118)):
        d.rectangle((px, top_y, px + 22, 236), fill=STONE)
        d.rectangle((px, top_y, px + 5, 236), fill=STONE_HI)
        d.line([(px + 11, top_y + 8), (px + 11, 232)], fill=NEON_M, width=2)
        d.rectangle((px - 4, top_y - 6, px + 26, top_y + 2), fill=STONE_HI)

    # Shrine lanterns glowing gently along back edge
    for lx in (110, 198, 282, 370):
        d.rectangle((lx - 4, 200, lx + 4, 236), fill=STONE_DK)
        d.rectangle((lx - 7, 192, lx + 7, 202), fill=STONE)
        d.rectangle((lx - 4, 194, lx + 4, 200), fill=LANTERN)
        d.polygon([(lx - 9, 192), (lx, 184), (lx + 9, 192)], fill=STONE_HI)

    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)


def _gen_rift_shrine_floor(path: Path) -> None:
    """Ground platform band aligned to floor_y = 236."""
    w, h = STAGE_W, STAGE_H
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # Perspective stone terrace starting slightly behind floor_y=236
    d.rectangle((0, 228, w, h), fill=(30, 26, 48, 255))
    d.rectangle((0, 228, w, 233), fill=(72, 64, 112, 255))
    d.line([(0, 236), (w, 236)], fill=(120, 240, 225, 255), width=2)

    # Tiled stone slabs with glowing rift seams
    for x in range(0, w, 32):
        d.line([(x, 236), (x - 10, h)], fill=(48, 44, 78, 255), width=2)
        if x % 96 == 0:
            d.line([(x, 236), (x - 10, h)], fill=(78, 242, 210, 145), width=1)
    # Foreground cyber conduit strip
    d.rectangle((0, 250, w, 254), fill=(24, 18, 40, 255))
    d.line([(0, 252), (w, 252)], fill=(255, 85, 163, 210), width=2)
    # Alternating tile highlights
    for x in range(16, w, 64):
        d.rectangle((x, 240, x + 22, 246), fill=(42, 36, 68, 255))
        d.rectangle((x + 2, 258, x + 28, 265), fill=(38, 32, 62, 255))

    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)


def _hex_to_rgb(hex_str: str, fallback: tuple[int, int, int] = (255, 85, 163)) -> tuple[int, int, int]:
    s = hex_str.strip().lstrip("#")
    if len(s) == 6:
        try:
            return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))
        except ValueError:
            pass
    return fallback


def _lerp_rgb(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    t = max(0.0, min(1.0, t))
    return (
        int(round(a[0] + (b[0] - a[0]) * t)),
        int(round(a[1] + (b[1] - a[1]) * t)),
        int(round(a[2] + (b[2] - a[2]) * t)),
    )


def _gen_stage_props_tinted(
    path: Path,
    pickup_rgb: tuple[int, int, int] = (78, 242, 210),
    wall_rgb: tuple[int, int, int] = (91, 231, 255),
    hazard_rgb: tuple[int, int, int] = (255, 85, 163),
) -> None:
    """Atlas of stage props (96x32): 0=Pickup Orb, 1=Bounce Wall Node, 2=Hazard Warning Glyph."""
    img = Image.new("RGBA", (96, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    p_hi = _lerp_rgb(pickup_rgb, (255, 255, 255), 0.72)
    w_hi = _lerp_rgb(wall_rgb, (255, 255, 255), 0.72)
    h_hi = _lerp_rgb(hazard_rgb, (255, 240, 248), 0.72)

    # 0..31: Energy orb
    d.ellipse((3, 3, 28, 28), fill=pickup_rgb + (90,))
    d.ellipse((6, 6, 25, 25), fill=pickup_rgb + (235,))
    d.ellipse((10, 10, 21, 21), fill=p_hi + (255,))
    d.ellipse((12, 9, 16, 13), fill=(255, 255, 255, 255))
    # 32..63: Bounce node diamond
    d.polygon([(48, 1), (63, 16), (48, 31), (33, 16)], fill=wall_rgb + (130,))
    d.polygon([(48, 4), (60, 16), (48, 28), (36, 16)], fill=wall_rgb + (240,))
    d.polygon([(48, 9), (55, 16), (48, 23), (41, 16)], fill=w_hi + (255,))
    # 64..95: Hazard warning rune/glyph
    d.ellipse((67, 5, 92, 27), fill=hazard_rgb + (50,), outline=hazard_rgb + (240,), width=2)
    d.ellipse((71, 9, 88, 23), outline=h_hi + (200,), width=1)
    d.polygon([(81, 6), (74, 17), (80, 17), (77, 26), (87, 14), (80, 14)], fill=h_hi + (255,))
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)


def _gen_rift_shrine_props(path: Path) -> None:
    _gen_stage_props_tinted(path)


def _gen_hazard_fx_sheet(
    path: Path,
    primary_rgb: tuple[int, int, int] = (255, 85, 163),
    secondary_rgb: tuple[int, int, int] = (123, 109, 255),
    seed: int = 2026,
) -> None:
    """Synthesize a crisp 4-frame 256x256 (4 x 64x256) pixel lightning/energy pillar sheet.
    Features outer plasma aura, flickering jagged core bolt, branching secondary arcs,
    ground shockwave flare, and crisp pixel spark debris across 4 distinct frames."""
    fw, fh = 64, 256
    sheet = Image.new("RGBA", (fw * 4, fh), (0, 0, 0, 0))
    bright_rgb = _lerp_rgb(primary_rgb, (255, 255, 255), 0.78)
    arc_rgb = _lerp_rgb(secondary_rgb, (190, 248, 255), 0.55)

    for fi in range(4):
        rng = random.Random(seed + fi * 97)
        frame = Image.new("RGBA", (fw, fh), (0, 0, 0, 0))
        d = ImageDraw.Draw(frame)
        cx = fw // 2
        # Frame energy envelope: 0=strike slam, 1=peak roar, 2=forked surge, 3=dissipate
        core_w = [14, 20, 16, 8][fi]
        glow_w = [26, 32, 28, 18][fi]
        glow_alpha = [110, 135, 105, 65][fi]

        # Vertical soft stepped plasma glow column
        for band_w, col in (
            (glow_w, secondary_rgb + (glow_alpha // 2,)),
            (int(glow_w * 0.72), primary_rgb + (glow_alpha,)),
            (int(core_w * 0.75), primary_rgb + (210,)),
        ):
            d.rectangle((cx - band_w, 0, cx + band_w, fh - 10), fill=col)

        # Primary jagged lightning spine down the full column
        pts: list[tuple[int, int]] = [(cx + rng.randint(-3, 3), 0)]
        y = 0
        while y < fh - 14:
            y = min(fh - 12, y + rng.randint(14, 24))
            jitter = rng.randint(-12, 12) if fi != 3 else rng.randint(-16, 16)
            pts.append((max(10, min(fw - 10, cx + jitter)), y))
        # Outer colored bolt
        d.line(pts, fill=primary_rgb + (255,), width=max(4, core_w // 2 + 2))
        # Bright inner core bolt
        d.line(pts, fill=bright_rgb + (255,), width=max(2, core_w // 3))
        # Pure white-hot center wire
        if fi < 3:
            d.line(pts, fill=(255, 255, 255, 255), width=2 if fi == 1 else 1)

        # Branching secondary lightning forks
        branch_count = [4, 6, 5, 3][fi]
        for bi in range(branch_count):
            start_idx = rng.randint(1, max(1, len(pts) - 3))
            bx, by = pts[start_idx]
            side = -1 if (bi % 2 == 0) else 1
            bpts = [(bx, by)]
            for _ in range(rng.randint(2, 4)):
                bx = max(2, min(fw - 3, bx + side * rng.randint(6, 13)))
                by = min(fh - 10, by + rng.randint(10, 20))
                bpts.append((bx, by))
            d.line(bpts, fill=arc_rgb + (235,), width=2)
            d.line(bpts, fill=(255, 255, 255, 240), width=1)

        # Ground impact shockwave dome + jagged crater sparks
        flare_rx = [26, 31, 28, 22][fi]
        flare_ry = [14, 18, 15, 10][fi]
        d.ellipse((cx - flare_rx, fh - 12 - flare_ry, cx + flare_rx, fh - 4 + flare_ry // 2), fill=primary_rgb + (185 if fi < 3 else 110,))
        d.ellipse((cx - int(flare_rx * 0.62), fh - 10 - int(flare_ry * 0.62), cx + int(flare_rx * 0.62), fh - 4 + flare_ry // 3), fill=bright_rgb + (245,))
        d.ellipse((cx - int(flare_rx * 0.34), fh - 9 - int(flare_ry * 0.34), cx + int(flare_rx * 0.34), fh - 6 + flare_ry // 4), fill=(255, 255, 255, 255))

        # Horizontal electric ring arcs near ground
        if fi in (0, 1, 2):
            ring_rx = 22 + fi * 4
            d.arc((cx - ring_rx, fh - 26, cx + ring_rx, fh - 6), start=180, end=360, fill=arc_rgb + (230,), width=2)

        # Crisp pixel spark squares
        for _ in range(10 if fi < 3 else 6):
            sx = cx + rng.randint(-26, 26)
            sy = rng.randint(24, fh - 10)
            sz = rng.choice((2, 2, 3))
            scol = rng.choice(((255, 255, 255, 255), bright_rgb + (240,), arc_rgb + (230,)))
            d.rectangle((sx, sy, sx + sz, sy + sz), fill=scol)

        # Keep clean transparent border on left/right so stretched edges never smear
        for x_clear in (0, fw - 1):
            d.line([(x_clear, 0), (x_clear, fh - 1)], fill=(0, 0, 0, 0))
        sheet.paste(frame, (fi * fw, 0), frame)

    path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path)


def _remove_black_bg_for_vfx(img: Image.Image) -> Image.Image:
    """Convert black-background external VFX sprite to clean alpha using peak luminance."""
    rgba = img.convert("RGBA")
    px = rgba.load()
    w, h = rgba.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            lum = max(r, g, b)
            if lum <= 18:
                px[x, y] = (0, 0, 0, 0)
            elif lum < 96:
                na = int(min(255, (lum - 18) * 3.2))
                px[x, y] = (r, g, b, min(a, na))
    return rgba


# ---------------------------------------------------------------------------
# Build Pipelines
# ---------------------------------------------------------------------------

def _extract_grid_frames(sheet_path: Path, cols: int = 4, rows: int = 2) -> list[Image.Image]:
    """Smart projection-valley 4x2 grid slicer.
    Finds the clean horizontal row gap near h/2 and the 4 foreground X spans
    per row so wide weapon thrusts (e.g. sword tips crossing w/2) are NEVER clipped."""
    im = Image.open(sheet_path).convert("RGBA")
    key = detect_chroma_key(im)
    w, h = im.size
    rgb = im.convert("RGB")
    px = rgb.load()
    is_mag = (min(key[0], key[2]) - key[1]) > 80
    is_grn = (key[1] - max(key[0], key[2])) > 80

    def is_fg(x: int, y: int) -> bool:
        r, g, b = px[x, y]
        if is_mag:
            return (min(r, b) - g) <= 52
        if is_grn:
            return (g - max(r, b)) <= 52
        return (abs(r - key[0]) + abs(g - key[1]) + abs(b - key[2])) > 72

    if rows == 2:
        y_lo = int(h * 0.42)
        y_hi = int(h * 0.58)
        best_y = h // 2
        best_cnt = w + 1
        for y in range(y_lo, y_hi):
            c = sum(1 for x in range(0, w, 2) if is_fg(x, y))
            if c < best_cnt:
                best_cnt = c
                best_y = y
        row_ranges = [(0, best_y), (best_y, h)]
    else:
        rh = h // rows
        row_ranges = [(r * rh, (r + 1) * rh) for r in range(rows)]

    out: list[Image.Image] = []
    for (y0, y1) in row_ranges:
        active_x = []
        for x in range(w):
            has = False
            for y in range(y0, y1, 2):
                if is_fg(x, y):
                    has = True
                    break
            if has:
                active_x.append(x)
        # Merge contiguous spans with gaps < 14px (keeps detached energy sparks with their sprite)
        spans: list[tuple[int, int]] = []
        for x in active_x:
            if not spans or x - spans[-1][1] > 14:
                spans.append((x, x))
            else:
                spans[-1] = (spans[-1][0], x)
        # Drop tiny stray specks (< 20px wide)
        spans = [(s0, s1) for (s0, s1) in spans if (s1 - s0) >= 20]
        if len(spans) == cols:
            for (s0, s1) in spans:
                pad = 6
                cx0 = max(0, s0 - pad)
                cx1 = min(w, s1 + pad + 1)
                out.append(im.crop((cx0, y0, cx1, y1)))
        else:
            cw = w // cols
            for c in range(cols):
                out.append(im.crop((c * cw, y0, (c + 1) * cw, y1)))
    return out


def _maybe_import_google_flow_sheets(fighter_id: str) -> dict | None:
    """Auto-detect optional 4x2 Google Flow sheets in raw_assets/fighters/<id>/.
    - 4-sheet v2.1 mode (sheet_a/b/c/d.png): 32 cells covering full basic derivatives + S1/S2/S3.
    - 3-sheet legacy mode (sheet_a/b/c.png): backward-compatible 17-anim mapping."""
    fdir = RAW_DIR / "fighters" / fighter_id
    sa, sb, sc, sd = fdir / "sheet_a.png", fdir / "sheet_b.png", fdir / "sheet_c.png", fdir / "sheet_d.png"
    if sa.exists() and sb.exists() and sc.exists() and sd.exists():
        fa = _extract_grid_frames(sa, 4, 2)
        fb = _extract_grid_frames(sb, 4, 2)
        fc = _extract_grid_frames(sc, 4, 2)
        fd = _extract_grid_frames(sd, 4, 2)
        return {
            "mode": "4sheet",
            "refs": {"a": fa[0], "b": fb[0], "c": fc[0], "d": fd[7]},
            "specs": [
                ("idle", 4, 6, True),
                ("walk", 4, 9, True),
                ("jump", 2, 6, False),
                ("crouch", 2, 8, False),
                ("dash", 2, 10, False),
                ("guard", 2, 6, False),
                ("light", 3, 14, False),
                ("light_forward", 2, 12, False),
                ("crouch_light", 2, 12, False),
                ("air_attack", 2, 10, False),
                ("air_light", 2, 12, False),
                ("air_heavy", 2, 10, False),
                ("heavy", 3, 8, False),
                ("heavy_forward", 3, 10, False),
                ("heavy_down", 3, 10, False),
                ("special_ranged", 3, 10, False),
                ("special_dash", 3, 12, False),
                ("special_up", 3, 11, False),
                ("super", 4, 8, False),
                ("hitstun", 2, 8, False),
                ("knockdown", 2, 6, False),
                ("victory", 2, 6, True),
            ],
            "anims": {
                "idle": [("a", fa[0], {}), ("a", fa[1], {}), ("a", fa[0], {}), ("a", fa[1], {})],
                "walk": [("a", fa[2], {}), ("a", fa[3], {}), ("a", fa[2], {}), ("a", fa[3], {})],
                "jump": [("a", fa[4], {}), ("a", fa[4], {})],
                "crouch": [("a", fa[5], {}), ("a", fa[5], {})],
                "dash": [("a", fa[6], {}), ("a", fa[6], {})],
                "guard": [("a", fa[7], {}), ("a", fa[7], {})],
                "light": [("b", fb[0], {}), ("b", fb[1], {}), ("b", fb[0], {})],
                "light_forward": [("b", fb[0], {}), ("b", fb[2], {})],
                "crouch_light": [("a", fa[5], {}), ("b", fb[3], {})],
                "air_attack": [("c", fc[0], {}), ("c", fc[1], {})],
                "air_light": [("a", fa[4], {}), ("c", fc[0], {})],
                "air_heavy": [("a", fa[4], {}), ("c", fc[1], {})],
                "heavy": [("b", fb[4], {}), ("b", fb[5], {}), ("b", fb[5], {})],
                "heavy_forward": [("b", fb[4], {}), ("b", fb[6], {}), ("b", fb[6], {})],
                "heavy_down": [("a", fa[5], {}), ("b", fb[7], {}), ("b", fb[7], {})],
                "special_ranged": [("c", fc[2], {}), ("c", fc[3], {}), ("c", fc[4], {})],
                "special_dash": [("c", fc[5], {}), ("c", fc[6], {}), ("c", fc[7], {})],
                "special_up": [("c", fc[5], {}), ("c", fc[6], {}), ("c", fc[7], {})],
                "super": [("d", fd[0], {}), ("d", fd[1], {}), ("d", fd[2], {}), ("d", fd[3], {})],
                "hitstun": [("d", fd[4], {}), ("d", fd[5], {})],
                "knockdown": [("d", fd[5], {}), ("d", fd[6], {})],
                "victory": [("d", fd[7], {}), ("d", fd[7], {})],
            },
        }
    if not (sa.exists() and sb.exists() and sc.exists()):
        return None
    fa = _extract_grid_frames(sa, 4, 2)
    fb = _extract_grid_frames(sb, 4, 2)
    fc = _extract_grid_frames(sc, 4, 2)
    return {
        "mode": "3sheet",
        "refs": {"a": fa[0], "b": fb[0], "c": fc[7]},
        "specs": ANIM_SPECS,
        "anims": {
            "idle": [("a", fa[0], {}), ("a", fa[1], {}), ("a", fa[0], {}), ("a", fa[1], {})],
            "walk": [("a", fa[2], {}), ("a", fa[3], {}), ("a", fa[2], {}), ("a", fa[3], {})],
            "jump": [("a", fa[4], {}), ("a", fa[4], {})],
            "crouch": [("a", fa[5], {}), ("a", fa[5], {})],
            "dash": [("a", fa[6], {}), ("a", fa[6], {})],
            "guard": [("a", fa[7], {}), ("a", fa[7], {})],
            "light": [("b", fb[0], {}), ("b", fb[1], {}), ("b", fb[0], {})],
            # Keep crouch_light crouched with an explicit low ankle-height sweep matching hit_level: "low"
            "crouch_light": [("a", fa[5], {}), ("a", fa[5], {"extra_dx": 4, "extra_vfx_sweep": True})],
            "air_attack": [("a", fa[4], {}), ("b", fb[7], {})],
            # Hold active cleave across heavy active frames & finisher burst across super_3!
            "heavy": [("b", fb[2], {}), ("b", fb[3], {}), ("b", fb[3], {})],
            "special_ranged": [("b", fb[2], {}), ("b", fb[4], {}), ("b", fb[0], {})],
            "special_dash": [("b", fb[0], {}), ("b", fb[5], {}), ("b", fb[5], {})],
            "special_up": [("a", fa[5], {}), ("b", fb[6], {}), ("b", fb[6], {})],
            "super": [("c", fc[0], {}), ("c", fc[1], {}), ("c", fc[2], {}), ("c", fc[2], {})],
            "hitstun": [("c", fc[3], {}), ("c", fc[4], {})],
            "knockdown": [("c", fc[5], {}), ("c", fc[6], {})],
            "victory": [("c", fc[7], {}), ("c", fc[7], {})],
        },
    }


def _process_portrait(raw_p: Path, out_p: Path) -> None:
    """Center-crop non-square portraits to 1:1 BEFORE crisp LANCZOS downsampling to 96x96."""
    p_img = Image.open(raw_p).convert("RGBA")
    pw, ph = p_img.size
    if pw != ph:
        side = min(pw, ph)
        left = (pw - side) // 2
        top = (ph - side) // 2
        p_img = p_img.crop((left, top, left + side, top + side))
        p_out = p_img.convert("RGB").resize((96, 96), Image.Resampling.LANCZOS).quantize(colors=96, method=Image.Quantize.MEDIANCUT).convert("RGBA")
    else:
        p_out = pixelate_and_quantize(p_img, (96, 96), max_colors=64, preserve_alpha=False)
    p_out.save(out_p)


def build_fighter(fighter_id: str, drawer=None) -> None:
    raw_frames_dir = RAW_DIR / "fighters" / fighter_id / "frames"
    raw_frames_dir.mkdir(parents=True, exist_ok=True)
    flow_map = _maybe_import_google_flow_sheets(fighter_id)

    processed_frames: list[Image.Image] = []
    animations: dict[str, dict] = {}
    cursor = 0

    if flow_map is not None:
        fw, fh = 96, 96
        ax, ay = 48, 86
        shader_outline_w = 0.0
        # Per-sheet scale normalization so standing height stays ~56px across A, B, and C!
        sheet_scales: dict[str, float] = {}
        for skey, ref_img in flow_map["refs"].items():
            ref_keyed = despeckle_alpha(remove_chroma_bg(ref_img, tolerance=75))
            rbb = _non_vfx_body_bbox(ref_keyed)
            ref_h = (rbb[3] - rbb[1]) if rbb else 250
            sheet_scales[skey] = 56.0 / max(1, ref_h)
        print(
            f"[fighter] {fighter_id}: Google Flow mode (96x96, per-sheet scales="
            + ", ".join(f"{k}:{v:.4f}" for k, v in sheet_scales.items())
            + ")"
        )
    else:
        fw, fh = FRAME_W, FRAME_H
        ax, ay = ANCHOR_X, ANCHOR_Y
        shader_outline_w = 1.0
        sheet_scales = {}

    active_specs = flow_map["specs"] if flow_map is not None else ANIM_SPECS
    for anim_name, count, fps, loop in active_specs:
        indices: list[int] = []
        for idx in range(count):
            raw_path = raw_frames_dir / f"{anim_name}_{idx}.png"
            if flow_map is not None:
                # Allow per-frame overrides inside raw_assets/fighters/<id>/frames/
                if raw_path.exists():
                    raw_img_ovr = Image.open(raw_path)
                    step1 = remove_chroma_bg(raw_img_ovr, tolerance=75)
                    step2 = despeckle_alpha(step1)
                    step3 = align_external_frame_uniform(step2, sheet_scales["a"], (fw, fh), (ax, ay), max_colors=96)
                    processed_frames.append(step3)
                else:
                    skey, raw_img, opts = flow_map["anims"][anim_name][idx]
                    step1 = remove_chroma_bg(raw_img, tolerance=75)
                    step2 = despeckle_alpha(step1)
                    step3 = align_external_frame_uniform(
                        step2,
                        sheet_scales[skey],
                        (fw, fh),
                        (ax, ay),
                        max_colors=96,
                        extra_dx=int(opts.get("extra_dx", 0)),
                        extra_vfx_sweep=bool(opts.get("extra_vfx_sweep", False)),
                    )
                    processed_frames.append(step3)
            else:
                if not raw_path.exists():
                    if drawer is None:
                        raise FileNotFoundError(f"Missing frame {raw_path} and no procedural drawer registered for {fighter_id}")
                    generated = drawer(anim_name, idx)
                    generated.save(raw_path)
                raw_img = Image.open(raw_path)
                step1 = remove_chroma_bg(raw_img, tolerance=78)
                step2 = despeckle_alpha(step1)
                step3 = align_foot_anchor(step2, (fw, fh), (ax, ay), preserve_native_x=(raw_img.size == (fw, fh)))
                step4 = pixelate_and_quantize(step3, (fw, fh), max_colors=48, preserve_alpha=True)
                processed_frames.append(step4)
            indices.append(cursor)
            cursor += 1
        animations[anim_name] = {"frames": indices, "fps": fps, "loop": loop}

    out_dir = ROOT / "content" / "fighters" / fighter_id / "assets"
    out_dir.mkdir(parents=True, exist_ok=True)

    sheet = pack_spritesheet(processed_frames, (fw, fh), SHEET_COLS)
    sheet.save(out_dir / "spritesheet.png")

    meta = {
        "frame_size": [fw, fh],
        "anchor": [ax, ay],
        "columns": SHEET_COLS,
        "total_frames": len(processed_frames),
        "shader_outline_width": shader_outline_w,
        "animations": animations,
    }
    (out_dir / "meta.json").write_text(json.dumps(meta, indent=2, ensure_ascii=False), encoding="utf-8")

    save_gif_preview(processed_frames, animations, PREVIEW_DIR / f"{fighter_id}_preview.gif", scale=2 if flow_map else 3, frame_size=(fw, fh), anchor_y=ay)
    preview_sheet = Image.new("RGBA", sheet.size, (20, 18, 34, 255))
    preview_sheet.alpha_composite(sheet)
    preview_sheet.save(PREVIEW_DIR / f"{fighter_id}_sheet_preview.png")

    # Decoupled portrait discovery: prefer raw_assets/fighters/<id>/portrait.png
    raw_p = RAW_DIR / "fighters" / fighter_id / "portrait.png"
    p_gen = None
    if not raw_p.exists():
        cand = RAW_DIR / f"{fighter_id}_portrait.png"
        if cand.exists():
            raw_p = cand
        elif fighter_id == "qingfeng_swordsman":
            raw_p = RAW_DIR / "qingfeng_portrait.png"
            p_gen = _gen_qingfeng_portrait
        elif fighter_id == "iron_striker":
            raw_p = RAW_DIR / "iron_striker_portrait.png"
            p_gen = _gen_iron_striker_portrait
    if not raw_p.exists():
        if p_gen is None:
            raise FileNotFoundError(
                f"Missing portrait for '{fighter_id}'. Place 1:1 image at raw_assets/fighters/{fighter_id}/portrait.png"
            )
        p_gen(raw_p)
    _process_portrait(raw_p, out_dir / "portrait.png")

    mode_label = f"Google Flow {flow_map['mode']}" if flow_map is not None else "frames/"
    print(f"[fighter] Built {fighter_id} ({mode_label}): {len(processed_frames)} frames -> {out_dir / 'spritesheet.png'}")


def build_stage_from_id(stage_id: str) -> None:
    out_dir = ROOT / "content" / "stages" / stage_id / "assets"
    out_dir.mkdir(parents=True, exist_ok=True)
    raw_stage_dir = RAW_DIR / "stages" / stage_id
    stage_json_path = ROOT / "content" / "stages" / stage_id / "stage.json"
    stage_cfg = json.loads(stage_json_path.read_text(encoding="utf-8")) if stage_json_path.exists() else {}
    rim_rgb = _hex_to_rgb(str(stage_cfg.get("rim_light", {}).get("color", "#7b6dff")), (123, 109, 255))
    wall_rgb = _hex_to_rgb(str(stage_cfg.get("bounce_walls", {}).get("color", "#5be7ff")), (91, 231, 255))
    hazards = stage_cfg.get("hazards", [])
    hazard_rgb = _hex_to_rgb(str(hazards[0].get("color", "#ff55a3")) if hazards else "#ff55a3", (255, 85, 163))
    pickups = stage_cfg.get("pickups", [])
    pickup_rgb = _hex_to_rgb(str(pickups[0].get("color", "#4ef2d2")) if pickups else "#4ef2d2", (78, 242, 210))

    raw_layered_far = raw_stage_dir / "bg_far.png"
    raw_dir_bg = raw_stage_dir / "bg.png"
    raw_legacy_bg = RAW_DIR / f"{stage_id}_bg.png"
    using_external_full_stage = False
    mode_label = "layered"

    if raw_layered_far.exists():
        mode_label = "external layered"
        bg_far = pixelate_and_quantize(Image.open(raw_layered_far), (STAGE_W, STAGE_H), max_colors=128, preserve_alpha=False)
        bg_far.save(out_dir / "bg_far.png")
        mid_p = raw_stage_dir / "bg_mid.png"
        if mid_p.exists():
            pixelate_and_quantize(Image.open(mid_p), (STAGE_W, STAGE_H), max_colors=96, preserve_alpha=True).save(out_dir / "bg_mid.png")
        else:
            Image.new("RGBA", (STAGE_W, STAGE_H), (0, 0, 0, 0)).save(out_dir / "bg_mid.png")
        fl_p = raw_stage_dir / "floor.png"
        if fl_p.exists():
            pixelate_and_quantize(Image.open(fl_p), (STAGE_W, STAGE_H), max_colors=96, preserve_alpha=True).save(out_dir / "floor.png")
        else:
            Image.new("RGBA", (STAGE_W, STAGE_H), (0, 0, 0, 0)).save(out_dir / "floor.png")
    else:
        raw_bg = raw_dir_bg if raw_dir_bg.exists() else raw_legacy_bg
        if not raw_bg.exists():
            if stage_id == "rift_shrine":
                _gen_rift_shrine_bg_far(raw_bg)
            else:
                raise FileNotFoundError(
                    f"Missing stage background for '{stage_id}'. Place raw_assets/stages/{stage_id}/bg.png or bg_far.png"
                )
        with Image.open(raw_bg) as probe:
            using_external_full_stage = probe.width > STAGE_W
        bg_raw_img = Image.open(raw_bg).convert("RGB")
        if using_external_full_stage:
            mode_label = "external full bg"
            rw, rh = bg_raw_img.size
            scaled_h = max(STAGE_H, int(round(rh * (STAGE_W / float(rw)))))
            scaled = bg_raw_img.resize((STAGE_W, scaled_h), Image.Resampling.LANCZOS)
            crop_top = scaled_h - STAGE_H
            cropped = scaled.crop((0, crop_top, STAGE_W, scaled_h))
            bg_far = cropped.quantize(colors=128, method=Image.Quantize.MEDIANCUT).convert("RGBA")
            bg_far.save(out_dir / "bg_far.png")
            Image.new("RGBA", (STAGE_W, STAGE_H), (0, 0, 0, 0)).save(out_dir / "bg_mid.png")
            floor_layer = Image.new("RGBA", (STAGE_W, STAGE_H), (0, 0, 0, 0))
            floor_crop = bg_far.crop((0, 218, STAGE_W, STAGE_H))
            floor_layer.paste(floor_crop, (0, 218))
            floor_layer.save(out_dir / "floor.png")
        else:
            bg_far = pixelate_and_quantize(bg_raw_img, (STAGE_W, STAGE_H), max_colors=64, preserve_alpha=False)
            bg_far.save(out_dir / "bg_far.png")
            if stage_id == "rift_shrine":
                _gen_rift_shrine_bg_mid(out_dir / "bg_mid.png")
                _gen_rift_shrine_floor(out_dir / "floor.png")
            else:
                Image.new("RGBA", (STAGE_W, STAGE_H), (0, 0, 0, 0)).save(out_dir / "bg_mid.png")
                Image.new("RGBA", (STAGE_W, STAGE_H), (0, 0, 0, 0)).save(out_dir / "floor.png")

    assets_cfg = stage_cfg.get("assets", {})
    # Props atlas (96x32): only build if declared in stage.json or raw props.png exists
    raw_props = raw_stage_dir / "props.png"
    if raw_props.exists():
        pixelate_and_quantize(Image.open(raw_props), (96, 32), max_colors=64, preserve_alpha=True).save(out_dir / "props.png")
    elif assets_cfg.get("props"):
        _gen_stage_props_tinted(out_dir / "props.png", pickup_rgb=pickup_rgb, wall_rgb=wall_rgb, hazard_rgb=hazard_rgb)

    # 4-frame Hazard FX spritesheet (256x256): only build if hazards enabled, declared, or raw hazard_fx.png exists
    raw_hfx = raw_stage_dir / "hazard_fx.png"
    if raw_hfx.exists():
        hfx_img = Image.open(raw_hfx).convert("RGBA")
        # Convert black-background VFX automatically if alpha channel is fully opaque
        a_min, _a_max = hfx_img.getchannel("A").getextrema()
        if a_min >= 250:
            hfx_img = _remove_black_bg_for_vfx(hfx_img)
        hfx_img = hfx_img.resize((256, 256), Image.Resampling.NEAREST)
        hfx_img.save(out_dir / "hazard_fx.png")
    elif hazards or assets_cfg.get("hazard_fx"):
        _gen_hazard_fx_sheet(out_dir / "hazard_fx.png", primary_rgb=hazard_rgb, secondary_rgb=rim_rgb)

    thumb = bg_far.copy()
    thumb.alpha_composite(Image.open(out_dir / "bg_mid.png"))
    thumb.alpha_composite(Image.open(out_dir / "floor.png"))
    thumb.resize((160, 90), Image.Resampling.NEAREST).save(out_dir / "thumbnail.png")
    thumb.save(PREVIEW_DIR / f"{stage_id}_preview.png")

    print(f"[stage] Built {stage_id} ({mode_label}) -> {out_dir}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Rift Clash Asset Processing Pipeline")
    parser.add_argument("--fighter", help="Build only the specified fighter ID")
    parser.add_argument("--stage", help="Build only the specified stage ID")
    args = parser.parse_args()

    RAW_DIR.mkdir(parents=True, exist_ok=True)
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    manifest = json.loads((ROOT / "content" / "manifest.json").read_text(encoding="utf-8"))
    drawers = {
        "qingfeng_swordsman": _draw_qingfeng_frame,
        "iron_striker": _draw_iron_striker_frame,
    }
    if args.fighter or args.stage:
        if args.fighter:
            build_fighter(args.fighter, drawers.get(args.fighter))
        if args.stage:
            build_stage_from_id(args.stage)
    else:
        for fid in manifest.get("fighters", []):
            build_fighter(str(fid), drawers.get(str(fid)))
        for sid in manifest.get("stages", []):
            build_stage_from_id(str(sid))
    print("Asset pipeline completed successfully.")


if __name__ == "__main__":
    main()
