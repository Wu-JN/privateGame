class_name BattleController
extends RefCounted
## Orchestrates a complete deterministic 60Hz Best-of-3 match.
## Callable directly from Godot `_physics_process` AND headless unit tests.

const ROUND_INTRO_FRAMES := 65
const ROUND_TIME_FRAMES := 99 * 60
const ROUND_OVER_FRAMES := 95
const ROUNDS_TO_WIN := 2

var state: BattleState
var rng: DeterministicRng
var fighter_data: Array[Dictionary] = []
var stage_data: Dictionary = {}
var fighter_hooks: Array[RefCounted] = []
var stage_hook: RefCounted = null
var fx_profile: Dictionary = {}
var max_energy_points: int = 3
var starting_energy_points: int = 1
var carry_energy_across_rounds: bool = true
var training_mode: bool = false
var _training_heal_idle_frames: int = 0


func setup(
	p1_data: Dictionary,
	p2_data: Dictionary,
	p_stage_data: Dictionary,
	seed_value: int = 20261224,
	p_fx_profile: Dictionary = {},
	p_match_rules: Dictionary = {}
) -> Array[Dictionary]:
	rng = DeterministicRng.new(seed_value)
	fighter_data = [p1_data, p2_data]
	stage_data = p_stage_data
	fx_profile = p_fx_profile
	max_energy_points = maxi(1, int(p_match_rules.get("max_energy_points", 3)))
	starting_energy_points = clampi(int(p_match_rules.get("starting_energy_points", 1)), 0, max_energy_points)
	carry_energy_across_rounds = bool(p_match_rules.get("carry_energy_across_rounds", true))
	training_mode = bool(p_match_rules.get("training_mode", false))
	_training_heal_idle_frames = 0

	fighter_hooks = [
		HookRunner.load_hook(str(p1_data.get("hook", ""))),
		HookRunner.load_hook(str(p2_data.get("hook", ""))),
	]
	stage_hook = HookRunner.load_hook(str(p_stage_data.get("hook", "")))

	state = BattleState.new()
	var bounds: Dictionary = p_stage_data["bounds"]
	state.stage_left = float(bounds["left"])
	state.stage_right = float(bounds["right"])
	state.floor_y = float(bounds["floor_y"])
	state.ceiling_y = float(bounds["ceiling_y"])

	var rim: Dictionary = p_stage_data["rim_light"]
	state.stage_rim_color_hex = str(rim["color"])
	state.stage_rim_strength = float(rim["strength"])

	state.fighters.clear()
	for i in range(2):
		var fs := BattleState.FighterState.new()
		fs.index = i
		fs.fighter_id = str(fighter_data[i]["id"])
		fs.max_hp = int(fighter_data[i]["stats"]["max_hp"])
		fs.hp = fs.max_hp
		fs.round_wins = 0
		state.fighters.append(fs)

	state.round_number = 1
	state.match_winner = -1
	state.events.clear()
	_start_round()
	return state.events.duplicate()


