class_name BotAI
extends InputProvider
## Generic 3-tier Bot AI ("easy", "medium", "hard") for Schema v3.0.
## Strictly obeys AGENTS.md §4:
##   - Zero fighter-ID or stage-ID hardcoding.
##   - Reads ONLY public BattleState snapshots + generic move tags/frame data/energy_cost.
##   - Never reads player's raw unexecuted inputs ("no input reading").

var difficulty: String = "medium"
var fighter_data: Dictionary = {}
var all_fighter_data: Array = []
var rng: DeterministicRng
var debug_intent: String = "IDLE"

var _profile: Dictionary = {}
var _snapshot_queue: Array[Dictionary] = []
var _decision_timer: int = 0
var _held_input: VirtualInputFrame = null
var _cancel_attempted: bool = false
var _current_reaction_delay: int = 12


func _init(p_difficulty: String = "medium", p_fighter_data: Dictionary = {}, p_seed: int = 777) -> void:
	difficulty = p_difficulty
	fighter_data = p_fighter_data
	rng = DeterministicRng.new(p_seed)
	_held_input = VirtualInputFrame.new()
	_configure_profile(difficulty)


func set_fighter_data_context(data_arr: Array) -> void:
	all_fighter_data = data_arr


func _configure_profile(diff: String) -> void:
	match diff:
		"easy":
			_profile = {
				"reaction_min": 18,
				"reaction_max": 26,
				"interval_min": 20,
				"interval_max": 35,
				"idle_prob": 0.35,
				"guard_prob": 0.15,
				"combo_prob": 0.12,
				"dodge_hazard_prob": 0.0,
				"seek_pickup_prob": 0.0,
				"punish_prob": 0.15,
				"anti_air_prob": 0.10,
				"skill_prob": 0.28,
				"super_prob": 0.25,
				"spatial_prob": 0.0,
			}
		"hard":
			_profile = {
				"reaction_min": 5,
				"reaction_max": 8,
				"interval_min": 4,
				"interval_max": 8,
				"idle_prob": 0.02,
				"guard_prob": 0.78,
				"combo_prob": 0.85,
				"dodge_hazard_prob": 0.95,
				"seek_pickup_prob": 0.85,
				"punish_prob": 0.88,
				"anti_air_prob": 0.78,
				"skill_prob": 0.75,
				"super_prob": 0.82,
				"spatial_prob": 0.80,
			}
		_:
			_profile = {
				"reaction_min": 10,
				"reaction_max": 15,
				"interval_min": 10,
				"interval_max": 16,
				"idle_prob": 0.12,
				"guard_prob": 0.50,
				"combo_prob": 0.55,
				"dodge_hazard_prob": 0.70,
				"seek_pickup_prob": 0.30,
				"punish_prob": 0.45,
				"anti_air_prob": 0.42,
				"skill_prob": 0.50,
				"super_prob": 0.55,
				"spatial_prob": 0.35,
			}
	_current_reaction_delay = rng.next_range(int(_profile["reaction_min"]), int(_profile["reaction_max"]))


func reset() -> void:
	_snapshot_queue.clear()
	_decision_timer = 0
	_held_input = VirtualInputFrame.new()
	_cancel_attempted = false
	debug_intent = "IDLE"


func sample_input(state_obj: RefCounted, player_index: int) -> VirtualInputFrame:
	var state := state_obj as BattleState
	if state == null or state.phase != BattleState.MatchPhase.FIGHTING:
		if not _snapshot_queue.is_empty():
			reset()
		debug_intent = "WAIT"
		return VirtualInputFrame.new()

	# Pause decision and observation clocks. Never replay the previous tap.
	if state.hitstop_frames > 0 or state.super_freeze_frames > 0:
		return _held_direction()

	var current := state.to_public_snapshot(player_index, all_fighter_data)
	_snapshot_queue.push_back(current)
	while _snapshot_queue.size() > int(_profile["reaction_max"]) + 1:
		_snapshot_queue.pop_front()
	if _snapshot_queue.size() <= _current_reaction_delay:
		return VirtualInputFrame.new()
	var snap: Dictionary = _snapshot_queue[_snapshot_queue.size() - _current_reaction_delay - 1]

	# The bot may confirm its own hit, but the opponent and arena are delayed.
	# Roll intent once per opening, not every frame of a long recovery.
	var me: Dictionary = current["me"]
	if int(me["action"]) == BattleState.FighterAction.ATTACK:
		if not bool(me["move_hit_or_blocked"]):
			_cancel_attempted = false
		elif not _cancel_attempted:
			var cancel := _try_self_cancel(me, snap)
			if cancel != null:
				return cancel
		return _held_direction()
	_cancel_attempted = false
	_decision_timer -= 1
	if _decision_timer <= 0:
		_decision_timer = rng.next_range(int(_profile["interval_min"]), int(_profile["interval_max"]))
		_current_reaction_delay = rng.next_range(int(_profile["reaction_min"]), int(_profile["reaction_max"]))
		_held_input = _decide(snap, player_index)
		return _held_input.clone()
	return _held_direction()


