class_name FighterSim
extends RefCounted
## Deterministic 60Hz fighter state machine executing data-driven action blocks.
## Supports facing-normalized directional derivatives, whiff+hit auto-chains,
## dedicated Jump/Block buttons, and discrete energy points.
## Zero fighter-specific or stage-specific hardcoding.

const DT := 1.0 / 60.0
const BUFFER_SIZE := 6
const DOUBLE_TAP_WINDOW := 14
const WAKEUP_FRAMES := 14
const KNOCKDOWN_FRAMES := 34
const LAND_FRAMES := 6


static func step_fighter(
	f: BattleState.FighterState,
	opp: BattleState.FighterState,
	data: Dictionary,
	hook: RefCounted,
	input_frame: VirtualInputFrame,
	state: BattleState,
	combat_active: bool
) -> void:
	var stats: Dictionary = data["stats"]
	var moves: Dictionary = data["moves"]

	# Decrement passive/visual timers
	if f.invinc_frames > 0:
		f.invinc_frames -= 1
	if f.flash_frames > 0:
		f.flash_frames -= 1
	if f.aura_frames > 0:
		f.aura_frames -= 1
	if f.buff_frames > 0:
		f.buff_frames -= 1
		if f.buff_frames == 0:
			f.buff_atk_mult = 1.0
			f.buff_speed_mult = 1.0
	if f.tap_timer > 0:
		f.tap_timer -= 1

	record_input(f, input_frame)
	var timeline := int(data.get("format_version", 2)) >= 3
	f.state_frame += 1

	# Terminal / cinematic states
	if f.action == BattleState.FighterAction.KO:
		f.vx *= 0.85
		_apply_physics(f, data, state)
		_tick_anim(f, "knockdown")
		return

	if f.action == BattleState.FighterAction.VICTORY:
		f.vx *= 0.8
		_apply_physics(f, data, state)
		_tick_anim(f, "victory")
		return

	if not combat_active:
		f.vx *= 0.78
		_apply_physics(f, data, state)
		_set_anim(f, "idle")
		f.anim_frame += 1
		return

	# Track double-tap dash
	var dbl_dash_dir := 0
	if input_frame.move_x != 0 and f.prev_move_x == 0:
		if f.tap_timer > 0 and f.tap_dir == input_frame.move_x:
			dbl_dash_dir = input_frame.move_x
			f.tap_timer = 0
		else:
			f.tap_dir = input_frame.move_x
			f.tap_timer = DOUBLE_TAP_WINDOW
	f.prev_move_x = input_frame.move_x

	# Stun / knockdown states
	if f.action == BattleState.FighterAction.HITSTUN or f.action == BattleState.FighterAction.BLOCKSTUN:
		f.stun_frames -= 1
		if f.grounded:
			f.vx *= 0.82
		_apply_physics(f, data, state)
		# Hard-knockdown landing transition may have changed f.action inside _apply_physics
		if f.action == BattleState.FighterAction.KNOCKDOWN:
			return
		if f.stun_frames <= 0:
			if not f.grounded:
				if f.action == BattleState.FighterAction.HITSTUN:
					f.stun_frames = 1
			else:
				if f.action == BattleState.FighterAction.HITSTUN and (f.hard_knockdown_pending or (f.combo_count >= 4 and absf(f.vx) > 90.0)):
					f.action = BattleState.FighterAction.KNOCKDOWN
					f.state_frame = 0
					f.combo_count = 0
					f.combo_damage = 0
					f.wall_bounce_armed = false
					f.wall_bounce_used_in_combo = false
					f.hard_knockdown_pending = false
					_set_anim(f, "knockdown")
				else:
					f.action = BattleState.FighterAction.IDLE
					f.state_frame = 0
					f.combo_count = 0
					f.combo_damage = 0
					f.wall_bounce_armed = false
					f.wall_bounce_used_in_combo = false
					f.hard_knockdown_pending = false
					_set_anim(f, "idle")
		else:
			_tick_anim(f, "guard" if f.action == BattleState.FighterAction.BLOCKSTUN else "hitstun")
		return

	if f.action == BattleState.FighterAction.KNOCKDOWN:
		f.vx *= 0.75
		_apply_physics(f, data, state)
		_set_anim(f, "knockdown")
		f.anim_frame = f.state_frame
		if f.state_frame >= KNOCKDOWN_FRAMES:
			f.action = BattleState.FighterAction.WAKEUP
			f.state_frame = 0
			f.invinc_frames = WAKEUP_FRAMES
			f.wall_bounce_armed = false
			f.wall_bounce_used_in_combo = false
			f.hard_knockdown_pending = false
			_set_anim(f, "wakeup" if timeline else "crouch")
		return

	if f.action == BattleState.FighterAction.WAKEUP:
		f.vx = 0.0
		f.anim_frame = f.state_frame
		_apply_physics(f, data, state)
		if f.state_frame >= WAKEUP_FRAMES:
			f.action = BattleState.FighterAction.IDLE
			f.state_frame = 0
			_set_anim(f, "idle")
		return

	# Keep the current move_frame visible until the next active tick.
	# Step zero already ran in _start_move. A hitstop never skips a pose.
	if f.action == BattleState.FighterAction.ATTACK:
		var mv: Dictionary = moves[f.active_move_id]
		f.move_frame += 1
		if mv.has("cinematic"):
			# A confirmed opener advances on the locked timeline. On block or
			# whiff, skip every subsequent contact, dash and visual cue.
			for block in mv.blocks:
				if block.type == "hitbox":
					if f.move_frame == int(block.frame) + int(block.duration) or f.move_blocked:
						f.move_frame = maxi(f.move_frame, int(mv.startup) + int(mv.active))
						f.pass_through = false
						f.vx = 0
					break
		if f.move_frame < ActionBlocks.get_move_total_frames(mv):
			var cancel := _cancel_target(f, moves, mv)
			if not cancel.is_empty():
				_start_move(f, opp, cancel, moves, hook, state, data)
				return
			_step_attack(f, mv, state, data)
			return
		f.active_move_id = ""
		f.move_hit_or_blocked = false
		f.move_blocked = false
		f.pass_through = false
		f.action = BattleState.FighterAction.IDLE if f.grounded else BattleState.FighterAction.JUMP
		f.state_frame = 0

	if f.action == BattleState.FighterAction.DASH:
		var dash_atk := _select_move(f, moves)
		if not dash_atk.is_empty():
			_start_move(f, opp, dash_atk, moves, hook, state, data)
			return
		if f.state_frame < int(stats.get("dash_frames", 10)):
			f.vx = float(f.dash_dir) * float(stats.get("dash_speed", 260.0)) * f.buff_speed_mult
			_apply_physics(f, data, state)
			f.anim_frame = f.state_frame
			return
		f.action = BattleState.FighterAction.IDLE
		f.state_frame = 0
		f.vx = 0.0

	# Auto-face opponent when neutral
	if f.grounded and absf(opp.x - f.x) > 1.0:
		f.facing = 1 if opp.x >= f.x else -1

	# Check attack initiation (with input buffer support)
	var chosen_move := _select_move(f, moves)
	if not chosen_move.is_empty():
		_start_move(f, opp, chosen_move, moves, hook, state, data)
		return

	# Check dash initiation
	var dash_edge := _find_edge(f, VirtualInputFrame.BTN_DASH)
	if f.grounded and (not dash_edge.is_empty() or dbl_dash_dir != 0):
		f.action = BattleState.FighterAction.DASH
		f.state_frame = 0
		var dash_x := int(dash_edge.get("x", 0)) * f.facing
		f.dash_dir = dbl_dash_dir if dbl_dash_dir != 0 else (dash_x if dash_x != 0 else f.facing)
		f.input_buffer.clear()
		f.vx = float(f.dash_dir) * float(stats.get("dash_speed", 260.0)) * f.buff_speed_mult
		_set_anim(f, "dash_back" if timeline and f.dash_dir != f.facing else "dash")
		_apply_physics(f, data, state)
		state.events.append({"type": "sfx", "scope": "global", "key": "dash", "fighter_index": f.index})
		state.events.append({"type": "vfx", "kind": "dust", "x": f.x, "y": f.y, "color": "#d8d4f0"})
		return

	# Dedicated Block stance (grounded; universal guard against high/mid/low)
	if f.grounded and input_frame.is_pressed(VirtualInputFrame.BTN_BLOCK):
		f.action = BattleState.FighterAction.GUARD
		f.vx = 0.0
		_tick_anim(f, "crouch" if input_frame.is_down() else "guard")
		_apply_physics(f, data, state)
		return

	# Dedicated Jump button (grounded — NEVER triggered by move_y!)
	if f.grounded and not _find_edge(f, VirtualInputFrame.BTN_JUMP).is_empty():
		f.input_buffer.clear()
		f.action = BattleState.FighterAction.JUMP
		f.grounded = false
		f.state_frame = 0
		f.vy = float(stats.get("jump_velocity", -330.0))
		f.vx = float(input_frame.move_x) * float(stats.get("move_speed", 140.0)) * f.buff_speed_mult
		_set_anim(f, "jump")
		state.events.append({"type": "sfx", "scope": "global", "key": "jump", "fighter_index": f.index})
		state.events.append({"type": "vfx", "kind": "dust", "x": f.x, "y": f.y, "color": "#d8d4f0"})
		_apply_physics(f, data, state)
		return

	# Crouch (grounded)
	if f.grounded and input_frame.is_down():
		f.action = BattleState.FighterAction.CROUCH
		f.vx = 0.0
		_tick_anim(f, "crouch")
		_apply_physics(f, data, state)
		return

	# Walk / Idle
	if f.grounded:
		if input_frame.move_x != 0:
			f.action = BattleState.FighterAction.WALK
			var spd := float(stats.get("move_speed", 140.0)) * f.buff_speed_mult
			if input_frame.get_rel_x(f.facing) < 0:
				spd *= 0.85
			f.vx = float(input_frame.move_x) * spd
			_tick_anim(f, "walk_back" if timeline and input_frame.get_rel_x(f.facing) < 0 else "walk")
		else:
			f.action = BattleState.FighterAction.IDLE
			f.vx = 0.0
			if f.anim_name == "land" and f.anim_frame + 1 < LAND_FRAMES:
				f.anim_frame += 1
			else:
				_tick_anim(f, "idle")
	else:
		_tick_anim(f, "fall" if timeline and f.vy >= 0.0 else "jump")

	_apply_physics(f, data, state)