func _start_round() -> void:
	state.phase = BattleState.MatchPhase.ROUND_INTRO
	state.phase_timer = ROUND_INTRO_FRAMES
	state.round_timer_frames = ROUND_TIME_FRAMES
	state.round_winner = -1
	state.finish_reason = ""
	state.hitstop_frames = 0
	state.super_freeze_frames = 0
	state.super_freeze_owner = -1
	state.super_freeze_banner = ""
	state.projectiles.clear()

	var center := (state.stage_left + state.stage_right) * 0.5
	var spawns := [center - 92.0, center + 92.0]
	for i in range(2):
		var f := state.fighters[i]
		f.x = spawns[i]
		f.y = state.floor_y
		f.vx = 0.0
		f.vy = 0.0
		f.facing = 1 if i == 0 else -1
		f.grounded = true
		f.hp = f.max_hp
		f.max_energy_points = max_energy_points
		if state.round_number == 1 or not carry_energy_across_rounds:
			f.energy_points = starting_energy_points
			f.energy_charge = 0
		f.action = BattleState.FighterAction.IDLE
		f.state_frame = 0
		f.anim_name = "idle"
		f.anim_frame = 0
		f.active_move_id = ""
		f.move_frame = 0
		f.move_hit_or_blocked = false
		f.hit_ids_connected.clear()
		f.wall_bounce_armed = false
		f.wall_bounce_used_in_combo = false
		f.hard_knockdown_pending = false
		f.stun_frames = 0
		f.invinc_frames = 0
		f.combo_count = 0
		f.combo_damage = 0
		f.buff_atk_mult = 1.0
		f.buff_speed_mult = 1.0
		f.buff_frames = 0
		f.flash_frames = 0
		f.aura_frames = 0
		f.input_buffer.clear()
		f.last_input = VirtualInputFrame.new()
		f.buffer_prev_input = VirtualInputFrame.new()
		HookRunner.call_hook(fighter_hooks[i], "on_round_start", {
			"battle_state": state,
			"self_fighter": f,
			"opponent": state.fighters[1 - i],
			"events": state.events,
		})

	StageSim.reset_timers(state, stage_data)
	HookRunner.call_hook(stage_hook, "on_round_start", {
		"battle_state": state,
		"stage_data": stage_data,
		"events": state.events,
	})
	state.events.append({"type": "round_intro", "round": state.round_number})
	state.events.append({"type": "sfx", "scope": "global", "key": "round_start"})
	state.rng_state_snapshot = rng.get_state()


func step(p1_input: VirtualInputFrame, p2_input: VirtualInputFrame) -> Array[Dictionary]:
	state.events.clear()
	if state.phase == BattleState.MatchPhase.MATCH_OVER:
		state.rng_state_snapshot = rng.get_state()
		return state.events.duplicate()

	state.tick += 1

	# Super freeze pauses combat simulation while allowing UI cut-in presentation
	if state.super_freeze_frames > 0:
		state.super_freeze_frames -= 1
		state.rng_state_snapshot = rng.get_state()
		return state.events.duplicate()

	# Hitstop freezes positions for crisp fighting-game impact feel
	# (still record player virtual inputs into the 6-frame buffer so cancels never drop)
	if state.hitstop_frames > 0:
		var hs_inputs := [p1_input, p2_input]
		for i in range(2):
			var fi := state.fighters[i]
			var hi: VirtualInputFrame = hs_inputs[i]
			if fi.input_buffer.is_empty() or not fi.input_buffer[fi.input_buffer.size() - 1].equals(hi):
				fi.input_buffer.push_back(hi.clone())
				while fi.input_buffer.size() > FighterSim.BUFFER_SIZE:
					fi.buffer_prev_input = fi.input_buffer.pop_front()
		state.hitstop_frames -= 1
		state.rng_state_snapshot = rng.get_state()
		return state.events.duplicate()

	var inputs := [p1_input, p2_input]
	var combat_active := (state.phase == BattleState.MatchPhase.FIGHTING)

	# Update phase state machine
	if state.phase == BattleState.MatchPhase.ROUND_INTRO:
		state.phase_timer -= 1
		if state.phase_timer <= 0:
			state.phase = BattleState.MatchPhase.FIGHTING
			state.events.append({"type": "fight_start", "round": state.round_number})
	elif state.phase == BattleState.MatchPhase.ROUND_OVER:
		state.phase_timer -= 1
		if state.phase_timer <= 0:
			if state.fighters[0].round_wins >= ROUNDS_TO_WIN:
				state.phase = BattleState.MatchPhase.MATCH_OVER
				state.match_winner = 0
				state.events.append({"type": "match_over", "winner": 0})
			elif state.fighters[1].round_wins >= ROUNDS_TO_WIN:
				state.phase = BattleState.MatchPhase.MATCH_OVER
				state.match_winner = 1
				state.events.append({"type": "match_over", "winner": 1})
			else:
				state.round_number += 1
				_start_round()
			state.rng_state_snapshot = rng.get_state()
			return state.events.duplicate()

	# Step fighters
	for i in range(2):
		FighterSim.step_fighter(
			state.fighters[i],
			state.fighters[1 - i],
			fighter_data[i],
			fighter_hooks[i],
			inputs[i],
			state,
			combat_active
		)

	if combat_active:
		CombatResolver.resolve_pushboxes(state.fighters[0], state.fighters[1], fighter_data[0], fighter_data[1], state)
		CombatResolver.resolve_melee_hits(state.fighters, fighter_data, fighter_hooks, state, stage_data, fx_profile)
		CombatResolver.resolve_projectiles(state.fighters, fighter_data, fighter_hooks, state, stage_data, fx_profile)
		CombatResolver.resolve_wall_bounces(state.fighters, fighter_hooks, state, stage_data)
		StageSim.step(state, stage_data, fighter_data, stage_hook, rng, true)

		# Fighter & stage tick hooks
		for i in range(2):
			HookRunner.call_hook(fighter_hooks[i], "on_tick", {
				"battle_state": state,
				"self_fighter": state.fighters[i],
				"opponent": state.fighters[1 - i],
				"events": state.events,
			})
		HookRunner.call_hook(stage_hook, "on_tick", {
			"battle_state": state,
			"stage_data": stage_data,
			"events": state.events,
		})

		# Check timer & KO (training mode keeps infinite timer & auto-heals dummy after combos)
		if training_mode:
			state.round_timer_frames = ROUND_TIME_FRAMES
			for i in range(2):
				if state.fighters[i].hp <= 0:
					state.fighters[i].hp = 1
			var dummy := state.fighters[1]
			var in_combo_state := dummy.action in [
				BattleState.FighterAction.HITSTUN,
				BattleState.FighterAction.BLOCKSTUN,
				BattleState.FighterAction.KNOCKDOWN,
			]
			if dummy.hp < dummy.max_hp and not in_combo_state:
				_training_heal_idle_frames += 1
				if _training_heal_idle_frames >= 45:
					dummy.hp = dummy.max_hp
					state.fighters[0].hp = state.fighters[0].max_hp
					_training_heal_idle_frames = 0
			else:
				_training_heal_idle_frames = 0
		else:
			state.round_timer_frames = maxi(0, state.round_timer_frames - 1)
			_check_round_end()

	state.rng_state_snapshot = rng.get_state()
	return state.events.duplicate()