func _held_direction() -> VirtualInputFrame:
	var keep := _held_input.buttons & VirtualInputFrame.BTN_BLOCK
	return VirtualInputFrame.new(_held_input.move_x, _held_input.move_y, keep)


func _try_self_cancel(me: Dictionary, snap: Dictionary) -> VirtualInputFrame:
	var moves: Dictionary = fighter_data.get("moves", {})
	var curr_mv: Dictionary = moves.get(me["active_move_id"], {})
	var cancels: Array = curr_mv.get("cancel_into", [])
	if cancels.is_empty():
		return null
	var blocked := bool(me["move_blocked"])
	if curr_mv.has("cancel_windows"):
		var window: Array = curr_mv["cancel_windows"]["block" if blocked else "hit"]
		var next_frame := int(me["move_frame"]) + 1
		if window.is_empty() or next_frame < int(window[0]) or next_frame > int(window[1]):
			return null
	_cancel_attempted = true
	if rng.next_float() >= float(_profile["combo_prob"]):
		return null
	var dist := absf(float(snap["opp"]["x"]) - float(me["x"]))
	var pts := int(me["energy_points"])
	var chain_id := str(curr_mv.get("chain_next", ""))
	if not chain_id.is_empty() and cancels.has(chain_id) and dist < _move_range(moves, chain_id, 52.0):
		if blocked or rng.next_float() < 0.65:
			debug_intent = "CANCEL_CHAIN"
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT)
	if blocked and curr_mv.has("cancel_windows"):
		return null
	if cancels.has("skill_3") and _can_afford(moves, "skill_3", pts) and dist < _move_range(moves, "skill_3", 145.0) and rng.next_float() < float(_profile["super_prob"]):
		debug_intent = "CANCEL_S3"
		return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S3)
	if cancels.has("heavy_neutral") and dist < _move_range(moves, "heavy_neutral", 65.0):
		debug_intent = "CANCEL_HEAVY"
		return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY)
	if cancels.has("skill_2") and _can_afford(moves, "skill_2", pts) and dist < _move_range(moves, "skill_2", 130.0):
		debug_intent = "CANCEL_S2"
		return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S2)
	if cancels.has("skill_1") and _can_afford(moves, "skill_1", pts):
		debug_intent = "CANCEL_S1"
		return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S1)
	return null