static func _apply_physics(
	f: BattleState.FighterState,
	data: Dictionary,
	state: BattleState
) -> void:
	var stats: Dictionary = data["stats"]
	var moves: Dictionary = data["moves"]
	var grav := float(stats.get("gravity", 980.0))
	if not f.grounded:
		f.vy += grav * DT
	f.x += f.vx * DT
	f.y += f.vy * DT

	if f.y >= state.floor_y:
		var was_air := not f.grounded
		f.y = state.floor_y
		f.vy = 0.0
		f.grounded = true
		if was_air:
			if f.action == BattleState.FighterAction.JUMP:
				f.action = BattleState.FighterAction.IDLE
				f.state_frame = 0
				_set_anim(f, "land" if int(data.get("format_version", 2)) >= 3 else "idle")
				state.events.append({"type": "vfx", "kind": "dust", "x": f.x, "y": f.y, "color": "#c9c4e6"})
			elif f.action == BattleState.FighterAction.HITSTUN and f.hard_knockdown_pending:
				f.action = BattleState.FighterAction.KNOCKDOWN
				f.state_frame = 0
				f.stun_frames = 0
				f.combo_count = 0
				f.combo_damage = 0
				f.wall_bounce_armed = false
				f.wall_bounce_used_in_combo = false
				f.hard_knockdown_pending = false
				_set_anim(f, "knockdown")
				state.events.append({"type": "vfx", "kind": "dust", "x": f.x, "y": f.y, "color": "#c9c4e6"})
			elif f.action == BattleState.FighterAction.ATTACK:
				var mv: Dictionary = moves.get(f.active_move_id, {})
				if bool(mv.get("air_only", false)):
					f.pass_through = false
					f.active_move_id = ""
					f.move_hit_or_blocked = false
					f.action = BattleState.FighterAction.IDLE
					f.state_frame = 0
					_set_anim(f, "land" if int(data.get("format_version", 2)) >= 3 else "idle")
					state.events.append({"type": "vfx", "kind": "dust", "x": f.x, "y": f.y, "color": "#c9c4e6"})

	if f.y < state.ceiling_y:
		f.y = state.ceiling_y
		if f.vy < 0.0:
			f.vy = 0.0

	if f.x < state.stage_left:
		f.x = state.stage_left
	elif f.x > state.stage_right:
		f.x = state.stage_right


