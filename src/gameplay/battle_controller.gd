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

	fighter_hooks = [
		HookRunner.load_hook(str(p1_data.get("hook", ""))),
		HookRunner.load_hook(str(p2_data.get("hook", ""))),
	]
	stage_hook = HookRunner.load_hook(str(p_stage_data.get("hook", "")))

	state = BattleState.new()
	state.stage_mechanics = bool(p_match_rules.get("stage_mechanics", true))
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
	state.cinematic = {}
	state.projectiles.clear()
	state.training_heal_idle_frames = 0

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
		f.prev_move_x = 0
		f.tap_timer = 0
		f.tap_dir = 0
		f.move_blocked = false
		f.pass_through = false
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


func restore_snapshot(snapshot: Dictionary) -> void:
	# The match must already be set up with the same content packs and rules.
	state.from_dict(snapshot)
	rng.set_state(state.rng_state_snapshot)


func step(p1_input: VirtualInputFrame, p2_input: VirtualInputFrame) -> Array[Dictionary]:
	state.events.clear()
	if state.phase == BattleState.MatchPhase.MATCH_OVER:
		state.rng_state_snapshot = rng.get_state()
		return state.events.duplicate()

	state.tick += 1
	if not state.cinematic.is_empty():
		_step_cinematic([p1_input, p2_input])
		state.rng_state_snapshot = rng.get_state()
		return state.events.duplicate()

	# Keep new input edges without aging previously buffered actions during a freeze.
	if state.super_freeze_frames > 0 or state.hitstop_frames > 0:
		FighterSim.record_input(state.fighters[0], p1_input, true)
		FighterSim.record_input(state.fighters[1], p2_input, true)
		if state.super_freeze_frames > 0:
			state.super_freeze_frames -= 1
		else:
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
		for i in range(2):
			FighterSim.resolve_attack_events(state.fighters[i], state.fighters[1 - i], fighter_hooks[i], state, fighter_data[i])
		CombatResolver.resolve_melee_hits(state.fighters, fighter_data, fighter_hooks, state, stage_data, fx_profile)
		if not state.cinematic.is_empty():
			state.rng_state_snapshot = rng.get_state()
			return state.events.duplicate()
		CombatResolver.resolve_projectiles(state.fighters, fighter_data, fighter_hooks, state, stage_data, fx_profile)
		if state.stage_mechanics:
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
				state.training_heal_idle_frames += 1
				if state.training_heal_idle_frames >= 45:
					dummy.hp = dummy.max_hp
					state.fighters[0].hp = state.fighters[0].max_hp
					state.training_heal_idle_frames = 0
			else:
				state.training_heal_idle_frames = 0
		else:
			state.round_timer_frames = maxi(0, state.round_timer_frames - 1)
			_check_round_end()
			if state.phase == BattleState.MatchPhase.ROUND_OVER:
				for f in state.fighters:
					f.state_frame = 0
					f.pass_through = false
					f.active_move_id = ""

	state.rng_state_snapshot = rng.get_state()
	return state.events.duplicate()


func _step_cinematic(inputs: Array) -> void:
	var track := state.cinematic
	track.frame += 1
	var t := int(track.frame)
	var owner := int(track.owner)
	var other := 1 - owner
	var atk := state.fighters[owner]
	var target := state.fighters[other]
	var move: Dictionary = fighter_data[owner].moves[track.move_id]
	var hits: Array = move.cinematic.hits
	var next := int(track.next)
	var previous := 0
	var previous_pose := int(track.start)
	var stop := int(track.duration)
	var pose := int(move.startup) + int(move.active) - 1
	var contact := {}
	var crosses := false
	for block in move.blocks:
		if block.type == "impulse" and block.get("pass_through", false):
			crosses = true
		if block.type != "hitbox":
			continue
		if next > 0 and block.id == hits[next-1].id:
			previous = int(hits[next-1].frame)
			previous_pose = int(block.frame)
		if next < hits.size() and block.id == hits[next].id:
			stop = int(hits[next].frame)
			pose = int(block.frame)
			contact = block
	for f in state.fighters:
		f.flash_frames = maxi(0, f.flash_frames - 1)
		f.last_input = inputs[f.index]
		f.prev_move_x = f.last_input.move_x
		f.tap_timer = 0
	if crosses:
		var finish := clampf(target.x + 36.0 * int(track.facing), state.stage_left, state.stage_right)
		if absf(finish - target.x) >= 20.0:
			var advance := clampf((float(t) - 12.0) / 15.0, 0.0, 1.0)
			atk.x = lerpf(float(track.origin), finish, advance)
			atk.facing = 1 if target.x >= atk.x else -1
			target.facing = -atk.facing
	atk.move_frame = previous_pose + floori(float((pose - previous_pose) * (t - previous)) / maxi(1, stop - previous))
	atk.anim_frame = atk.move_frame
	target.anim_frame += 1
	if t == stop and not contact.is_empty():
		track.next = next + 1
		atk.hit_ids_connected.append(str(contact.id))
		FighterSim.resolve_attack_events(atk, target, fighter_hooks[owner], state, fighter_data[owner])
		CombatResolver._apply_hit(atk, target, fighter_data[owner], fighter_data[other],
			fighter_hooks[owner], fighter_hooks[other], state, stage_data, fx_profile, contact,
			Vector2(target.x, target.y - 34), atk.facing, float(track.mult), str(track.move_id))
		state.hitstop_frames = 0
	if t < int(track.duration):
		return
	state.cinematic = {}
	atk.pass_through = false
	atk.invinc_frames = 0
	if training_mode:
		target.hp = maxi(1, target.hp)
	else:
		_check_round_end()
		if state.phase == BattleState.MatchPhase.ROUND_OVER:
			atk.active_move_id = ""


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
		for f in state.fighters:
			if f.action != BattleState.FighterAction.VICTORY:
				f.action = BattleState.FighterAction.IDLE
		state.events.append({"type": "round_over", "winner": state.round_winner, "reason": "TIME_OVER"})
