class_name BotAI
extends InputProvider
## Generic 3-tier Bot AI ("easy", "medium", "hard") for Schema v2.0.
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
var _queued_followup_btn: int = 0
var _queued_followup_mx: int = 0
var _queued_followup_my: int = 0
var _followup_delay: int = 0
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
	_queued_followup_btn = 0
	_queued_followup_mx = 0
	_queued_followup_my = 0
	_followup_delay = 0
	debug_intent = "IDLE"


func sample_input(state_obj: RefCounted, player_index: int) -> VirtualInputFrame:
	var state := state_obj as BattleState
	if state == null or state.phase != BattleState.MatchPhase.FIGHTING:
		debug_intent = "WAIT"
		return VirtualInputFrame.new()

	var live_me := state.fighters[player_index]
	# Cancel queued combo follow-up immediately if interrupted
	if live_me.action in [
		BattleState.FighterAction.HITSTUN,
		BattleState.FighterAction.BLOCKSTUN,
		BattleState.FighterAction.KNOCKDOWN,
		BattleState.FighterAction.KO,
	]:
		_queued_followup_btn = 0
		_queued_followup_mx = 0
		_queued_followup_my = 0
		_followup_delay = 0

	# Do NOT drain reaction delay queue during hitstop or super freeze!
	if state.hitstop_frames > 0 or state.super_freeze_frames > 0:
		return _held_input.clone() if _held_input != null else VirtualInputFrame.new()

	_snapshot_queue.push_back(state.to_public_snapshot(player_index, all_fighter_data))
	while _snapshot_queue.size() > _current_reaction_delay + 1:
		_snapshot_queue.pop_front()
	var snap: Dictionary = _snapshot_queue[0]

	# Self-confirm cancel window directly against own live fighter state (not opponent!)
	if live_me.action == BattleState.FighterAction.ATTACK and live_me.move_hit_or_blocked:
		var cancel_in := _try_self_cancel(live_me, snap)
		if cancel_in != null:
			_queued_followup_btn = 0
			return cancel_in

	# Execute queued combo follow-up dynamically timed by move startup/active
	if _queued_followup_btn != 0:
		if _followup_delay > 0:
			_followup_delay -= 1
		else:
			var btn := _queued_followup_btn
			var mx := _queued_followup_mx
			var my := _queued_followup_my
			_queued_followup_btn = 0
			_queued_followup_mx = 0
			_queued_followup_my = 0
			debug_intent = "COMBO_CANCEL"
			return VirtualInputFrame.new(mx, my, btn)

	_decision_timer -= 1
	if _decision_timer <= 0:
		_decision_timer = rng.next_range(int(_profile["interval_min"]), int(_profile["interval_max"]))
		_current_reaction_delay = rng.next_range(int(_profile["reaction_min"]), int(_profile["reaction_max"]))
		_held_input = _decide(snap, player_index)
		return _held_input.clone()

	var keep_btns := _held_input.buttons & VirtualInputFrame.BTN_BLOCK
	return VirtualInputFrame.new(_held_input.move_x, _held_input.move_y, keep_btns)


func _try_self_cancel(live_me: BattleState.FighterState, snap: Dictionary) -> VirtualInputFrame:
	var moves: Dictionary = fighter_data.get("moves", {})
	var curr_mv: Dictionary = moves.get(live_me.active_move_id, {})
	var cancels: Array = curr_mv.get("cancel_into", [])
	if cancels.is_empty():
		return null
	if rng.next_float() >= float(_profile["combo_prob"]):
		return null
	var opp: Dictionary = snap["opp"]
	var dist := absf(float(opp["x"]) - live_me.x)
	var pts := live_me.energy_points

	# Prefer highest-value affordable independent finisher skill
	if cancels.has("skill_3") and _can_afford(moves, "skill_3", pts) and dist < _move_range(moves, "skill_3", 145.0) and rng.next_float() < float(_profile["super_prob"]):
		debug_intent = "CANCEL_S3"
		return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S3)

	# Light chain continuation before Heavy hub
	var chain_id := str(curr_mv.get("chain_next", ""))
	if not chain_id.is_empty() and cancels.has(chain_id) and dist < _move_range(moves, chain_id, 52.0) and rng.next_float() < 0.65:
		debug_intent = "CANCEL_CHAIN"
		return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT)

	if cancels.has("heavy_neutral") and dist < _move_range(moves, "heavy_neutral", 65.0):
		var h_mv: Dictionary = moves.get("heavy_neutral", {})
		if pts >= 2 and _can_afford(moves, "skill_2", pts):
			_queued_followup_btn = VirtualInputFrame.BTN_S2
			_queued_followup_mx = 0
			_queued_followup_my = 0
			_followup_delay = int(h_mv.get("startup", 8)) + 2
		elif pts >= 1 and _can_afford(moves, "skill_1", pts):
			_queued_followup_btn = VirtualInputFrame.BTN_S1
			_queued_followup_mx = 0
			_queued_followup_my = 0
			_followup_delay = int(h_mv.get("startup", 8)) + 2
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
		var opp_near_wall := (opp_x - stage_left < 75.0) or (stage_right - opp_x < 75.0)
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