static func record_input(f: BattleState.FighterState, sample: VirtualInputFrame, frozen: bool = false) -> void:
	# Never infer a second press from held input at thaw. Presses during the
	# freeze receive all six actionable samples, including the first at thaw.
	var pressed := sample.buttons & ~VirtualInputFrame.BTN_BLOCK
	if f.last_input != null:
		pressed &= ~f.last_input.buttons
	f.last_input = sample.clone()
	for i in range(f.input_buffer.size() - 1, -1, -1):
		var edge := f.input_buffer[i]
		if not frozen:
			edge["left"] = int(edge["left"]) - 1
		edge["buttons"] = int(edge["buttons"]) & ~pressed
		if int(edge["left"]) <= 0 or int(edge["buttons"]) == 0:
			f.input_buffer.remove_at(i)
	if pressed != 0:
		f.input_buffer.push_front({
			"x": sample.get_rel_x(f.facing), "y": sample.move_y,
			"buttons": pressed, "left": BUFFER_SIZE + (1 if frozen else 0),
		})


static func _find_edge(f: BattleState.FighterState, button: int) -> Dictionary:
	for edge in f.input_buffer:
		if int(edge["buttons"]) & button:
			return edge
	return {}


static func _can_use_move(f: BattleState.FighterState, down: bool, moves: Dictionary, move_id: String) -> bool:
	if move_id.is_empty() or not moves.has(move_id):
		return false
	var mv: Dictionary = moves[move_id]
	if bool(mv.get("air_only", false)) and f.grounded:
		return false
	if bool(mv.get("ground_only", false)) and not f.grounded:
		return false
	if bool(mv.get("crouch_only", false)) and (not f.grounded or not down):
		return false
	return f.can_spend_energy(int(mv.get("energy_cost", 0)))