func _decide(snap: Dictionary, viewer_index: int) -> VirtualInputFrame:
	var me: Dictionary = snap["me"]
	var opp: Dictionary = snap["opp"]
	var moves: Dictionary = fighter_data.get("moves", {})

	var my_x := float(me["x"])
	var opp_x := float(opp["x"])
	var stage_left := float(snap["stage_left"])
	var stage_right := float(snap["stage_right"])
	var facing := int(me["facing"])
	var dir_to_opp := 1 if opp_x >= my_x else -1
	var dist := absf(opp_x - my_x)
	var opp_action := int(opp["action"])
	var opp_in_recovery := bool(opp.get("opp_in_recovery", false))
	var my_pts := int(me["energy_points"])

	# 1. Avoid telegraphed stage hazards
	var hazards: Array = snap["hazards"]
	if not hazards.is_empty() and rng.next_float() < float(_profile["dodge_hazard_prob"]):
		for hz in hazards:
			var hx := float(hz["x"])
			var hw := float(hz["width"])
			if absf(my_x - hx) < hw * 0.65 + 16.0:
				var away := -1 if my_x < hx else 1
				if my_x - stage_left < 36.0:
					away = 1
				elif stage_right - my_x < 36.0:
					away = -1
				debug_intent = "DODGE_HAZARD"
				return VirtualInputFrame.new(away, 0, VirtualInputFrame.BTN_DASH if rng.next_float() < 0.6 else 0)

	# 2. Block incoming enemy projectiles or close attacks
	var projs: Array = snap["projectiles"]
	for pr in projs:
		if int(pr["owner_index"]) != viewer_index and absf(float(pr["x"]) - my_x) < 76.0:
			var moving_toward := (float(pr["vx"]) > 0.0 and float(pr["x"]) < my_x) or (float(pr["vx"]) < 0.0 and float(pr["x"]) > my_x)
			if moving_toward and rng.next_float() < float(_profile["guard_prob"]):
				debug_intent = "BLOCK_PROJ"
				return VirtualInputFrame.new(-dir_to_opp, 0, VirtualInputFrame.BTN_BLOCK)

	if opp_action == BattleState.FighterAction.ATTACK and not opp_in_recovery and dist < 86.0:
		if rng.next_float() < float(_profile["guard_prob"]):
			debug_intent = "BLOCK"
			return VirtualInputFrame.new(-dir_to_opp, 0, VirtualInputFrame.BTN_BLOCK)

	# A warning is enough for a skilled opponent to move toward the plate.
	# Once inside, hold a legal grounded stance unless the rival contests it.
	var zone: Dictionary = snap["zone"]
	if zone.get("phase", "") in ["warning", "active"] and my_pts < int(me["max_energy_points"]):
		var center := float(zone["x"])
		var half_width := float(zone["width"]) * 0.5
		var seek := float(_profile["seek_pickup_prob"])
		if seek > 0.0 and (int(zone["owner"]) == viewer_index or rng.next_float() < seek):
			if absf(my_x - center) > half_width - 6.0 and dist > 45.0:
				debug_intent = "SEEK_ZONE"
				var dash := absf(my_x - center) > 110.0 and seek >= 0.7
				return VirtualInputFrame.new(1 if center > my_x else -1, 0, VirtualInputFrame.BTN_DASH if dash else 0)
			if absf(my_x - center) <= half_width and absf(opp_x - center) > half_width:
				debug_intent = "HOLD_ZONE"
				return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_BLOCK)

	# 3. Intentional idle pause (stronger on Easy)
	if rng.next_float() < float(_profile["idle_prob"]):
		debug_intent = "IDLE"
		return VirtualInputFrame.new(0, 0, 0)

	# 4. Anti-air jumping opponent using generic "anti_air" tag (free or affordable)
	if not bool(opp["grounded"]) and dist < 76.0 and rng.next_float() < float(_profile["anti_air_prob"]):
		var aa_mv := _find_affordable_move_with_tag(moves, "anti_air", my_pts)
		if not aa_mv.is_empty():
			debug_intent = "ANTI_AIR"
			return _input_for_move(aa_mv, facing)

	# 5. S3 finisher when 3 energy points ready
	if _can_afford(moves, "skill_3", my_pts) and dist < _move_range(moves, "skill_3", 145.0) and rng.next_float() < float(_profile["super_prob"]):
		debug_intent = "SKILL_3"
		return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S3)

	# 6. Punish opponent specifically during verified recovery frames
	if opp_action == BattleState.FighterAction.ATTACK and opp_in_recovery and dist < 135.0:
		if rng.next_float() < float(_profile["punish_prob"]):
			debug_intent = "PUNISH"
			if dist < _move_range(moves, "heavy_neutral", 60.0):
				return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY)
			if _can_afford(moves, "skill_2", my_pts) and dist <= _move_range(moves, "skill_2", 130.0):
				return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S2)
			return VirtualInputFrame.new(facing, 0, VirtualInputFrame.BTN_HEAVY)

	# 7. Guard break pressure against blocking opponent
	if opp_action == BattleState.FighterAction.GUARD and dist <= _move_range(moves, "heavy_forward", 112.0):
		var gb_mv := _find_affordable_move_with_tag(moves, "guard_break", my_pts)
		if not gb_mv.is_empty() and rng.next_float() < float(_profile["spatial_prob"]):
			debug_intent = "GUARD_BREAK"
			return _input_for_move(gb_mv, facing)

	# 8. Spatial strategy (Hard/Medium): push opponent toward Bounce Wall or active Hazard
	if rng.next_float() < float(_profile["spatial_prob"]):
		var wall_dist := stage_right - opp_x if dir_to_opp > 0 else opp_x - stage_left
		var opp_near_wall := bool(snap["bounce_walls_enabled"]) and wall_dist < 75.0 and not bool(opp["wall_bounce_used_in_combo"])
		var opp_near_hazard := false
		for hz in hazards:
			if absf(opp_x - float(hz["x"])) < float(hz["width"]) * 0.9 + 28.0:
				opp_near_hazard = true
		if opp_near_wall or opp_near_hazard:
			var wb_mv := _find_affordable_move_with_tag(moves, "wall_bounce", my_pts)
			if not wb_mv.is_empty() and dist <= _move_range(moves, wb_mv, 125.0):
				debug_intent = "WALL_PRESSURE" if opp_near_wall else "HAZARD_PUSH"
				return _input_for_move(wb_mv, facing)

	# 9. Seek nearby Energy Orb pickup
	var pickups: Array = snap["pickups"]
	if not pickups.is_empty() and rng.next_float() < float(_profile["seek_pickup_prob"]):
		var pk: Dictionary = pickups[0]
		var px := float(pk["x"])
		if absf(px - my_x) > 12.0:
			debug_intent = "SEEK_PICKUP"
			return VirtualInputFrame.new(1 if px > my_x else -1, 0, 0)

	# 10. Range-based footsies driven by move metadata & available energy
	var light_range := _move_range(moves, "light_1", 46.0)
	var heavy_range := _move_range(moves, "heavy_neutral", 62.0)
	var fwd_heavy_range := _move_range(moves, "heavy_forward", 110.0)
	var ranged_range := _move_range(moves, "skill_1", 230.0)

	if dist <= light_range:
		var r := rng.next_float()
		if r < 0.36:
			debug_intent = "POKE_L"
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT)
		elif r < 0.56:
			debug_intent = "POKE_H"
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY)
		elif r < 0.74:
			debug_intent = "LOW_L"
			return VirtualInputFrame.new(0, 1, VirtualInputFrame.BTN_LIGHT)
		elif r < 0.88:
			debug_intent = "DOWN_H"
			return VirtualInputFrame.new(0, 1, VirtualInputFrame.BTN_HEAVY)
		else:
			debug_intent = "SPACE_BACK"
			return VirtualInputFrame.new(-dir_to_opp, 0, 0)

	if dist <= heavy_range:
		var r := rng.next_float()
		if r < 0.40:
			debug_intent = "HEAVY"
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY)
		elif r < 0.65:
			debug_intent = "FWD_L"
			return VirtualInputFrame.new(facing, 0, VirtualInputFrame.BTN_LIGHT)
		elif r < 0.85:
			debug_intent = "FWD_H"
			return VirtualInputFrame.new(facing, 0, VirtualInputFrame.BTN_HEAVY)
		else:
			debug_intent = "APPROACH"
			return VirtualInputFrame.new(dir_to_opp, 0, 0)

	if dist <= fwd_heavy_range:
		var r := rng.next_float()
		if _can_afford(moves, "skill_2", my_pts) and r < 0.28 * float(_profile["skill_prob"]) + 0.10:
			debug_intent = "SKILL_2"
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S2)
		elif r < 0.50:
			debug_intent = "FWD_H"
			return VirtualInputFrame.new(facing, 0, VirtualInputFrame.BTN_HEAVY)
		elif r < 0.76:
			debug_intent = "DASH_IN"
			return VirtualInputFrame.new(dir_to_opp, 0, VirtualInputFrame.BTN_DASH)
		else:
			debug_intent = "ADVANCE"
			return VirtualInputFrame.new(dir_to_opp, 0, 0)

	if dist <= ranged_range:
		var r := rng.next_float()
		if _can_afford(moves, "skill_1", my_pts) and r < 0.45 * float(_profile["skill_prob"]) + 0.12:
			debug_intent = "SKILL_1"
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S1)
		elif r < 0.72:
			debug_intent = "DASH_CLOSE"
			return VirtualInputFrame.new(dir_to_opp, 0, VirtualInputFrame.BTN_DASH)
		else:
			debug_intent = "APPROACH"
			return VirtualInputFrame.new(dir_to_opp, 0, 0)

	debug_intent = "APPROACH_FAR"
	return VirtualInputFrame.new(dir_to_opp, 0, VirtualInputFrame.BTN_DASH if rng.next_float() < 0.5 else 0)


