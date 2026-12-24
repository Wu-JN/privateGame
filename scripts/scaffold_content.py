"""One-command content-pack scaffolding tool for Rift Clash (Schema v2.1).

Usage:
  py scripts/scaffold_content.py fighter <new_id> --name "角色名" --worldview wuxia --worldview-label "武侠" --color "#ffd166" --style blade [--register]
  py scripts/scaffold_content.py stage <new_id> --name "地图名" --worldview-label "废土" --color "#7b6dff" --hazard-color "#ff55a3" --style industrial [--register]

Generates standard directories, valid Schema v2.1 JSON config, starter hook.gd,
style-matched WAV SFX bank, and ready-to-process placeholder raw art so that
`process_assets.py` and `validate_content.py` pass immediately on day one.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts" / "art_pipeline"))
import generate_sfx  # noqa: E402
import process_assets  # noqa: E402


def _hex_rgb(s: str, fallback: tuple[int, int, int] = (78, 242, 210)) -> tuple[int, int, int]:
    h = s.strip().lstrip("#")
    if len(h) == 6:
        try:
            return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))
        except ValueError:
            pass
    return fallback


def _make_placeholder_fighter_raw(fid: str, primary_hex: str) -> None:
    col = _hex_rgb(primary_hex)
    hi = tuple(min(255, c + 65) for c in col)
    fdir = ROOT / "raw_assets" / "fighters" / fid
    frames_dir = fdir / "frames"
    frames_dir.mkdir(parents=True, exist_ok=True)

    # 1:1 placeholder portrait
    p_path = fdir / "portrait.png"
    if not p_path.exists():
        img = Image.new("RGBA", (96, 96), (20, 18, 36, 255))
        d = ImageDraw.Draw(img)
        d.ellipse((24, 18, 72, 66), fill=col + (255,))
        d.polygon([(14, 95), (34, 60), (62, 60), (82, 95)], fill=hi + (255,))
        d.rectangle((38, 34, 58, 42), fill=(255, 255, 255, 255))
        img.save(p_path)

    # Minimal readable silhouette frames on chroma green so pipeline produces a valid spritesheet
    for anim_name, count, _fps, _loop in process_assets.ANIM_SPECS:
        for idx in range(count):
            fp = frames_dir / f"{anim_name}_{idx}.png"
            if fp.exists():
                continue
            im = Image.new("RGBA", (64, 64), (0, 255, 0, 255))
            d = ImageDraw.Draw(im)
            atk = anim_name in ("light", "crouch_light", "air_attack", "heavy", "special_ranged", "special_dash", "special_up", "super")
            crouch = anim_name in ("crouch", "crouch_light")
            body_top = 28 if crouch else 14
            lean = 5 if (atk and idx >= 1) else 0
            d.ellipse((25 + lean, body_top, 39 + lean, body_top + 13), fill=hi + (255,), outline=(18, 16, 28, 255))
            d.rectangle((22 + lean, body_top + 13, 42 + lean, 48), fill=col + (255,), outline=(18, 16, 28, 255))
            d.rectangle((24, 48, 30, 59), fill=(40, 44, 64, 255))
            d.rectangle((34, 48, 40, 59), fill=(40, 44, 64, 255))
            if atk and idx >= 1:
                y_arm = 46 if crouch else 30
                d.rectangle((38 + lean, y_arm - 4, 59, y_arm + 4), fill=(255, 255, 255, 255), outline=col + (255,))
            im.save(fp)


def _make_placeholder_stage_raw(sid: str, rim_hex: str, hazard_hex: str) -> None:
    sdir = ROOT / "raw_assets" / "stages" / sid
    sdir.mkdir(parents=True, exist_ok=True)
    bg_path = sdir / "bg.png"
    if not bg_path.exists():
        rim = _hex_rgb(rim_hex, (123, 109, 255))
        haz = _hex_rgb(hazard_hex, (255, 85, 163))
        im = Image.new("RGBA", (512, 270), (18, 15, 34, 255))
        d = ImageDraw.Draw(im)
        for y in range(0, 220):
            t = y / 220.0
            r = int(18 + rim[0] * 0.28 * t)
            g = int(15 + rim[1] * 0.22 * t)
            b = int(34 + rim[2] * 0.34 * t)
            d.line([(0, y), (512, y)], fill=(min(255, r), min(255, g), min(255, b), 255))
        # Simple ground horizon + pillars
        d.rectangle((0, 228, 512, 270), fill=(32, 28, 50, 255))
        d.line([(0, 236), (512, 236)], fill=rim + (255,), width=2)
        d.line([(0, 252), (512, 252)], fill=haz + (200,), width=2)
        for px in (72, 200, 312, 440):
            d.rectangle((px - 10, 128, px + 10, 236), fill=(44, 38, 68, 255))
        im.save(bg_path)


def _fighter_json_template(fid: str, name: str, wv: str, wv_label: str, color: str) -> dict:
    pfx = fid[:3]
    base_cancels = ["heavy_neutral", "heavy_forward", "heavy_down", "skill_1", "skill_2", "skill_3"]
    return {
        "id": fid,
        "name": name,
        "english_name": fid.replace("_", " ").title(),
        "worldview": wv,
        "worldview_label": wv_label,
        "color_primary": color,
        "color_secondary": "#f4f7ff",
        "passive_name": "专属被动（待策划命名）",
        "passive_desc": "请在此填写角色专属机制，并在 hook.gd 中实现对应生命周期钩子。",
        "stats": {
            "max_hp": 1000,
            "move_speed": 140.0,
            "dash_speed": 270.0,
            "dash_frames": 10,
            "jump_velocity": -330.0,
            "gravity": 1000.0,
            "weight": 1.0,
            "power_rating": 3,
            "speed_rating": 3,
        },
        "hurtbox": {"x": -13, "y": -48, "w": 26, "h": 48},
        "crouch_hurtbox": {"x": -14, "y": -34, "w": 28, "h": 34},
        "pushbox": {"x": -11, "y": -40, "w": 22, "h": 40},
        "assets": {
            "spritesheet": f"res://content/fighters/{fid}/assets/spritesheet.png",
            "meta": f"res://content/fighters/{fid}/assets/meta.json",
            "portrait": f"res://content/fighters/{fid}/assets/portrait.png",
        },
        "audio": {
            "swing": f"res://content/fighters/{fid}/audio/swing.wav",
            "light_hit": f"res://content/fighters/{fid}/audio/light_hit.wav",
            "heavy_hit": f"res://content/fighters/{fid}/audio/heavy_hit.wav",
            "special": f"res://content/fighters/{fid}/audio/special.wav",
            "super": f"res://content/fighters/{fid}/audio/super.wav",
        },
        "hook": f"res://content/fighters/{fid}/hook.gd",
        "moves": {
            "light_1": {
                "display_name": "轻击·起", "anim": "light", "startup": 5, "active": 4, "recovery": 9,
                "energy_cost": 0, "energy_gain_whiff": 2, "chain_next": "light_2",
                "cancel_into": ["light_2"] + base_cancels, "ai_tags": ["melee", "fast", "opener"], "ai_range": 46,
                "air_only": False, "ground_only": True, "crouch_only": False,
                "blocks": [
                    {"type": "sfx", "frame": 2, "key": "swing"},
                    {"type": "hitbox", "frame": 5, "id": f"{pfx}_l1", "duration": 4, "rect": {"x": 6, "y": -34, "w": 34, "h": 14}, "damage": 44, "chip_damage": 0, "hitstun": 14, "blockstun": 9, "hitstop": 4, "knockback_x": 68.0, "knockback_y": 0.0, "launch": False, "wall_bounce": False, "hit_level": "mid", "strength": "light", "energy_gain": 14, "block_energy_gain": 7},
                ],
            },
            "light_2": {
                "display_name": "轻击·承", "anim": "light", "startup": 5, "active": 4, "recovery": 10,
                "energy_cost": 0, "energy_gain_whiff": 2, "cancel_into": base_cancels,
                "ai_tags": ["melee", "chain", "finisher"], "ai_range": 48,
                "air_only": False, "ground_only": True, "crouch_only": False,
                "blocks": [
                    {"type": "sfx", "frame": 2, "key": "swing"},
                    {"type": "hitbox", "frame": 5, "id": f"{pfx}_l2", "duration": 4, "rect": {"x": 6, "y": -36, "w": 38, "h": 16}, "damage": 54, "chip_damage": 0, "hitstun": 17, "blockstun": 10, "hitstop": 5, "knockback_x": 105.0, "knockback_y": 0.0, "launch": False, "wall_bounce": False, "hit_level": "mid", "strength": "light", "energy_gain": 14, "block_energy_gain": 7},
                ],
            },
            "light_forward": {
                "display_name": "前步点戳", "anim": "light", "startup": 5, "active": 5, "recovery": 10,
                "energy_cost": 0, "energy_gain_whiff": 2, "cancel_into": base_cancels,
                "ai_tags": ["melee", "poke", "advance"], "ai_range": 60,
                "air_only": False, "ground_only": True, "crouch_only": False,
                "blocks": [
                    {"type": "sfx", "frame": 2, "key": "swing"},
                    {"type": "impulse", "frame": 2, "vx": 140.0, "vy": 0.0, "relative_facing": True},
                    {"type": "hitbox", "frame": 5, "id": f"{pfx}_lf", "duration": 5, "rect": {"x": 8, "y": -34, "w": 40, "h": 14}, "damage": 52, "chip_damage": 0, "hitstun": 16, "blockstun": 10, "hitstop": 5, "knockback_x": 90.0, "knockback_y": 0.0, "launch": False, "wall_bounce": False, "hit_level": "mid", "strength": "light", "energy_gain": 14, "block_energy_gain": 7},
                ],
            },
            "light_down": {
                "display_name": "低位快扫", "anim": "crouch_light", "startup": 5, "active": 4, "recovery": 9,
                "energy_cost": 0, "energy_gain_whiff": 2, "cancel_into": base_cancels,
                "ai_tags": ["melee", "low", "opener"], "ai_range": 46,
                "air_only": False, "ground_only": True, "crouch_only": True,
                "blocks": [
                    {"type": "sfx", "frame": 2, "key": "swing"},
                    {"type": "hitbox", "frame": 5, "id": f"{pfx}_ld", "duration": 4, "rect": {"x": 6, "y": -15, "w": 36, "h": 15}, "damage": 46, "chip_damage": 0, "hitstun": 15, "blockstun": 9, "hitstop": 4, "knockback_x": 78.0, "knockback_y": 0.0, "launch": False, "wall_bounce": False, "hit_level": "low", "strength": "light", "energy_gain": 14, "block_energy_gain": 7},
                ],
            },
            "heavy_neutral": {
                "display_name": "重击", "anim": "heavy", "startup": 9, "active": 5, "recovery": 15,
                "energy_cost": 0, "energy_gain_whiff": 4, "cancel_into": ["skill_1", "skill_2", "skill_3"],
                "ai_tags": ["melee", "heavy"], "ai_range": 58,
                "air_only": False, "ground_only": True, "crouch_only": False,
                "blocks": [
                    {"type": "sfx", "frame": 5, "key": "swing"},
                    {"type": "vfx", "frame": 9, "kind": "burst", "offset_x": 28, "offset_y": -26, "color": color},
                    {"type": "hitbox", "frame": 9, "id": f"{pfx}_hn", "duration": 5, "rect": {"x": 6, "y": -42, "w": 46, "h": 32}, "damage": 100, "chip_damage": 8, "hitstun": 22, "blockstun": 14, "hitstop": 8, "knockback_x": 180.0, "knockback_y": -60.0, "launch": False, "wall_bounce": False, "hit_level": "mid", "strength": "heavy", "energy_gain": 24, "block_energy_gain": 12},
                ],
            },
            "heavy_forward": {
                "display_name": "突进重攻", "anim": "special_dash", "startup": 10, "active": 8, "recovery": 15,
                "energy_cost": 0, "energy_gain_whiff": 4, "cancel_into": ["skill_1", "skill_2", "skill_3"],
                "ai_tags": ["melee", "heavy", "dash", "punish"], "ai_range": 108,
                "air_only": False, "ground_only": True, "crouch_only": False,
                "blocks": [
                    {"type": "sfx", "frame": 4, "key": "swing"},
                    {"type": "impulse", "frame": 7, "vx": 220.0, "vy": 0.0, "relative_facing": True},
                    {"type": "vfx", "frame": 10, "kind": "dash_trail", "offset_x": -6, "offset_y": -24, "color": color},
                    {"type": "hitbox", "frame": 10, "id": f"{pfx}_hf", "duration": 8, "rect": {"x": 0, "y": -40, "w": 44, "h": 30}, "damage": 104, "chip_damage": 12, "hitstun": 22, "blockstun": 14, "hitstop": 8, "knockback_x": 190.0, "knockback_y": -50.0, "launch": False, "wall_bounce": False, "hit_level": "mid", "strength": "heavy", "energy_gain": 24, "block_energy_gain": 12},
                ],
            },
            "heavy_down": {
                "display_name": "对空挑击", "anim": "special_up", "startup": 7, "active": 8, "recovery": 16,
                "energy_cost": 0, "energy_gain_whiff": 4, "cancel_into": ["skill_1", "skill_2", "skill_3"],
                "ai_tags": ["melee", "heavy", "anti_air"], "ai_range": 52,
                "air_only": False, "ground_only": True, "crouch_only": True,
                "blocks": [
                    {"type": "sfx", "frame": 3, "key": "swing"},
                    {"type": "vfx", "frame": 7, "kind": "slash_arc", "offset_x": 16, "offset_y": -36, "color": color},
                    {"type": "hitbox", "frame": 7, "id": f"{pfx}_hd", "duration": 8, "rect": {"x": 2, "y": -58, "w": 38, "h": 52}, "damage": 94, "chip_damage": 8, "hitstun": 25, "blockstun": 14, "hitstop": 8, "knockback_x": 120.0, "knockback_y": -240.0, "launch": True, "wall_bounce": False, "hit_level": "mid", "strength": "heavy", "energy_gain": 24, "block_energy_gain": 12},
                ],
            },
            "air_light": {
                "display_name": "空中轻截", "anim": "air_attack", "startup": 5, "active": 7, "recovery": 8,
                "energy_cost": 0, "energy_gain_whiff": 2, "cancel_into": ["air_heavy", "skill_1"],
                "ai_tags": ["melee", "air", "fast"], "ai_range": 46,
                "air_only": True, "ground_only": False, "crouch_only": False,
                "blocks": [
                    {"type": "sfx", "frame": 2, "key": "swing"},
                    {"type": "hitbox", "frame": 5, "id": f"{pfx}_al", "duration": 7, "rect": {"x": 4, "y": -28, "w": 36, "h": 24}, "damage": 64, "chip_damage": 0, "hitstun": 16, "blockstun": 10, "hitstop": 5, "knockback_x": 96.0, "knockback_y": 0.0, "launch": False, "wall_bounce": False, "hit_level": "high", "strength": "light", "energy_gain": 14, "block_energy_gain": 7},
                ],
            },
            "air_heavy": {
                "display_name": "空中重砸", "anim": "air_attack", "startup": 7, "active": 8, "recovery": 10,
                "energy_cost": 0, "energy_gain_whiff": 4, "cancel_into": ["skill_1"],
                "ai_tags": ["melee", "air", "heavy"], "ai_range": 50,
                "air_only": True, "ground_only": False, "crouch_only": False,
                "blocks": [
                    {"type": "sfx", "frame": 3, "key": "swing"},
                    {"type": "hitbox", "frame": 7, "id": f"{pfx}_ah", "duration": 8, "rect": {"x": 4, "y": -32, "w": 42, "h": 30}, "damage": 92, "chip_damage": 6, "hitstun": 20, "blockstun": 13, "hitstop": 7, "knockback_x": 140.0, "knockback_y": 0.0, "launch": False, "wall_bounce": False, "hit_level": "high", "strength": "heavy", "energy_gain": 24, "block_energy_gain": 12},
                ],
            },
            "skill_1": {
                "display_name": "一费技能", "anim": "special_ranged", "startup": 10, "active": 5, "recovery": 15,
                "energy_cost": 1, "energy_gain_whiff": 0, "cancel_into": [],
                "ai_tags": ["ranged", "skill", "cost_1"], "ai_range": 220,
                "air_only": False, "ground_only": False, "crouch_only": False,
                "blocks": [
                    {"type": "sfx", "frame": 6, "key": "special"},
                    {"type": "projectile", "frame": 10, "id": f"{pfx}_proj", "offset_x": 22, "offset_y": -26, "vx": 210.0, "vy": 0.0, "radius": 11.0, "lifetime": 100, "damage": 112, "chip_damage": 18, "hitstun": 20, "blockstun": 13, "hitstop": 6, "knockback_x": 160.0, "knockback_y": -60.0, "strength": "special", "energy_gain": 0, "color": color, "visual_style": "orb"},
                ],
            },
            "skill_2": {
                "display_name": "二费技能", "anim": "special_dash", "startup": 7, "active": 10, "recovery": 14,
                "energy_cost": 2, "energy_gain_whiff": 0, "cancel_into": [],
                "ai_tags": ["dash", "skill", "punish", "wall_bounce", "cost_2"], "ai_range": 135,
                "air_only": False, "ground_only": True, "crouch_only": False,
                "blocks": [
                    {"type": "invincible", "frame": 0, "duration": 8},
                    {"type": "sfx", "frame": 3, "key": "special"},
                    {"type": "impulse", "frame": 6, "vx": 285.0, "vy": 0.0, "relative_facing": True},
                    {"type": "hitbox", "frame": 7, "id": f"{pfx}_s2", "duration": 10, "rect": {"x": -2, "y": -40, "w": 46, "h": 32}, "damage": 170, "chip_damage": 24, "hitstun": 26, "blockstun": 16, "hitstop": 9, "knockback_x": 230.0, "knockback_y": -130.0, "launch": True, "wall_bounce": True, "hit_level": "mid", "strength": "special", "energy_gain": 0, "block_energy_gain": 0},
                ],
            },
            "skill_3": {
                "display_name": "三费终结技", "anim": "super", "startup": 7, "active": 16, "recovery": 17,
                "energy_cost": 3, "energy_gain_whiff": 0, "cancel_into": [],
                "ai_tags": ["super", "skill", "dash", "finisher", "wall_bounce", "cost_3"], "ai_range": 145,
                "air_only": False, "ground_only": False, "crouch_only": False,
                "blocks": [
                    {"type": "invincible", "frame": 0, "duration": 16},
                    {"type": "super_freeze", "frame": 0, "duration": 36, "banner_text": f"{name}·奥义"},
                    {"type": "sfx", "frame": 0, "key": "super"},
                    {"type": "impulse", "frame": 5, "vx": 265.0, "vy": 0.0, "relative_facing": True},
                    {"type": "vfx", "frame": 7, "kind": "super_burst", "offset_x": 26, "offset_y": -28, "color": color},
                    {"type": "hitbox", "frame": 7, "id": f"{pfx}_s3_1", "duration": 6, "rect": {"x": 0, "y": -46, "w": 58, "h": 44}, "damage": 115, "chip_damage": 18, "hitstun": 24, "blockstun": 16, "hitstop": 7, "knockback_x": 100.0, "knockback_y": -50.0, "launch": False, "wall_bounce": False, "hit_level": "mid", "strength": "super", "energy_gain": 0, "block_energy_gain": 0},
                    {"type": "vfx", "frame": 15, "kind": "super_burst", "offset_x": 36, "offset_y": -30, "color": "#ffffff"},
                    {"type": "hitbox", "frame": 15, "id": f"{pfx}_s3_2", "duration": 8, "rect": {"x": 0, "y": -54, "w": 76, "h": 54}, "damage": 215, "chip_damage": 30, "hitstun": 34, "blockstun": 19, "hitstop": 11, "knockback_x": 295.0, "knockback_y": -195.0, "launch": True, "wall_bounce": True, "hit_level": "mid", "strength": "super", "energy_gain": 0, "block_energy_gain": 0},
                ],
            },
        },
    }


def _stage_json_template(sid: str, name: str, wv_label: str, rim_color: str, hazard_color: str, minimal: bool = False) -> dict:
    if minimal:
        return {
            "id": sid,
            "name": name,
            "worldview_label": wv_label,
            "description": "请在此填写地图世界观特色与自定义机制简介。",
            "bounds": {"left": 38.0, "right": 442.0, "floor_y": 236.0, "ceiling_y": 16.0},
            "rim_light": {"color": rim_color, "strength": 0.42, "dir_x": 0.0, "dir_y": -1.0},
            "assets": {
                "bg_far": f"res://content/stages/{sid}/assets/bg_far.png",
                "bg_mid": f"res://content/stages/{sid}/assets/bg_mid.png",
                "floor": f"res://content/stages/{sid}/assets/floor.png",
                "thumbnail": f"res://content/stages/{sid}/assets/thumbnail.png",
            },
            "audio": {
                "ambient_hum": f"res://content/stages/{sid}/audio/ambient_hum.wav",
            },
            "hook": f"res://content/stages/{sid}/hook.gd",
        }
    return {
        "id": sid,
        "name": name,
        "worldview_label": wv_label,
        "description": "请在此填写地图世界观特色与交互机制简介。",
        "bounds": {"left": 38.0, "right": 442.0, "floor_y": 236.0, "ceiling_y": 16.0},
        "rim_light": {"color": rim_color, "strength": 0.42, "dir_x": 0.0, "dir_y": -1.0},
        "assets": {
            "bg_far": f"res://content/stages/{sid}/assets/bg_far.png",
            "bg_mid": f"res://content/stages/{sid}/assets/bg_mid.png",
            "floor": f"res://content/stages/{sid}/assets/floor.png",
            "props": f"res://content/stages/{sid}/assets/props.png",
            "hazard_fx": f"res://content/stages/{sid}/assets/hazard_fx.png",
            "thumbnail": f"res://content/stages/{sid}/assets/thumbnail.png",
        },
        "audio": {
            "ambient_hum": f"res://content/stages/{sid}/audio/ambient_hum.wav",
            "hazard_warn": f"res://content/stages/{sid}/audio/hazard_warn.wav",
            "hazard_blast": f"res://content/stages/{sid}/audio/hazard_blast.wav",
            "buff_pickup": f"res://content/stages/{sid}/audio/buff_pickup.wav",
            "wall_bounce": f"res://content/stages/{sid}/audio/wall_bounce.wav",
        },
        "hook": f"res://content/stages/{sid}/hook.gd",
        "bounce_walls": {"enabled": True, "bounce_vx": 185.0, "bounce_vy": -190.0, "hitstun": 24, "bonus_damage": 28, "color": rim_color},
        "hazards": [
            {
                "id": f"{sid}_hazard", "interval_frames": 420, "initial_delay_frames": 240,
                "warning_frames": 90, "active_frames": 18, "width": 54.0, "damage": 75,
                "knockback_x": 110.0, "knockback_y": -230.0, "hitstun": 22, "color": hazard_color,
            }
        ],
        "pickups": [
            {
                "id": f"{sid}_orb", "interval_frames": 540, "initial_delay_frames": 180,
                "lifetime_frames": 360, "radius": 14.0, "height_offset": 30.0,
                "energy_charge_gain": 60, "energy_points_gain": 0, "heal": 0,
                "buff_duration_frames": 300, "buff_atk_mult": 1.15, "color": rim_color,
            }
        ],
    }


HOOK_FIGHTER_TEMPLATE = """extends RefCounted
## Optional lifecycle hook for fighter-specific mechanics.
## Keep all values written to f.hook_data JSON-serializable (int/float/bool/String/Array/Dict).