static func _select_move(f: BattleState.FighterState, moves: Dictionary, source: Dictionary = {}, chain_only: bool = false) -> String:
	# Newer actions take priority. Simultaneous presses prefer the most expensive
	# available skill. Disallowed presses cannot hide a valid buffered cancel.
	var allowed: Array = source.get("cancel_into", [])
	for edge in f.input_buffer:
		var down := int(edge["y"]) > 0
		var rel_x := int(edge["x"])
		for button in [VirtualInputFrame.BTN_S3, VirtualInputFrame.BTN_S2, VirtualInputFrame.BTN_S1, VirtualInputFrame.BTN_HEAVY, VirtualInputFrame.BTN_LIGHT]:
			if (int(edge["buttons"]) & button) == 0:
				continue
			var desired := ""
			match button:
				VirtualInputFrame.BTN_S3: desired = "skill_3"
				VirtualInputFrame.BTN_S2: desired = "skill_2"
				VirtualInputFrame.BTN_S1: desired = "skill_1"
				_:
					var light: bool = button == VirtualInputFrame.BTN_LIGHT
					var kind := "light" if light else "heavy"
					if not f.grounded:
						desired = "air_" + kind
					elif down:
						desired = kind + "_down"
					elif light and not str(source.get("chain_next", "")).is_empty():
						desired = str(source["chain_next"])
					elif rel_x > 0:
						desired = kind + "_forward"
					elif rel_x < 0 and moves.has(kind + "_back"):
						desired = kind + "_back"
					else:
						desired = "light_1" if light else "heavy_neutral"
			if not source.is_empty() and not allowed.has(desired):
				continue
			if chain_only and desired != str(source.get("chain_next", "")):
				continue
			if _can_use_move(f, down, moves, desired):
				return desired
	return ""