func _can_afford(moves: Dictionary, move_id: String, energy_points: int) -> bool:
	if not moves.has(move_id):
		return false
	var cost := int((moves[move_id] as Dictionary).get("energy_cost", 0))
	return energy_points >= cost


func _find_affordable_move_with_tag(moves: Dictionary, tag: String, energy_points: int) -> String:
	for mv_id in moves.keys():
		var mv: Dictionary = moves[mv_id]
		var tags: Array = mv.get("ai_tags", [])
		if tags.has(tag) and energy_points >= int(mv.get("energy_cost", 0)):
			return str(mv_id)
	return ""


func _input_for_move(move_id: String, facing: int) -> VirtualInputFrame:
	match move_id:
		"light_1", "light_2", "light_3":
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT)
		"light_forward":
			return VirtualInputFrame.new(facing, 0, VirtualInputFrame.BTN_LIGHT)
		"light_down":
			return VirtualInputFrame.new(0, 1, VirtualInputFrame.BTN_LIGHT)
		"light_back":
			return VirtualInputFrame.new(-facing, 0, VirtualInputFrame.BTN_LIGHT)
		"heavy_neutral":
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY)
		"heavy_forward":
			return VirtualInputFrame.new(facing, 0, VirtualInputFrame.BTN_HEAVY)
		"heavy_down":
			return VirtualInputFrame.new(0, 1, VirtualInputFrame.BTN_HEAVY)
		"heavy_back":
			return VirtualInputFrame.new(-facing, 0, VirtualInputFrame.BTN_HEAVY)
		"skill_1":
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S1)
		"skill_2":
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S2)
		"skill_3":
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S3)
	return VirtualInputFrame.new()


func _move_range(moves: Dictionary, move_id: String, fallback: float) -> float:
	if not moves.has(move_id):
		return fallback
	return float(moves[move_id].get("ai_range", fallback))
