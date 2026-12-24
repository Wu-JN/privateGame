class_name BattleState
extends RefCounted
## Pure deterministic battle simulation state (zero rendering dependencies).
## Strictly generic: contains zero fighter-ID or stage-ID branches.

enum MatchPhase {
	ROUND_INTRO,
	FIGHTING,
	ROUND_OVER,
	MATCH_OVER,
}

enum FighterAction {
	IDLE,
	WALK,
	JUMP,
	CROUCH,
	DASH,
	GUARD,
	ATTACK,
	HITSTUN,
	BLOCKSTUN,
	KNOCKDOWN,
	WAKEUP,
	KO,
	VICTORY,
}


class FighterState extends RefCounted:
	const CHARGE_PER_POINT := 100

	var index: int = 0
	var fighter_id: String = ""
	var x: float = 0.0
	var y: float = 0.0
	var vx: float = 0.0
	var vy: float = 0.0
	var facing: int = 1
	var grounded: bool = true

	var hp: int = 1000
	var max_hp: int = 1000
	var max_energy_points: int = 3
	var energy_points: int = 0
	var energy_charge: int = 0 # 0..100 integer percent toward next energy orb
	var round_wins: int = 0

	var action: int = FighterAction.IDLE
	var state_frame: int = 0
	var anim_name: String = "idle"
	var anim_frame: int = 0

	var active_move_id: String = ""
	var move_frame: int = 0
	var move_hit_or_blocked: bool = false
	var hit_ids_connected: Array[String] = []
	var wall_bounce_armed: bool = false
	var wall_bounce_used_in_combo: bool = false
	var hard_knockdown_pending: bool = false

	var stun_frames: int = 0
	var invinc_frames: int = 0
	var dash_dir: int = 1
	var combo_count: int = 0
	var combo_damage: int = 0
	var last_input: VirtualInputFrame = null
	var buffer_prev_input: VirtualInputFrame = null
	var input_buffer: Array[VirtualInputFrame] = []
	var prev_move_x: int = 0
	var tap_dir: int = 0
	var tap_timer: int = 0

	var buff_atk_mult: float = 1.0
	var buff_speed_mult: float = 1.0
	var buff_frames: int = 0

	var flash_frames: int = 0
	var flash_color_hex: String = "#ffffff"
	var aura_frames: int = 0
	var aura_color_hex: String = "#ffffff"

	var hook_data: Dictionary = {}

	func can_spend_energy(cost: int) -> bool:
		return cost <= 0 or energy_points >= cost

	func spend_energy(cost: int) -> bool:
		if cost <= 0:
			return true
		if energy_points < cost:
			return false
		energy_points -= cost
		return true

	func add_energy_charge(delta: int) -> int:
		if delta <= 0 or energy_points >= max_energy_points:
			if energy_points >= max_energy_points:
				energy_charge = 0
			return 0
		energy_charge += delta
		var gained := 0
		while energy_charge >= CHARGE_PER_POINT and energy_points < max_energy_points:
			energy_charge -= CHARGE_PER_POINT
			energy_points += 1
			gained += 1
		if energy_points >= max_energy_points:
			energy_charge = 0
		return gained

	func add_energy_points(pts: int) -> void:
		if pts <= 0:
			return
		energy_points = clampi(energy_points + pts, 0, max_energy_points)
		if energy_points >= max_energy_points:
			energy_charge = 0

	func get_hurtbox_rect(data: Dictionary) -> Rect2:
		var is_crouch := action == FighterAction.CROUCH or (
			action == FighterAction.GUARD and last_input != null and last_input.is_down()
		)
		var box_key := "crouch_hurtbox" if is_crouch else "hurtbox"
		var b: Dictionary = data.get(box_key, {"x": -10, "y": -44, "w": 20, "h": 44})
		return Rect2(x + float(b["x"]), y + float(b["y"]), float(b["w"]), float(b["h"]))

	func get_pushbox_rect(data: Dictionary) -> Rect2:
		var b: Dictionary = data.get("pushbox", {"x": -9, "y": -38, "w": 18, "h": 38})
		return Rect2(x + float(b["x"]), y + float(b["y"]), float(b["w"]), float(b["h"]))

	func to_dict() -> Dictionary:
		var buf_arr: Array = []
		for bi in input_buffer:
			buf_arr.append([bi.move_x, bi.move_y, bi.buttons])
		return {
			"index": index,
			"fighter_id": fighter_id,
			"x": x,
			"y": y,
			"vx": vx,
			"vy": vy,
			"facing": facing,
			"grounded": grounded,
			"hp": hp,
			"max_hp": max_hp,
			"max_energy_points": max_energy_points,
			"energy_points": energy_points,
			"energy_charge": energy_charge,
			"round_wins": round_wins,
			"action": action,
			"state_frame": state_frame,
			"anim_name": anim_name,
			"anim_frame": anim_frame,
			"active_move_id": active_move_id,
			"move_frame": move_frame,
			"move_hit_or_blocked": move_hit_or_blocked,
			"hit_ids_connected": hit_ids_connected.duplicate(),
			"wall_bounce_armed": wall_bounce_armed,
			"wall_bounce_used_in_combo": wall_bounce_used_in_combo,
			"hard_knockdown_pending": hard_knockdown_pending,
			"stun_frames": stun_frames,
			"invinc_frames": invinc_frames,
			"dash_dir": dash_dir,
			"combo_count": combo_count,
			"combo_damage": combo_damage,
			"last_input": [last_input.move_x, last_input.move_y, last_input.buttons] if last_input != null else [0, 0, 0],
			"buffer_prev_input": [buffer_prev_input.move_x, buffer_prev_input.move_y, buffer_prev_input.buttons] if buffer_prev_input != null else [0, 0, 0],
			"input_buffer": buf_arr,
			"prev_move_x": prev_move_x,
			"tap_dir": tap_dir,
			"tap_timer": tap_timer,
			"buff_atk_mult": buff_atk_mult,
			"buff_speed_mult": buff_speed_mult,
			"buff_frames": buff_frames,
			"flash_frames": flash_frames,
			"flash_color_hex": flash_color_hex,
			"aura_frames": aura_frames,
			"aura_color_hex": aura_color_hex,
			"hook_data": hook_data.duplicate(true),
		}

	func from_dict(d: Dictionary) -> void:
		index = int(d["index"])
		fighter_id = str(d["fighter_id"])
		x = float(d["x"])
		y = float(d["y"])
		vx = float(d["vx"])
		vy = float(d["vy"])
		facing = int(d["facing"])
		grounded = bool(d["grounded"])
		hp = int(d["hp"])
		max_hp = int(d["max_hp"])
		max_energy_points = int(d["max_energy_points"])
		energy_points = int(d["energy_points"])
		energy_charge = int(d["energy_charge"])
		round_wins = int(d["round_wins"])
		action = int(d["action"])
		state_frame = int(d["state_frame"])
		anim_name = str(d["anim_name"])
		anim_frame = int(d["anim_frame"])
		active_move_id = str(d["active_move_id"])
		move_frame = int(d["move_frame"])
		move_hit_or_blocked = bool(d["move_hit_or_blocked"])
		hit_ids_connected.clear()
		for hid in d.get("hit_ids_connected", []):
			hit_ids_connected.append(str(hid))
		wall_bounce_armed = bool(d["wall_bounce_armed"])
		wall_bounce_used_in_combo = bool(d["wall_bounce_used_in_combo"])
		hard_knockdown_pending = bool(d["hard_knockdown_pending"])
		stun_frames = int(d["stun_frames"])
		invinc_frames = int(d["invinc_frames"])
		dash_dir = int(d["dash_dir"])
		combo_count = int(d["combo_count"])
		combo_damage = int(d["combo_damage"])
		var li: Array = d.get("last_input", [0, 0, 0])
		last_input = VirtualInputFrame.new(int(li[0]), int(li[1]), int(li[2]))
		var bpi: Array = d.get("buffer_prev_input", [0, 0, 0])
		buffer_prev_input = VirtualInputFrame.new(int(bpi[0]), int(bpi[1]), int(bpi[2]))
		input_buffer.clear()
		for bi in d.get("input_buffer", []):
			input_buffer.append(VirtualInputFrame.new(int(bi[0]), int(bi[1]), int(bi[2])))
		prev_move_x = int(d["prev_move_x"])
		tap_dir = int(d["tap_dir"])
		tap_timer = int(d["tap_timer"])
		buff_atk_mult = float(d["buff_atk_mult"])
		buff_speed_mult = float(d["buff_speed_mult"])
		buff_frames = int(d["buff_frames"])
		flash_frames = int(d["flash_frames"])
		flash_color_hex = str(d["flash_color_hex"])
		aura_frames = int(d["aura_frames"])
		aura_color_hex = str(d["aura_color_hex"])
		hook_data = (d.get("hook_data", {}) as Dictionary).duplicate(true)