static func _cancel_target(f: BattleState.FighterState, moves: Dictionary, mv: Dictionary) -> String:
	if mv["cancel_into"].is_empty():
		return ""
	if not mv.has("cancel_windows"):
		# v2.1 allowed skill cancels on block, and light chains after a whiff.
		if not f.move_hit_or_blocked and f.move_frame < int(mv["startup"]) + int(mv["active"]):
			return ""
		return _select_move(f, moves, mv, not f.move_hit_or_blocked)
	var outcome := "whiff"
	if f.move_hit_or_blocked:
		outcome = "block" if f.move_blocked else "hit"
	var window: Array = mv["cancel_windows"][outcome]
	if window.is_empty() or f.move_frame < int(window[0]) or f.move_frame > int(window[1]):
		return ""
	return _select_move(f, moves, mv, outcome != "hit")


static func _start_move(
	f: BattleState.FighterState,
	opp: BattleState.FighterState,
	move_id: String,
	moves: Dictionary,
	hook: RefCounted,
	state: BattleState,
	data: Dictionary
) -> void:
	var mv: Dictionary = moves[move_id]
	var cost := int(mv.get("energy_cost", 0))
	f.spend_energy(cost)
	f.add_energy_charge(int(mv.get("energy_gain_whiff", 0)))
	if f.grounded and absf(opp.x - f.x) > 1.0:
		f.facing = 1 if opp.x >= f.x else -1

	f.action = BattleState.FighterAction.ATTACK
	f.active_move_id = move_id
	f.move_frame = 0
	f.state_frame = 0
	f.move_hit_or_blocked = false
	f.hit_ids_connected.clear()
	f.move_blocked = false
	f.pass_through = false
	f.input_buffer.clear()
	_set_anim(f, str(mv.get("anim", "light")))
	f.anim_frame = 0

	HookRunner.call_hook(hook, "on_move_start", {
		"battle_state": state,
		"self_fighter": f,
		"opponent": opp,
		"move_id": move_id,
		"move": mv,
		"events": state.events,
	})

	_step_attack(f, mv, state, data)


static func _step_attack(
	f: BattleState.FighterState,
	mv: Dictionary,
	state: BattleState,
	data: Dictionary
) -> void:
	f.anim_frame = f.move_frame
	var blocks := ActionBlocks.get_blocks_for_frame(mv, f.move_frame)
	for b in blocks:
		if b["type"] != "impulse":
			continue
		if mv.has("cinematic") and bool(b.get("pass_through", false)):
			continue
		var vx := float(b.get("vx", 0.0)) * float(f.hook_data.get("travel_mult", 1.0))
		f.vx = vx * float(f.facing) if bool(b.get("relative_facing", true)) else vx
		f.pass_through = bool(b.get("pass_through", false))
		if float(b.get("vy", 0.0)) != 0.0:
			f.vy = float(b["vy"])
			if f.vy < 0.0:
				f.grounded = false
	if f.grounded:
		f.vx *= 0.84
	_apply_physics(f, data, state)