func on_round_start(ctx: Dictionary) -> void:
	var f = ctx.get("self_fighter")
	if f != null:
		f.hook_data["badge_text"] = ""

func on_tick(_ctx: Dictionary) -> void:
	pass

func on_move_start(_ctx: Dictionary) -> void:
	pass

func on_hit(_ctx: Dictionary) -> void:
	pass

func on_block(_ctx: Dictionary) -> void:
	pass

func modify_outgoing_damage(_ctx: Dictionary) -> float:
	return 1.0
"""

HOOK_STAGE_TEMPLATE = """extends RefCounted
## Optional lifecycle hook for stage-specific environmental mechanics.

func on_round_start(_ctx: Dictionary) -> void:
	pass

func on_tick(_ctx: Dictionary) -> void:
	pass

func on_hazard_hit(_ctx: Dictionary) -> void:
	pass

func on_pickup(_ctx: Dictionary) -> void:
	pass
"""


def _register_in_manifest(kind: str, content_id: str) -> None:
    m_path = ROOT / "content" / "manifest.json"
    manifest = json.loads(m_path.read_text(encoding="utf-8"))
    key = "fighters" if kind == "fighter" else "stages"
    arr: list = manifest.setdefault(key, [])
    if content_id not in arr:
        arr.append(content_id)
        m_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"[manifest] Registered {kind} '{content_id}' in content/manifest.json")


def main() -> int:
    parser = argparse.ArgumentParser(description="Scaffold a new Rift Clash fighter or stage pack (Schema v2.1)")
    sub = parser.add_subparsers(dest="kind", required=True)

    pf = sub.add_parser("fighter", help="Create a new fighter pack")
    pf.add_argument("id", help="Snake-case unique fighter ID (e.g. storm_mage)")
    pf.add_argument("--name", required=True, help="Display name")
    pf.add_argument("--worldview", default="rift", help="Worldview key (matches default_fx.json worldview_tints)")
    pf.add_argument("--worldview-label", default="异界", help="Worldview display label")
    pf.add_argument("--color", default="#66e0ff", help="Primary hex color")
    pf.add_argument("--style", choices=("blade", "heavy", "energy"), default="blade", help="Placeholder SFX preset")
    pf.add_argument("--register", action="store_true", help="Register immediately in content/manifest.json")

    ps = sub.add_parser("stage", help="Create a new stage pack")
    ps.add_argument("id", help="Snake-case unique stage ID (e.g. neon_forge)")
    ps.add_argument("--name", required=True, help="Display name")
    ps.add_argument("--worldview-label", default="异界", help="Worldview display label")
    ps.add_argument("--color", default="#7b6dff", help="Rim light & wall primary hex color")
    ps.add_argument("--hazard-color", default="#ff55a3", help="Hazard primary hex color")
    ps.add_argument("--style", choices=("rift", "industrial", "arcane"), default="rift", help="Placeholder SFX preset")
    ps.add_argument("--minimal", action="store_true", help="Create a pure core stage without hazards/pickups/bounce walls")
    ps.add_argument("--register", action="store_true", help="Register immediately in content/manifest.json")

    args = parser.parse_args()
    if args.kind == "fighter":
        f_dir = ROOT / "content" / "fighters" / args.id
        (f_dir / "assets").mkdir(parents=True, exist_ok=True)
        (f_dir / "audio").mkdir(parents=True, exist_ok=True)
        (f_dir / "fighter.json").write_text(
            json.dumps(_fighter_json_template(args.id, args.name, args.worldview, args.worldview_label, args.color), indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )
        hook_p = f_dir / "hook.gd"
        if not hook_p.exists():
            hook_p.write_text(HOOK_FIGHTER_TEMPLATE, encoding="utf-8")
        generate_sfx.generate_fighter_sfx(f_dir / "audio", style=args.style)
        _make_placeholder_fighter_raw(args.id, args.color)
        process_assets.build_fighter(args.id, None)
        if args.register:
            _register_in_manifest("fighter", args.id)
        print(f"[OK] Scaffolded fighter pack '{args.id}' at content/fighters/{args.id}/")
        print(f"     Next: drop final raw art into raw_assets/fighters/{args.id}/ and run:")
        print(f"           py scripts/art_pipeline/process_assets.py --fighter {args.id}")
    else:
        s_dir = ROOT / "content" / "stages" / args.id
        (s_dir / "assets").mkdir(parents=True, exist_ok=True)
        (s_dir / "audio").mkdir(parents=True, exist_ok=True)
        (s_dir / "stage.json").write_text(
            json.dumps(_stage_json_template(args.id, args.name, args.worldview_label, args.color, args.hazard_color, minimal=args.minimal), indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )
        hook_p = s_dir / "hook.gd"
        if not hook_p.exists():
            hook_p.write_text(HOOK_STAGE_TEMPLATE, encoding="utf-8")
        generate_sfx.generate_stage_sfx(s_dir / "audio", style=args.style)
        if args.minimal:
            # Keep only ambient_hum.wav for minimal stages
            for extra_wav in ("hazard_warn.wav", "hazard_blast.wav", "buff_pickup.wav", "wall_bounce.wav"):
                ep = s_dir / "audio" / extra_wav
                if ep.exists():
                    ep.unlink()
        _make_placeholder_stage_raw(args.id, args.color, args.hazard_color)
        process_assets.build_stage_from_id(args.id)
        if args.register:
            _register_in_manifest("stage", args.id)
        print(f"[OK] Scaffolded stage pack '{args.id}' at content/stages/{args.id}/")
        print(f"     Next: drop final raw art into raw_assets/stages/{args.id}/ and run:")
        print(f"           py scripts/art_pipeline/process_assets.py --stage {args.id}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