class ProjectileState extends RefCounted:
	var uid: int = 0
	var owner_index: int = 0
	var proj_id: String = ""
	var source_move_id: String = ""
	var damage_mult: float = 1.0
	var x: float = 0.0
	var y: float = 0.0
	var vx: float = 0.0
	var vy: float = 0.0
	var radius: float = 10.0
	var lifetime: int = 90
	var damage: int = 80
	var chip_damage: int = 12
	var hitstun: int = 18
	var blockstun: int = 12
	var hitstop: int = 6
	var knockback_x: float = 140.0
	var knockback_y: float = -40.0
	var strength: String = "special"
	var energy_gain: int = 0
	var color_hex: String = "#4ef2d2"
	var visual_style: String = "orb"
	var texture_path: String = ""
	var visual_scale: float = 1.0
	var consume_orbit: bool = false
	var active: bool = true

	func to_dict() -> Dictionary:
		return {
			"uid": uid, "owner_index": owner_index, "proj_id": proj_id,
			"source_move_id": source_move_id, "damage_mult": damage_mult,
			"x": x, "y": y, "vx": vx, "vy": vy, "radius": radius,
			"lifetime": lifetime, "damage": damage, "chip_damage": chip_damage,
			"hitstun": hitstun, "blockstun": blockstun, "hitstop": hitstop,
			"knockback_x": knockback_x, "knockback_y": knockback_y,
			"strength": strength, "energy_gain": energy_gain,
			"color_hex": color_hex, "visual_style": visual_style,
			"texture_path": texture_path, "visual_scale": visual_scale,
			"consume_orbit": consume_orbit, "active": active,
		}

	func from_dict(d: Dictionary) -> void:
		uid = int(d["uid"])
		owner_index = int(d["owner_index"])
		proj_id = str(d["proj_id"])
		source_move_id = str(d.get("source_move_id", ""))
		damage_mult = float(d.get("damage_mult", 1.0))
		x = float(d["x"])
		y = float(d["y"])
		vx = float(d["vx"])
		vy = float(d["vy"])
		radius = float(d["radius"])
		lifetime = int(d["lifetime"])
		damage = int(d["damage"])
		chip_damage = int(d["chip_damage"])
		hitstun = int(d["hitstun"])
		blockstun = int(d["blockstun"])
		hitstop = int(d["hitstop"])
		knockback_x = float(d["knockback_x"])
		knockback_y = float(d["knockback_y"])
		strength = str(d["strength"])
		energy_gain = int(d["energy_gain"])
		color_hex = str(d["color_hex"])
		visual_style = str(d.get("visual_style", "orb"))
		texture_path = str(d.get("texture_path", ""))
		visual_scale = float(d.get("visual_scale", 1.0))
		consume_orbit = bool(d.get("consume_orbit", false))
		active = bool(d["active"])


