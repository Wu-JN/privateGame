"""Static content-pack integrity & zero-hardcoding validator for Rift Clash (Schema v2.0)."""

from __future__ import annotations

import json
import sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
REQUIRED_MOVES = [
    "light_1",
    "light_2",
    "light_forward",
    "light_down",
    "heavy_neutral",
    "heavy_forward",
    "heavy_down",
    "air_light",
    "air_heavy",
    "skill_1",
    "skill_2",
    "skill_3",
]
EXPECTED_ENERGY_COSTS = {
    "skill_1": 1,
    "skill_2": 2,
    "skill_3": 3,
}
VALID_BLOCK_TYPES = {
    "impulse", "invincible", "super_freeze", "hitbox",
    "projectile", "buff", "vfx", "sfx",
}


def res_to_path(res_path: str) -> Path:
    if not res_path.startswith("res://"):
        raise ValueError(f"Path must start with res://: {res_path}")
    return ROOT / res_path[len("res://"):]


def fail(errors: list[str], msg: str) -> None:
    errors.append(msg)
    print(f"[FAIL] {msg}")


def validate() -> int:
    errors: list[str] = []
    manifest_path = ROOT / "content" / "manifest.json"
    if not manifest_path.exists():
        fail(errors, f"Missing {manifest_path}")
        return 1

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    for key in ("schema_version", "fighters", "stages", "fx_profile"):
        if key not in manifest:
            fail(errors, f"manifest.json missing field '{key}'")

    # Validate match_rules if present
    if "match_rules" in manifest:
        mr = manifest["match_rules"]
        if not isinstance(mr, dict):
            fail(errors, "manifest.json field 'match_rules' must be an object")
        else:
            max_ep = mr.get("max_energy_points", 3)
            start_ep = mr.get("starting_energy_points", 1)
            if not isinstance(max_ep, int) or isinstance(max_ep, bool) or max_ep < 3:
                fail(errors, f"manifest.json match_rules.max_energy_points must be int >= 3 (got {max_ep!r})")
            if not isinstance(start_ep, int) or isinstance(start_ep, bool) or not (0 <= start_ep <= max_ep):
                fail(errors, f"manifest.json match_rules.starting_energy_points must be int in [0, {max_ep}] (got {start_ep!r})")
            if "carry_energy_across_rounds" in mr and not isinstance(mr["carry_energy_across_rounds"], bool):
                fail(errors, "manifest.json match_rules.carry_energy_across_rounds must be bool")

    # Validate FX profile
    fx_path = res_to_path(manifest["fx_profile"])
    global_audio_keys: set[str] = set()
    if not fx_path.exists():
        fail(errors, f"Missing fx_profile: {fx_path}")
    else:
        fx = json.loads(fx_path.read_text(encoding="utf-8"))
        global_audio_keys = set(fx.get("audio", {}).keys())
        for req_ak in ("guard", "guard_break", "dash", "jump", "ko", "round_start", "super_freeze"):
            if req_ak not in global_audio_keys:
                fail(errors, f"fx_profile missing required audio.{req_ak}")
        for k, a_path in fx.get("audio", {}).items():
            p = res_to_path(a_path)
            if not p.exists():
                fail(errors, f"fx_profile audio.{k} missing file: {a_path}")

    fighter_ids: list[str] = manifest.get("fighters", [])
    stage_ids: list[str] = manifest.get("stages", [])

    # Validate fighters
    for fid in fighter_ids:
        fpath = ROOT / "content" / "fighters" / fid / "fighter.json"
        if not fpath.exists():
            fail(errors, f"Missing fighter config: {fpath}")
            continue
        fd = json.loads(fpath.read_text(encoding="utf-8"))
        if fd.get("id") != fid:
            fail(errors, f"{fpath} field 'id' != '{fid}'")

        for asset_k in ("spritesheet", "meta", "portrait"):
            rp = fd.get("assets", {}).get(asset_k, "")
            if not rp or not res_to_path(rp).exists():
                fail(errors, f"{fpath} missing assets.{asset_k}: {rp}")
        if fd.get("assets", {}).get("ult_cutin"):
            uc_rp = fd["assets"]["ult_cutin"]
            if not res_to_path(uc_rp).exists():
                fail(errors, f"{fpath} missing assets.ult_cutin: {uc_rp}")
        pres = fd.get("presentation", {})
        if isinstance(pres, dict):
            orb = pres.get("orbit_talismans", {})
            if isinstance(orb, dict) and orb.get("enabled", False):
                orb_tex = orb.get("texture", "")
                if not orb_tex or not res_to_path(orb_tex).exists():
                    fail(errors, f"{fpath} missing presentation.orbit_talismans.texture: {orb_tex}")
        cast_pts = fd.get("cast_points", {})
        if cast_pts and not isinstance(cast_pts, dict):
            fail(errors, f"{fpath} field 'cast_points' must be dict")
        elif isinstance(cast_pts, dict):
            for cpk, cpv in cast_pts.items():
                if not isinstance(cpv, list) or len(cpv) < 2:
                    fail(errors, f"{fpath} cast_points.{cpk} must be [x, y]")

        for audio_k in ("swing", "light_hit", "heavy_hit", "special", "super"):
            rp = fd.get("audio", {}).get(audio_k, "")
            if not rp or not res_to_path(rp).exists():
                fail(errors, f"{fpath} missing audio.{audio_k}: {rp}")

        hook_rp = fd.get("hook", "")
        if hook_rp and not res_to_path(hook_rp).exists():
            fail(errors, f"{fpath} missing hook: {hook_rp}")

        # Verify meta.json frame bounds against actual spritesheet pixels
        meta_path = res_to_path(fd["assets"]["meta"])
        sheet_path = res_to_path(fd["assets"]["spritesheet"])
        if meta_path.exists() and sheet_path.exists():
            meta = json.loads(meta_path.read_text(encoding="utf-8"))
            fw, fh = meta["frame_size"]
            cols = meta["columns"]
            if fw <= 0 or fh <= 0:
                fail(errors, f"{meta_path} frame_size must be positive: {[fw, fh]}")
            if cols <= 0:
                fail(errors, f"{meta_path} columns must be > 0: {cols}")
            with Image.open(sheet_path) as im:
                sw, sh = im.size
            max_frames = (sw // max(1, fw)) * (sh // max(1, fh))
            if sw != cols * fw:
                fail(errors, f"{sheet_path} width {sw} != columns*frame_w ({cols * fw})")
            anims = meta.get("animations", {})
            for aname, info in anims.items():
                for idx in info.get("frames", []):
                    if idx < 0 or idx >= max_frames:
                        fail(errors, f"{meta_path} animation '{aname}' frame index {idx} out of range (max {max_frames - 1})")
            moves_dict = fd.get("moves", {})
            fighter_audio_keys = set(fd.get("audio", {}).keys())
            for mv_id in REQUIRED_MOVES:
                if mv_id not in moves_dict:
                    fail(errors, f"{fpath} missing required move '{mv_id}'")
            for mv_id, mv in moves_dict.items():
                if not isinstance(mv, dict):
                    fail(errors, f"{fpath} moves.{mv_id} must be dict")
                    continue
                for rk in ("display_name", "anim", "startup", "active", "recovery", "energy_cost", "cancel_into", "ai_tags", "ai_range", "blocks"):
                    if rk not in mv:
                        fail(errors, f"{fpath} moves.{mv_id} missing required field '{rk}'")
                ecost = mv.get("energy_cost")
                if not isinstance(ecost, int) or isinstance(ecost, bool):
                    fail(errors, f"{fpath} moves.{mv_id}.energy_cost must be int (got {ecost!r})")
                elif mv_id in EXPECTED_ENERGY_COSTS:
                    if ecost != EXPECTED_ENERGY_COSTS[mv_id]:
                        fail(errors, f"{fpath} moves.{mv_id}.energy_cost must be {EXPECTED_ENERGY_COSTS[mv_id]} (got {ecost})")
                elif mv_id.startswith(("light_", "heavy_", "air_")):
                    if ecost != 0:
                        fail(errors, f"{fpath} basic move moves.{mv_id}.energy_cost must be 0 (got {ecost})")
                elif ecost < 0:
                    fail(errors, f"{fpath} moves.{mv_id}.energy_cost must be >= 0 (got {ecost})")

                anim_key = mv.get("anim", "")
                if anim_key not in anims:
                    fail(errors, f"{fpath} moves.{mv_id}.anim '{anim_key}' missing in {meta_path}")
                cancels = mv.get("cancel_into", [])
                for cid in cancels:
                    if cid not in moves_dict:
                        fail(errors, f"{fpath} moves.{mv_id}.cancel_into unknown move '{cid}'")
                chain_next = mv.get("chain_next", "")
                if chain_next:
                    if chain_next not in moves_dict:
                        fail(errors, f"{fpath} moves.{mv_id}.chain_next unknown move '{chain_next}'")
                    elif chain_next not in cancels:
                        fail(errors, f"{fpath} moves.{mv_id}.chain_next '{chain_next}' must also be listed in cancel_into")
                for bi, blk in enumerate(mv.get("blocks", [])):
                    if not isinstance(blk, dict):
                        fail(errors, f"{fpath} moves.{mv_id}.blocks[{bi}] must be dict")
                        continue
                    btype = blk.get("type", "")
                    if btype not in VALID_BLOCK_TYPES:
                        fail(errors, f"{fpath} moves.{mv_id}.blocks[{bi}] invalid type '{btype}'")
                    if not isinstance(blk.get("frame"), int) or blk.get("frame", -1) < 0:
                        fail(errors, f"{fpath} moves.{mv_id}.blocks[{bi}] invalid frame '{blk.get('frame')}'")
                    if btype == "sfx":
                        skey = blk.get("key", "")
                        if skey not in fighter_audio_keys and skey not in global_audio_keys:
                            fail(errors, f"{fpath} moves.{mv_id}.blocks[{bi}] unknown sfx key '{skey}'")
                    if "texture" in blk:
                        tex_rp = blk["texture"]
                        if not tex_rp or not res_to_path(tex_rp).exists():
                            fail(errors, f"{fpath} moves.{mv_id}.blocks[{bi}].texture missing file: {tex_rp}")

    # Validate stages
    for sid in stage_ids:
        spath = ROOT / "content" / "stages" / sid / "stage.json"
        if not spath.exists():
            fail(errors, f"Missing stage config: {spath}")
            continue
        sd = json.loads(spath.read_text(encoding="utf-8"))
        for core_k in ("id", "name", "worldview_label", "description", "bounds", "rim_light", "assets", "audio"):
            if core_k not in sd:
                fail(errors, f"{spath} missing required field '{core_k}'")
        if sd.get("id") != sid:
            fail(errors, f"{spath} field 'id' != '{sid}'")
        assets_d = sd.get("assets", {})
        for asset_k in ("bg_far", "bg_mid", "floor", "thumbnail"):
            rp = assets_d.get(asset_k, "")
            if not rp or not res_to_path(rp).exists():
                fail(errors, f"{spath} missing assets.{asset_k}: {rp}")
        for asset_k, rp in assets_d.items():
            if asset_k in ("bg_far", "bg_mid", "floor", "thumbnail"):
                continue
            if rp and not res_to_path(rp).exists():
                fail(errors, f"{spath} optional assets.{asset_k} missing file: {rp}")
        audio_d = sd.get("audio", {})
        for audio_k, rp in audio_d.items():
            if rp and not res_to_path(rp).exists():
                fail(errors, f"{spath} audio.{audio_k} missing file: {rp}")

        # Conditional strict validation for enabled optional stage blocks
        bw = sd.get("bounce_walls", {})
        if isinstance(bw, dict) and bw.get("enabled", False):
            if not audio_d.get("wall_bounce"):
                fail(errors, f"{spath} bounce_walls.enabled=true requires audio.wall_bounce")

        hazards = sd.get("hazards", [])
        if hazards:
            if not assets_d.get("hazard_fx"):
                fail(errors, f"{spath} non-empty hazards requires assets.hazard_fx")
            for hk in ("hazard_warn", "hazard_blast"):
                if not audio_d.get(hk):
                    fail(errors, f"{spath} non-empty hazards requires audio.{hk}")

        hfx_rp = assets_d.get("hazard_fx", "")
        if hfx_rp and res_to_path(hfx_rp).exists():
            with Image.open(res_to_path(hfx_rp)) as him:
                if him.width < 64 or him.width % 4 != 0 or him.height < 64:
                    fail(errors, f"{spath} assets.hazard_fx must be 4-frame horizontal sheet (width>=64 & %4==0, height>=64), got {him.size}")

        pickups = sd.get("pickups", [])
        if pickups and not audio_d.get("buff_pickup"):
            fail(errors, f"{spath} non-empty pickups requires audio.buff_pickup")
        for pi, pd in enumerate(pickups):
            ecg = pd.get("energy_charge_gain")
            if not isinstance(ecg, int) or isinstance(ecg, bool) or ecg < 0:
                fail(errors, f"{spath} pickups[{pi}] requires non-negative int 'energy_charge_gain' (got {ecg!r})")
        hook_rp = sd.get("hook", "")
        if hook_rp and not res_to_path(hook_rp).exists():
            fail(errors, f"{spath} missing hook: {hook_rp}")

    # Anti-hardcoding audit in engine / gameplay / ai_bot
    forbidden_ids = fighter_ids + stage_ids
    for rel_dir in ("src/engine", "src/gameplay", "src/ai_bot"):
        d = ROOT / rel_dir
        for gd_file in d.rglob("*.gd"):
            txt = gd_file.read_text(encoding="utf-8")
            for bad in forbidden_ids:
                if bad in txt:
                    fail(errors, f"HARDCODED CONTENT ID '{bad}' found in {gd_file.relative_to(ROOT)}")

    if errors:
        print(f"\nValidation FAILED with {len(errors)} error(s).")
        return 1

    print(f"[PASS] Manifest (v{manifest.get('schema_version')}), {len(fighter_ids)} fighter pack(s), {len(stage_ids)} stage pack(s), FX profile, and anti-hardcoding audit PASSED.")
    return 0


if __name__ == "__main__":
    sys.exit(validate())