static func resolve_attack_events(
	f: BattleState.FighterState,
	opp: BattleState.FighterState,
	hook: RefCounted,
	state: BattleState,
	data: Dictionary
) -> void:
	# Both actors and their pushboxes have now moved. Spawn from the same
	# final position and facing that the renderer and combat resolver use.
	if f.action != BattleState.FighterAction.ATTACK:
		return
	if f.pass_through and absf(opp.x - f.x) > 0.01:
		f.facing = 1 if opp.x > f.x else -1
	var mv: Dictionary = data["moves"][f.active_move_id]
	var blocks := ActionBlocks.get_blocks_for_frame(mv, f.move_frame)
	for b in blocks:
		match str(b["type"]):
			"invincible":
				f.invinc_frames = maxi(f.invinc_frames, int(b.get("duration", 1)))
			"super_freeze":
				state.super_freeze_frames = int(b.get("duration", 32))
				state.super_freeze_owner = f.index
				state.super_freeze_banner = str(b.get("banner_text", mv.get("display_name", "S3")))
				state.events.append({
					"type": "super_freeze",
					"owner_index": f.index,
					"banner_text": state.super_freeze_banner,
					"duration": state.super_freeze_frames,
					"color": str(data.get("color_primary", "#ffffff")),
				})
				state.events.append({"type": "sfx", "scope": "global", "key": "super_freeze", "fighter_index": f.index})
			"projectile":
				var pr := BattleState.ProjectileState.new()
				pr.spawn_tick = state.tick
				pr.uid = state.alloc_uid()
				pr.owner_index = f.index
				pr.proj_id = str(b.get("id", "proj"))
				pr.source_move_id = f.active_move_id
				pr.damage_mult = HookRunner.call_damage_modifier(hook, {
					"battle_state": state,
					"self_fighter": f,
					"opponent": opp,
					"move_id": f.active_move_id,
					"move": mv,
				})
				pr.x = f.x + float(b.get("offset_x", 20.0)) * float(f.facing)
				pr.y = f.y + float(b.get("offset_y", -26.0))
				pr.vx = float(b.get("vx", 200.0)) * float(f.facing)
				pr.vy = float(b.get("vy", 0.0))
				pr.radius = float(b.get("radius", 10.0))
				pr.lifetime = int(b.get("lifetime", 90))
				pr.damage = int(b.get("damage", 80))
				pr.chip_damage = int(b.get("chip_damage", 12))
				pr.hitstun = int(b.get("hitstun", 18))
				pr.blockstun = int(b.get("blockstun", 12))
				pr.hitstop = int(b.get("hitstop", 6))
				pr.knockback_x = float(b.get("knockback_x", 140.0))
				pr.knockback_y = float(b.get("knockback_y", -40.0))
				pr.strength = str(b.get("strength", "special"))
				pr.energy_gain = int(b.get("energy_gain", 0))
				pr.color_hex = str(b.get("color", "#4ef2d2"))
				pr.visual_style = str(b.get("visual_style", "orb"))
				pr.texture_path = str(b.get("texture", ""))
				pr.visual_scale = float(b.get("visual_scale", 1.0))
				pr.consume_orbit = bool(b.get("consume_orbit", false))
				state.projectiles.append(pr)
				state.events.append({
					"type": "projectile_spawn",
					"uid": pr.uid,
					"owner_index": pr.owner_index,
					"x": pr.x,
					"y": pr.y,
					"vx": pr.vx,
					"visual_style": pr.visual_style,
					"texture": pr.texture_path,
					"visual_scale": pr.visual_scale,
					"consume_orbit": pr.consume_orbit,
					"color": pr.color_hex,
				})
			"buff":
				f.buff_atk_mult = float(b.get("atk_mult", 1.0))
				f.buff_speed_mult = float(b.get("speed_mult", 1.0))
				f.buff_frames = int(b.get("duration", 180))
			"vfx":
				state.events.append({
					"type": "vfx",
					"kind": str(b.get("kind", "burst")),
					"owner_index": f.index,
					"move_id": f.active_move_id,
					"use_cast_point": bool(b.get("use_cast_point", false)),
					"texture": str(b.get("texture", "")),
					"duration": float(b.get("duration", 0.35)),
					"scale": float(b.get("scale", 1.0)),
					"x": f.x + float(b.get("offset_x", 0.0)) * float(f.facing),
					"y": f.y + float(b.get("offset_y", -24.0)),
					"floor_y": state.floor_y,
					"facing": f.facing,
					"color": str(b.get("color", "#ffffff")),
				})
			"sfx":
				state.events.append({
					"type": "sfx",
					"scope": "fighter" if data["audio"].has(b["key"]) else "global",
					"fighter_index": f.index,
					"fighter_id": f.fighter_id,
					"key": str(b.get("key", "swing")),
				})


static func _tick_anim(f: BattleState.FighterState, anim_key: String) -> void:
	if f.anim_name != anim_key:
		_set_anim(f, anim_key)
	else:
		f.anim_frame += 1


static func _set_anim(f: BattleState.FighterState, anim_key: String) -> void:
	if f.anim_name != anim_key:
		f.anim_name = anim_key
		f.anim_frame = 0