class HazardState extends RefCounted:
	var uid: int = 0
	var hazard_id: String = ""
	var x: float = 240.0
	var width: float = 54.0
	var state: String = "warning" # "warning" or "active"
	var timer: int = 90
	var active_frames: int = 18
	var damage: int = 75
	var knockback_x: float = 110.0
	var knockback_y: float = -230.0
	var hitstun: int = 22
	var color_hex: String = "#ff55a3"
	var hit_indices: Array[int] = []

	func to_dict() -> Dictionary:
		return {
			"uid": uid, "hazard_id": hazard_id, "x": x, "width": width,
			"state": state, "timer": timer, "active_frames": active_frames,
			"damage": damage, "knockback_x": knockback_x, "knockback_y": knockback_y,
			"hitstun": hitstun, "color_hex": color_hex,
			"hit_indices": hit_indices.duplicate(),
		}

	func from_dict(d: Dictionary) -> void:
		uid = int(d["uid"])
		hazard_id = str(d["hazard_id"])
		x = float(d["x"])
		width = float(d["width"])
		state = str(d["state"])
		timer = int(d["timer"])
		active_frames = int(d["active_frames"])
		damage = int(d["damage"])
		knockback_x = float(d["knockback_x"])
		knockback_y = float(d["knockback_y"])
		hitstun = int(d["hitstun"])
		color_hex = str(d["color_hex"])
		hit_indices.clear()
		for hi in d.get("hit_indices", []):
			hit_indices.append(int(hi))


