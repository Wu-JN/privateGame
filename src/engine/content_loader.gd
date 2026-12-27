class_name ContentLoader
extends RefCounted
## Strict content-pack loader and validator (v2 and v3).
const V3 = preload("res://src/engine/content_v3.gd")
## Fail-loudly policy: logs explicit errors with path & field name on any issue;
## never silently substitutes empty defaults for missing required fields or files.

const REQUIRED_MOVES := [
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

const EXPECTED_ENERGY_COSTS := {
	"skill_1": 1,
	"skill_2": 2,
	"skill_3": 3,
}

const VALID_BLOCK_TYPES := [
	"impulse",
	"invincible",
	"super_freeze",
	"hitbox",
	"projectile",
	"buff",
	"vfx",
	"sfx",
]


class ValidationResult extends RefCounted:
	var ok: bool = true
	var errors: Array[String] = []
	var data: Dictionary = {}

	func add_error(msg: String) -> void:
		ok = false
		errors.append(msg)
		push_error(msg)
		printerr(msg)


static func load_all_from_manifest(manifest_path: String = "res://content/manifest.json") -> ValidationResult:
	var res := ValidationResult.new()
	var manifest := _read_json_dict(manifest_path, res)
	if not res.ok:
		return res

	_require_keys(manifest, ["schema_version", "fighters", "stages", "fx_profile"], manifest_path, res)
	if not res.ok:
		return res

	if manifest.has("match_rules"):
		var mr_raw = manifest["match_rules"]
		if typeof(mr_raw) != TYPE_DICTIONARY:
			res.add_error("[ContentLoader] %s field 'match_rules' must be an Object" % manifest_path)
		else:
			var mr: Dictionary = mr_raw
			if mr.has("max_energy_points"):
				var max_ep := int(mr["max_energy_points"])
				if max_ep < 3:
					res.add_error("[ContentLoader] %s match_rules.max_energy_points must be >= 3 (got %d)" % [manifest_path, max_ep])
				if mr.has("starting_energy_points"):
					var start_ep := int(mr["starting_energy_points"])
					if start_ep < 0 or start_ep > max_ep:
						res.add_error("[ContentLoader] %s match_rules.starting_energy_points must be in [0, %d] (got %d)" % [manifest_path, max_ep, start_ep])
			if mr.has("carry_energy_across_rounds") and typeof(mr["carry_energy_across_rounds"]) != TYPE_BOOL:
				res.add_error("[ContentLoader] %s match_rules.carry_energy_across_rounds must be a bool" % manifest_path)

	var fx_path := str(manifest.get("fx_profile", ""))
	var fx_profile := _read_json_dict(fx_path, res)
	if not res.ok:
		return res
	_require_keys(fx_profile, ["hit_profiles", "worldview_tints", "audio"], fx_path, res)
	var fx_audio: Dictionary = fx_profile.get("audio", {})
	for req_ak in ["guard", "guard_break", "dash", "jump", "ko", "round_start", "super_freeze"]:
		if not fx_audio.has(req_ak):
			res.add_error("[ContentLoader] %s missing required field 'audio.%s'" % [fx_path, req_ak])
	for key in fx_audio.keys():
		_require_file(str(fx_audio[key]), fx_path, "audio.%s" % key, res)

	var fighters: Dictionary = {}
	var fighter_order: Array[String] = []
	var raw_fighters = manifest.get("fighters", [])
	if typeof(raw_fighters) != TYPE_ARRAY or raw_fighters.is_empty():
		res.add_error("[ContentLoader] %s field 'fighters' must be a non-empty Array" % manifest_path)
		return res
	for fid_raw in raw_fighters:
		var fid := str(fid_raw)
		var f_res := load_fighter(fid, "res://content/fighters", fx_audio)
		if not f_res.ok:
			for e in f_res.errors:
				res.errors.append(e)
			res.ok = false
		else:
			fighters[fid] = f_res.data
			fighter_order.append(fid)

	var stages: Dictionary = {}
	var stage_order: Array[String] = []
	var raw_stages = manifest.get("stages", [])
	if typeof(raw_stages) != TYPE_ARRAY or raw_stages.is_empty():
		res.add_error("[ContentLoader] %s field 'stages' must be a non-empty Array" % manifest_path)
		return res
	for sid_raw in raw_stages:
		var sid := str(sid_raw)
		var s_res := load_stage(sid)
		if not s_res.ok:
			for e in s_res.errors:
				res.errors.append(e)
			res.ok = false
		else:
			stages[sid] = s_res.data
			stage_order.append(sid)

	res.data = {
		"manifest": manifest,
		"fx_profile": fx_profile,
		"fighters": fighters,
		"fighter_order": fighter_order,
		"stages": stages,
		"stage_order": stage_order,
	}
	return res


static func load_fighter(
	fighter_id: String,
	base_dir: String = "res://content/fighters",
	global_audio_keys: Dictionary = {}
) -> ValidationResult:
	var res := ValidationResult.new()
	var path := "%s/%s/fighter.json" % [base_dir, fighter_id]
	var data := _read_json_dict(path, res)
	if not res.ok:
		return res

	_require_keys(
		data,
		[
			"id", "name", "worldview", "worldview_label", "color_primary", "color_secondary",
			"passive_name", "passive_desc", "stats", "hurtbox", "crouch_hurtbox",
			"pushbox", "assets", "audio", "moves",
		],
		path,
		res
	)
	if not res.ok:
		return res

	if str(data["id"]) != fighter_id:
		res.add_error("[ContentLoader] %s field 'id' ('%s') does not match directory '%s'" % [path, str(data["id"]), fighter_id])

	var stats: Dictionary = data["stats"]
	_require_keys(stats, ["max_hp", "move_speed", "dash_speed", "dash_frames", "jump_velocity", "gravity", "weight"], path, res, "stats.")

	var assets: Dictionary = data["assets"]
	var timeline := int(data.get("format_version", 2)) >= 3
	if timeline:
		_require_keys(assets, ["alt_sheet", "ult_cutin"], path, res, "assets.")
		_require_file(str(assets.get("alt_sheet","")), path, "assets.alt_sheet", res)
	_require_keys(assets, ["spritesheet", "meta", "portrait"], path, res, "assets.")
	if res.ok:
		_require_file(str(assets["spritesheet"]), path, "assets.spritesheet", res)
		_require_file(str(assets["meta"]), path, "assets.meta", res)
		_require_file(str(assets["portrait"]), path, "assets.portrait", res)
		if assets.has("ult_cutin"):
			_require_file(str(assets["ult_cutin"]), path, "assets.ult_cutin", res)

	if data.has("presentation"):
		var pres_raw = data["presentation"]
		if typeof(pres_raw) != TYPE_DICTIONARY:
			res.add_error("[ContentLoader] %s field 'presentation' must be an Object" % path)
		else:
			var orb_raw = pres_raw.get("orbit_talismans", null)
			if orb_raw != null:
				if typeof(orb_raw) != TYPE_DICTIONARY:
					res.add_error("[ContentLoader] %s presentation.orbit_talismans must be an Object" % path)
				elif bool(orb_raw.get("enabled", false)):
					_require_file(str(orb_raw.get("texture", "")), path, "presentation.orbit_talismans.texture", res)

	if data.has("cast_points"):
		var cp_raw = data["cast_points"]
		if typeof(cp_raw) != TYPE_DICTIONARY:
			res.add_error("[ContentLoader] %s field 'cast_points' must be an Object" % path)
		else:
			for cpk in cp_raw.keys():
				var cpv = cp_raw[cpk]
				if typeof(cpv) != TYPE_ARRAY or (cpv as Array).size() < 2:
					res.add_error("[ContentLoader] %s cast_points.%s must be [x, y]" % [path, str(cpk)])

	var meta_dict: Dictionary = {}
	if res.ok:
		meta_dict = _read_json_dict(str(assets["meta"]), res)
		if res.ok:
			_require_keys(meta_dict, ["frame_size", "anchor", "columns", "animations"], str(assets["meta"]), res)
			if res.ok:
				var cols := int(meta_dict.get("columns", 0))
				var fs: Array = meta_dict.get("frame_size", [0, 0])
				if cols <= 0:
					res.add_error("[ContentLoader] %s field 'columns' must be > 0" % str(assets["meta"]))
				if fs.size() < 2 or int(fs[0]) <= 0 or int(fs[1]) <= 0:
					res.add_error("[ContentLoader] %s field 'frame_size' must be [w>0, h>0]" % str(assets["meta"]))

	var audio: Dictionary = data["audio"]
	if timeline:
		for key in ["heavy_swing", "launcher", "final_hit"]:
			_require_file(str(audio.get(key,"")), path, "audio.%s" % key, res)
	for key in ["swing", "light_hit", "heavy_hit", "special", "super"]:
		if not audio.has(key):
			res.add_error("[ContentLoader] %s missing required field 'audio.%s'" % [path, key])
		else:
			_require_file(str(audio[key]), path, "audio.%s" % key, res)

	var hook_path := str(data.get("hook", ""))
	if not hook_path.is_empty():
		_require_file(hook_path, path, "hook", res)

	var moves: Dictionary = data["moves"]
	for mv_id in REQUIRED_MOVES:
		if not moves.has(mv_id):
			res.add_error("[ContentLoader] %s missing required move 'moves.%s'" % [path, mv_id])

	# Strictly validate ALL moves present (required + optional like light_3 / light_back / heavy_back)
	for mv_id_raw in moves.keys():
		var mv_id := str(mv_id_raw)
		var mv_raw = moves[mv_id_raw]
		if typeof(mv_raw) != TYPE_DICTIONARY:
			res.add_error("[ContentLoader] %s moves.%s must be an Object" % [path, mv_id])
			continue
		var mv: Dictionary = mv_raw
		_require_keys(mv, ["display_name", "anim", "startup", "active", "recovery", "energy_cost", "cancel_into", "ai_tags", "ai_range", "blocks"], path, res, "moves.%s." % mv_id)
		if mv.has("energy_cost"):
			var ecost := int(mv["energy_cost"])
			if EXPECTED_ENERGY_COSTS.has(mv_id):
				var exp_cost := int(EXPECTED_ENERGY_COSTS[mv_id])
				if ecost != exp_cost:
					res.add_error("[ContentLoader] %s moves.%s.energy_cost must be %d (got %d)" % [path, mv_id, exp_cost, ecost])
			elif mv_id.begins_with("light_") or mv_id.begins_with("heavy_") or mv_id.begins_with("air_"):
				if ecost != 0:
					res.add_error("[ContentLoader] %s basic move moves.%s.energy_cost must be 0 (got %d)" % [path, mv_id, ecost])
			elif ecost < 0:
				res.add_error("[ContentLoader] %s moves.%s.energy_cost must be >= 0 (got %d)" % [path, mv_id, ecost])
		if meta_dict.has("animations"):
			var anims: Dictionary = meta_dict["animations"]
			var anim_key := str(mv.get("anim", ""))
			if not anims.has(anim_key):
				res.add_error("[ContentLoader] %s moves.%s.anim '%s' missing in %s" % [path, mv_id, anim_key, str(assets["meta"])])
		# Validate cancel_into targets
		var cancels: Array = mv.get("cancel_into", [])
		for cid in cancels:
			var c_str := str(cid)
			if not moves.has(c_str):
				res.add_error("[ContentLoader] %s moves.%s.cancel_into references unknown move '%s'" % [path, mv_id, c_str])
		# Validate optional chain_next
		if mv.has("chain_next"):
			var chain_str := str(mv["chain_next"])
			if not chain_str.is_empty():
				if not moves.has(chain_str):
					res.add_error("[ContentLoader] %s moves.%s.chain_next references unknown move '%s'" % [path, mv_id, chain_str])
				elif not cancels.has(chain_str):
					res.add_error("[ContentLoader] %s moves.%s.chain_next '%s' must also be listed in cancel_into" % [path, mv_id, chain_str])
		# Validate blocks
		var blocks = mv.get("blocks", [])
		if typeof(blocks) != TYPE_ARRAY:
			res.add_error("[ContentLoader] %s moves.%s.blocks must be an Array" % [path, mv_id])
		else:
			for bi in range(blocks.size()):
				var blk = blocks[bi]
				if typeof(blk) != TYPE_DICTIONARY:
					res.add_error("[ContentLoader] %s moves.%s.blocks[%d] must be an Object" % [path, mv_id, bi])
					continue
				var btype := str(blk.get("type", ""))
				if not VALID_BLOCK_TYPES.has(btype):
					res.add_error("[ContentLoader] %s moves.%s.blocks[%d] has invalid type '%s'" % [path, mv_id, bi, btype])
				if int(blk.get("frame", -1)) < 0:
					res.add_error("[ContentLoader] %s moves.%s.blocks[%d] requires non-negative integer 'frame'" % [path, mv_id, bi])
				if btype == "sfx":
					var skey := str(blk.get("key", ""))
					if not audio.has(skey) and not global_audio_keys.has(skey):
						res.add_error("[ContentLoader] %s moves.%s.blocks[%d] references unknown sfx key '%s'" % [path, mv_id, bi, skey])
				if blk.has("texture"):
					_require_file(str(blk["texture"]), path, "moves.%s.blocks[%d].texture" % [mv_id, bi], res)

	if timeline and res.ok:
		for id in moves:
			if moves[id].has("cinematic") or "super" in moves[id].ai_tags:
				var issue := V3.cinematic_error(moves[id])
				if not issue.is_empty():
					res.add_error("[ContentLoader] %s moves.%s.cinematic.%s" % [path,id,issue])
		for issue in V3.animation_errors(data, meta_dict):
			res.add_error("[ContentLoader] %s %s" % [assets.meta,issue])
	if res.ok:
		data["_meta"] = meta_dict
		res.data = data
	return res


static func load_stage(stage_id: String, base_dir: String = "res://content/stages") -> ValidationResult:
	var res := ValidationResult.new()
	var path := "%s/%s/stage.json" % [base_dir, stage_id]
	var data := _read_json_dict(path, res)
	if not res.ok:
		return res

	_require_keys(
		data,
		["id", "name", "worldview_label", "description", "bounds", "rim_light", "assets", "audio"],
		path,
		res
	)
	if not res.ok:
		return res

	if str(data["id"]) != stage_id:
		res.add_error("[ContentLoader] %s field 'id' ('%s') does not match directory '%s'" % [path, str(data["id"]), stage_id])

	_require_keys(data["bounds"], ["left", "right", "floor_y", "ceiling_y"], path, res, "bounds.")
	if int(data.get("format_version", 2)) >= 3:
		for issue in V3.stage_errors(data):
			res.add_error("[ContentLoader] %s %s" % [path,issue])
	_require_keys(data["rim_light"], ["color", "strength", "dir_x", "dir_y"], path, res, "rim_light.")

	var assets: Dictionary = data["assets"]
	for key in ["bg_far", "bg_mid", "floor", "thumbnail"]:
		if not assets.has(key):
			res.add_error("[ContentLoader] %s missing required field 'assets.%s'" % [path, key])
		else:
			_require_file(str(assets[key]), path, "assets.%s" % key, res)
	# Validate any optional asset explicitly declared
	for key in assets.keys():
		var k_str := str(key)
		if k_str in ["bg_far", "bg_mid", "floor", "thumbnail"]:
			continue
		var ap := str(assets[key])
		if not ap.is_empty():
			_require_file(ap, path, "assets.%s" % k_str, res)

	var audio: Dictionary = data["audio"]
	for key in audio.keys():
		var ap := str(audio[key])
		if not ap.is_empty():
			_require_file(ap, path, "audio.%s" % str(key), res)

	# Conditional strict checks based on enabled optional stage blocks
	var bw: Dictionary = data.get("bounce_walls", {})
	if bool(bw.get("enabled", false)):
		if not audio.has("wall_bounce") or str(audio["wall_bounce"]).is_empty():
			res.add_error("[ContentLoader] %s bounce_walls.enabled=true requires 'audio.wall_bounce'" % path)

	var hazards: Array = data.get("hazards", [])
	if not hazards.is_empty():
		if not assets.has("hazard_fx") or str(assets["hazard_fx"]).is_empty():
			res.add_error("[ContentLoader] %s non-empty 'hazards' requires 'assets.hazard_fx'" % path)
		for hk in ["hazard_warn", "hazard_blast"]:
			if not audio.has(hk) or str(audio[hk]).is_empty():
				res.add_error("[ContentLoader] %s non-empty 'hazards' requires 'audio.%s'" % [path, hk])

	var pickups: Array = data.get("pickups", [])
	if not pickups.is_empty():
		if not audio.has("buff_pickup") or str(audio["buff_pickup"]).is_empty():
			res.add_error("[ContentLoader] %s non-empty 'pickups' requires 'audio.buff_pickup'" % path)
	for pi in range(pickups.size()):
		var pd: Dictionary = pickups[pi]
		if not pd.has("energy_charge_gain") or int(pd["energy_charge_gain"]) < 0:
			res.add_error("[ContentLoader] %s pickups[%d] requires non-negative 'energy_charge_gain'" % [path, pi])

	var hook_path := str(data.get("hook", ""))
	if not hook_path.is_empty():
		_require_file(hook_path, path, "hook", res)

	if res.ok:
		res.data = data
	return res


static func _read_json_dict(path: String, res: ValidationResult) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		res.add_error("[ContentLoader] Missing JSON file: %s" % path)
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	var err := json.parse(txt)
	if err != OK:
		res.add_error("[ContentLoader] JSON parse error in %s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		res.add_error("[ContentLoader] Root JSON value in %s must be an Object/Dictionary" % path)
		return {}
	return json.data


static func _require_keys(dict: Dictionary, keys: Array, path: String, res: ValidationResult, prefix: String = "") -> void:
	for k in keys:
		if not dict.has(k):
			res.add_error("[ContentLoader] %s missing required field '%s%s'" % [path, prefix, str(k)])


static func _require_file(file_path: String, source_json: String, field_name: String, res: ValidationResult) -> void:
	if file_path.is_empty():
		res.add_error("[ContentLoader] %s field '%s' is empty" % [source_json, field_name])
		return
	var exists := FileAccess.file_exists(file_path) or ResourceLoader.exists(file_path)
	if not exists:
		res.add_error("[ContentLoader] %s field '%s' references missing file: %s" % [source_json, field_name, file_path])