func _check_round_end() -> void:
	var hp0 := state.fighters[0].hp
	var hp1 := state.fighters[1].hp
	if hp0 <= 0 or hp1 <= 0:
		state.phase = BattleState.MatchPhase.ROUND_OVER
		state.phase_timer = ROUND_OVER_FRAMES
		state.finish_reason = "KO"
		if hp0 <= 0 and hp1 <= 0:
			state.round_winner = -1
			state.fighters[0].action = BattleState.FighterAction.KO
			state.fighters[1].action = BattleState.FighterAction.KO
		elif hp1 <= 0:
			state.round_winner = 0
			state.fighters[0].round_wins += 1
			state.fighters[0].action = BattleState.FighterAction.VICTORY
			state.fighters[1].action = BattleState.FighterAction.KO
		else:
			state.round_winner = 1
			state.fighters[1].round_wins += 1
			state.fighters[1].action = BattleState.FighterAction.VICTORY
			state.fighters[0].action = BattleState.FighterAction.KO
		state.events.append({"type": "round_over", "winner": state.round_winner, "reason": "KO"})
		state.events.append({"type": "sfx", "scope": "global", "key": "ko"})
	elif state.round_timer_frames <= 0:
		state.phase = BattleState.MatchPhase.ROUND_OVER
		state.phase_timer = ROUND_OVER_FRAMES
		state.finish_reason = "TIME_OVER"
		var r0 := float(hp0) / maxf(1.0, float(state.fighters[0].max_hp))
		var r1 := float(hp1) / maxf(1.0, float(state.fighters[1].max_hp))
		if is_equal_approx(r0, r1):
			state.round_winner = -1
		elif r0 > r1:
			state.round_winner = 0
			state.fighters[0].round_wins += 1
			state.fighters[0].action = BattleState.FighterAction.VICTORY
		else:
			state.round_winner = 1
			state.fighters[1].round_wins += 1
			state.fighters[1].action = BattleState.FighterAction.VICTORY
		state.events.append({"type": "round_over", "winner": state.round_winner, "reason": "TIME_OVER"})