class PickupState extends RefCounted:
	var uid: int = 0
	var pickup_id: String = ""
	var x: float = 240.0
	var y: float = 200.0
	var radius: float = 14.0
	var lifetime: int = 360
	var energy_charge_gain: int = 60
	var energy_points_gain: int = 0
	var heal: int = 0
	var buff_duration_frames: int = 300
	var buff_atk_mult: float = 1.15
	var color_hex: String = "#4ef2d2"

	func to_dict() -> Dictionary:
		return {
			"uid": uid, "pickup_id": pickup_id, "x": x, "y": y,
			"radius": radius, "lifetime": lifetime,
			"energy_charge_gain": energy_charge_gain,
			"energy_points_gain": energy_points_gain,
			"heal": heal, "buff_duration_frames": buff_duration_frames,
			"buff_atk_mult": buff_atk_mult, "color_hex": color_hex,
		}

	func from_dict(d: Dictionary) -> void:
		uid = int(d["uid"])
		pickup_id = str(d["pickup_id"])
		x = float(d["x"])
		y = float(d["y"])
		radius = float(d["radius"])
		lifetime = int(d["lifetime"])
		energy_charge_gain = int(d["energy_charge_gain"])
		energy_points_gain = int(d["energy_points_gain"])
		heal = int(d["heal"])
		buff_duration_frames = int(d["buff_duration_frames"])
		buff_atk_mult = float(d["buff_atk_mult"])
		color_hex = str(d["color_hex"])


var tick: int = 0
var phase: int = MatchPhase.ROUND_INTRO
var phase_timer: int = 60
var round_number: int = 1
var round_timer_frames: int = 5940 # 99s * 60Hz
var round_winner: int = -1 # -1 = draw / none, 0 = P1, 1 = P2
var match_winner: int = -1
var finish_reason: String = "" # "KO" or "TIME_OVER"

var hitstop_frames: int = 0
var super_freeze_frames: int = 0
var super_freeze_owner: int = -1
var super_freeze_banner: String = ""

var stage_left: float = 22.0
var stage_right: float = 458.0
var floor_y: float = 236.0
var ceiling_y: float = 16.0
var stage_rim_color_hex: String = "#7b6dff"
var stage_rim_strength: float = 0.42
var wall_flash_left: int = 0
var wall_flash_right: int = 0

var next_uid: int = 1
var fighters: Array[FighterState] = []
var projectiles: Array[ProjectileState] = []
var hazards: Array[HazardState] = []
var pickups: Array[PickupState] = []
var hazard_cooldowns: Array[int] = []
var pickup_cooldowns: Array[int] = []
var events: Array[Dictionary] = []

var rng_state_snapshot: int = 0


func alloc_uid() -> int:
	var id := next_uid
	next_uid += 1
	return id


func to_dict() -> Dictionary:
	var f_arr: Array = []
	for f in fighters:
		f_arr.append(f.to_dict())
	var pr_arr: Array = []
	for pr in projectiles:
		pr_arr.append(pr.to_dict())
	var hz_arr: Array = []
	for hz in hazards:
		hz_arr.append(hz.to_dict())
	var pk_arr: Array = []
	for pk in pickups:
		pk_arr.append(pk.to_dict())
	return {
		"tick": tick,
		"phase": phase,
		"phase_timer": phase_timer,
		"round_number": round_number,
		"round_timer_frames": round_timer_frames,
		"round_winner": round_winner,
		"match_winner": match_winner,
		"finish_reason": finish_reason,
		"hitstop_frames": hitstop_frames,
		"super_freeze_frames": super_freeze_frames,
		"super_freeze_owner": super_freeze_owner,
		"super_freeze_banner": super_freeze_banner,
		"stage_left": stage_left,
		"stage_right": stage_right,
		"floor_y": floor_y,
		"ceiling_y": ceiling_y,
		"stage_rim_color_hex": stage_rim_color_hex,
		"stage_rim_strength": stage_rim_strength,
		"wall_flash_left": wall_flash_left,
		"wall_flash_right": wall_flash_right,
		"next_uid": next_uid,
		"fighters": f_arr,
		"projectiles": pr_arr,
		"hazards": hz_arr,
		"pickups": pk_arr,
		"hazard_cooldowns": hazard_cooldowns.duplicate(),
		"pickup_cooldowns": pickup_cooldowns.duplicate(),
		"rng_state_snapshot": rng_state_snapshot,
	}


func from_dict(d: Dictionary) -> void:
	tick = int(d["tick"])
	phase = int(d["phase"])
	phase_timer = int(d["phase_timer"])
	round_number = int(d["round_number"])
	round_timer_frames = int(d["round_timer_frames"])
	round_winner = int(d["round_winner"])
	match_winner = int(d["match_winner"])
	finish_reason = str(d["finish_reason"])
	hitstop_frames = int(d["hitstop_frames"])
	super_freeze_frames = int(d["super_freeze_frames"])
	super_freeze_owner = int(d["super_freeze_owner"])
	super_freeze_banner = str(d["super_freeze_banner"])
	stage_left = float(d["stage_left"])
	stage_right = float(d["stage_right"])
	floor_y = float(d["floor_y"])
	ceiling_y = float(d["ceiling_y"])
	stage_rim_color_hex = str(d["stage_rim_color_hex"])
	stage_rim_strength = float(d["stage_rim_strength"])
	wall_flash_left = int(d["wall_flash_left"])
	wall_flash_right = int(d["wall_flash_right"])
	next_uid = int(d["next_uid"])
	fighters.clear()
	for fd in d.get("fighters", []):
		var fs := FighterState.new()
		fs.from_dict(fd)
		fighters.append(fs)
	projectiles.clear()
	for prd in d.get("projectiles", []):
		var pr := ProjectileState.new()
		pr.from_dict(prd)
		projectiles.append(pr)
	hazards.clear()
	for hzd in d.get("hazards", []):
		var hz := HazardState.new()
		hz.from_dict(hzd)
		hazards.append(hz)
	pickups.clear()
	for pkd in d.get("pickups", []):
		var pk := PickupState.new()
		pk.from_dict(pkd)
		pickups.append(pk)
	hazard_cooldowns.clear()
	for hc in d.get("hazard_cooldowns", []):
		hazard_cooldowns.append(int(hc))
	pickup_cooldowns.clear()
	for pc in d.get("pickup_cooldowns", []):
		pickup_cooldowns.append(int(pc))
	events.clear()
	rng_state_snapshot = int(d["rng_state_snapshot"])


func to_public_snapshot(viewer_index: int, fighter_data_arr: Array = []) -> Dictionary:
	## Public snapshot exposed to Bot AI (no raw unexecuted player input leaks!).
	var opp_index := 1 - viewer_index
	var me := fighters[viewer_index]
	var opp := fighters[opp_index]

	var opp_in_recovery := false
	if opp.action == FighterAction.ATTACK and fighter_data_arr.size() > opp_index:
		var opp_moves: Dictionary = (fighter_data_arr[opp_index] as Dictionary).get("moves", {})
		var opp_mv: Dictionary = opp_moves.get(opp.active_move_id, {})
		if not opp_mv.is_empty():
			var end_active := int(opp_mv.get("startup", 0)) + int(opp_mv.get("active", 0))
			opp_in_recovery = opp.move_frame >= end_active

	var pub_hazards: Array[Dictionary] = []
	for h in hazards:
		pub_hazards.append({
			"x": h.x,
			"width": h.width,
			"state": h.state,
			"timer": h.timer,
		})
	var pub_pickups: Array[Dictionary] = []
	for p in pickups:
		pub_pickups.append({
			"x": p.x,
			"y": p.y,
			"radius": p.radius,
			"lifetime": p.lifetime,
		})
	var pub_projs: Array[Dictionary] = []
	for pr in projectiles:
		pub_projs.append({
			"owner_index": pr.owner_index,
			"x": pr.x,
			"y": pr.y,
			"vx": pr.vx,
			"radius": pr.radius,
		})
	return {
		"tick": tick,
		"phase": phase,
		"stage_left": stage_left,
		"stage_right": stage_right,
		"floor_y": floor_y,
		"me": {
			"x": me.x,
			"y": me.y,
			"vx": me.vx,
			"vy": me.vy,
			"facing": me.facing,
			"grounded": me.grounded,
			"hp": me.hp,
			"max_hp": me.max_hp,
			"energy_points": me.energy_points,
			"energy_charge": me.energy_charge,
			"max_energy_points": me.max_energy_points,
			"action": me.action,
			"active_move_id": me.active_move_id,
			"move_frame": me.move_frame,
			"move_hit_or_blocked": me.move_hit_or_blocked,
			"buff_frames": me.buff_frames,
		},
		"opp": {
			"x": opp.x,
			"y": opp.y,
			"vx": opp.vx,
			"vy": opp.vy,
			"facing": opp.facing,
			"grounded": opp.grounded,
			"hp": opp.hp,
			"max_hp": opp.max_hp,
			"energy_points": opp.energy_points,
			"energy_charge": opp.energy_charge,
			"max_energy_points": opp.max_energy_points,
			"action": opp.action,
			"active_move_id": opp.active_move_id,
			"move_frame": opp.move_frame,
			"opp_in_recovery": opp_in_recovery,
			"stun_frames": opp.stun_frames,
		},
		"hazards": pub_hazards,
		"pickups": pub_pickups,
		"projectiles": pub_projs,
	}


func compute_state_hash() -> int:
	## Deterministic 32-bit FNV-1a style hash over full core combat state.
	var h: int = 2166136261 & 0xFFFFFFFF
	h = _mix(h, tick)
	h = _mix(h, phase)
	h = _mix(h, round_timer_frames)
	h = _mix(h, round_number)
	h = _mix(h, hitstop_frames)
	h = _mix(h, super_freeze_frames)
	h = _mix(h, rng_state_snapshot)
	h = _mix(h, wall_flash_left)
	h = _mix(h, wall_flash_right)
	for f in fighters:
		h = _mix(h, int(round(f.x * 100.0)))
		h = _mix(h, int(round(f.y * 100.0)))
		h = _mix(h, int(round(f.vx * 100.0)))
		h = _mix(h, int(round(f.vy * 100.0)))
		h = _mix(h, f.facing)
		h = _mix(h, 1 if f.grounded else 0)
		h = _mix(h, f.hp)
		h = _mix(h, f.max_energy_points)
		h = _mix(h, f.energy_points)
		h = _mix(h, f.energy_charge)
		h = _mix(h, f.round_wins)
		h = _mix(h, f.action)
		h = _mix(h, f.move_frame)
		h = _mix(h, f.invinc_frames)
		h = _mix(h, f.stun_frames)
		h = _mix(h, f.combo_count)
		h = _mix(h, 1 if f.wall_bounce_armed else 0)
		h = _mix(h, 1 if f.wall_bounce_used_in_combo else 0)
		h = _mix(h, 1 if f.hard_knockdown_pending else 0)
		h = _mix(h, f.buff_frames)
		h = _mix(h, int(round(f.buff_atk_mult * 100.0)))
		h = _mix(h, int(round(f.buff_speed_mult * 100.0)))
		h = _mix_str(h, f.active_move_id)
		h = _mix(h, f.hit_ids_connected.size())
		for hid in f.hit_ids_connected:
			h = _mix_str(h, hid)
		var hk_keys: Array = f.hook_data.keys()
		hk_keys.sort()
		for k in hk_keys:
			h = _mix_str(h, str(k))
			h = _mix_str(h, str(f.hook_data[k]))
	h = _mix(h, projectiles.size())
	for pr in projectiles:
		h = _mix(h, pr.uid)
		h = _mix(h, int(round(pr.x * 100.0)))
		h = _mix(h, int(round(pr.y * 100.0)))
		h = _mix(h, int(round(pr.damage_mult * 100.0)))
		h = _mix(h, pr.energy_gain)
		h = _mix_str(h, pr.visual_style)
	h = _mix(h, hazards.size())
	for hz in hazards:
		h = _mix(h, int(round(hz.x * 100.0)))
		h = _mix_str(h, hz.state)
		h = _mix(h, hz.timer)
	h = _mix(h, pickups.size())
	for pk in pickups:
		h = _mix(h, int(round(pk.x * 100.0)))
		h = _mix(h, int(round(pk.y * 100.0)))
		h = _mix(h, pk.lifetime)
		h = _mix(h, pk.energy_charge_gain)
		h = _mix(h, pk.energy_points_gain)
	return h & 0xFFFFFFFF


static func _mix(h: int, val: int) -> int:
	var x := (h ^ (val & 0xFFFFFFFF)) & 0xFFFFFFFF
	return (x * 16777619) & 0xFFFFFFFF


static func _mix_str(h: int, s: String) -> int:
	var x := h
	for i in range(s.length()):
		x = _mix(x, s.unicode_at(i))
	return x
