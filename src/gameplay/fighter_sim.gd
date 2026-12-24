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

	# Push into 6-frame virtual input ring buffer preserving previous edge reference
	var prev_in: VirtualInputFrame = f.last_input
	if f.buffer_prev_input == null:
		f.buffer_prev_input = prev_in.clone() if prev_in != null else VirtualInputFrame.new()
	f.input_buffer.push_back(input_frame.clone())
	while f.input_buffer.size() > BUFFER_SIZE:
		f.buffer_prev_input = f.input_buffer.pop_front()
	f.last_input = input_frame.clone()

	f.state_frame += 1

	# Terminal / cinematic states
	if f.action == BattleState.FighterAction.KO:
		f.vx *= 0.85
		_apply_physics(f, stats, moves, state)
		_set_anim(f, "knockdown")
		f.anim_frame = 1 if f.state_frame >= 10 else 0
		return

	if f.action == BattleState.FighterAction.VICTORY:
		f.vx *= 0.8
		_apply_physics(f, stats, moves, state)
		_set_anim(f, "victory")
		f.anim_frame += 1
		return

	if not combat_active:
		f.vx *= 0.78
		_apply_physics(f, stats, moves, state)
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
		_apply_physics(f, stats, moves, state)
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
			_set_anim(f, "guard" if f.action == BattleState.FighterAction.BLOCKSTUN else "hitstun")
			f.anim_frame += 1
		return

	if f.action == BattleState.FighterAction.KNOCKDOWN:
		f.vx *= 0.75
		_apply_physics(f, stats, moves, state)
		_set_anim(f, "knockdown")
		f.anim_frame = 0 if f.state_frame < 10 else 1
		if f.state_frame >= KNOCKDOWN_FRAMES:
			f.action = BattleState.FighterAction.WAKEUP
			f.state_frame = 0
			f.invinc_frames = WAKEUP_FRAMES
			f.wall_bounce_armed = false
			f.wall_bounce_used_in_combo = false
			f.hard_knockdown_pending = false
			_set_anim(f, "crouch")
		return

	if f.action == BattleState.FighterAction.WAKEUP:
		f.vx = 0.0
		_apply_physics(f, stats, moves, state)
		if f.state_frame >= WAKEUP_FRAMES:
			f.action = BattleState.FighterAction.IDLE
			f.state_frame = 0
			_set_anim(f, "idle")
		return

	# Active attack state + cancel / chain windows
	if f.action == BattleState.FighterAction.ATTACK:
		var mv: Dictionary = moves.get(f.active_move_id, {})
		if mv.is_empty():
			f.action = BattleState.FighterAction.IDLE
			return

		var cancel_list: Array = mv.get("cancel_into", [])
		# 1. Standard hit/block cancel window (heavier basics or independent skills)
		if f.move_hit_or_blocked and not cancel_list.is_empty():
			var desired := _select_move(f, input_frame, prev_in, moves, false)
			if not desired.is_empty() and cancel_list.has(desired):
				_start_move(f, opp, desired, moves, hook, state, data)
				return

		# 2. Data-driven Light auto-chain (chain_next): works on hit/block immediately
		#    AND on whiff once active frames finish (so active hitbox is never skipped).
		var chain_id := str(mv.get("chain_next", ""))
		if not chain_id.is_empty() and cancel_list.has(chain_id) and moves.has(chain_id):
			var end_active := int(mv.get("startup", 1)) + int(mv.get("active", 1))
			var chain_ready := f.move_hit_or_blocked or f.move_frame >= end_active
			if (
				chain_ready
				and f.grounded
				and not input_frame.is_down()
				and _is_btn_buffered(f, input_frame, prev_in, VirtualInputFrame.BTN_LIGHT, false)
				and _can_use_move(f, input_frame, moves, chain_id)
			):
				_start_move(f, opp, chain_id, moves, hook, state, data)
				return

		_execute_move_blocks(f, opp, mv, hook, state, data)
		if f.grounded:
			f.vx *= 0.84
		_apply_physics(f, stats, moves, state)
		# Landing cancel may have ended the air attack
		if f.action != BattleState.FighterAction.ATTACK:
			return
		f.move_frame += 1
		f.anim_frame = f.move_frame

		var total_f := ActionBlocks.get_move_total_frames(mv)
		if f.move_frame >= total_f:
			f.active_move_id = ""
			f.move_hit_or_blocked = false
			f.action = BattleState.FighterAction.IDLE if f.grounded else BattleState.FighterAction.JUMP
			f.state_frame = 0
			_set_anim(f, "idle" if f.grounded else "jump")
		return

	# Dash state
	if f.action == BattleState.FighterAction.DASH:
		var dash_frames := int(stats.get("dash_frames", 10))
		f.vx = float(f.dash_dir) * float(stats.get("dash_speed", 260.0)) * f.buff_speed_mult
		_apply_physics(f, stats, moves, state)
		_set_anim(f, "dash")
		f.anim_frame += 1
		var dash_atk := _select_move(f, input_frame, prev_in, moves, false)
		if not dash_atk.is_empty():
			_start_move(f, opp, dash_atk, moves, hook, state, data)
			return
		if f.state_frame >= dash_frames:
			f.action = BattleState.FighterAction.IDLE
			f.state_frame = 0
			f.vx = 0.0
		return

	# Auto-face opponent when neutral
	if f.grounded and absf(opp.x - f.x) > 1.0:
		f.facing = 1 if opp.x >= f.x else -1

	# Check attack initiation (with input buffer support)
	var chosen_move := _select_move(f, input_frame, prev_in, moves, false)
	if not chosen_move.is_empty():
		_start_move(f, opp, chosen_move, moves, hook, state, data)
		return

	# Check dash initiation
	if f.grounded and (input_frame.just_pressed(prev_in, VirtualInputFrame.BTN_DASH) or dbl_dash_dir != 0):
		f.action = BattleState.FighterAction.DASH
		f.state_frame = 0
		f.dash_dir = dbl_dash_dir if dbl_dash_dir != 0 else (input_frame.move_x if input_frame.move_x != 0 else f.facing)
		f.vx = float(f.dash_dir) * float(stats.get("dash_speed", 260.0)) * f.buff_speed_mult
		_set_anim(f, "dash")
		state.events.append({"type": "sfx", "scope": "global", "key": "dash", "fighter_index": f.index})
		state.events.append({"type": "vfx", "kind": "dust", "x": f.x, "y": f.y, "color": "#d8d4f0"})
		return

	# Dedicated Block stance (grounded; universal guard against high/mid/low)
	if f.grounded and input_frame.is_pressed(VirtualInputFrame.BTN_BLOCK):
		f.action = BattleState.FighterAction.GUARD
		f.vx = 0.0
		_set_anim(f, "crouch" if input_frame.is_down() else "guard")
		f.anim_frame += 1
		_apply_physics(f, stats, moves, state)
		return

	# Dedicated Jump button (grounded — NEVER triggered by move_y!)
	if f.grounded and input_frame.is_pressed(VirtualInputFrame.BTN_JUMP):
		f.action = BattleState.FighterAction.JUMP
		f.grounded = false
		f.state_frame = 0
		f.vy = float(stats.get("jump_velocity", -330.0))
		f.vx = float(input_frame.move_x) * float(stats.get("move_speed", 140.0)) * f.buff_speed_mult
		_set_anim(f, "jump")
		state.events.append({"type": "sfx", "scope": "global", "key": "jump", "fighter_index": f.index})
		state.events.append({"type": "vfx", "kind": "dust", "x": f.x, "y": f.y, "color": "#d8d4f0"})
		_apply_physics(f, stats, moves, state)
		return

	# Crouch (grounded)
	if f.grounded and input_frame.is_down():
		f.action = BattleState.FighterAction.CROUCH
		f.vx = 0.0
		_set_anim(f, "crouch")
		f.anim_frame += 1
		_apply_physics(f, stats, moves, state)
		return

	# Walk / Idle
	if f.grounded:
		if input_frame.move_x != 0:
			f.action = BattleState.FighterAction.WALK
			var spd := float(stats.get("move_speed", 140.0)) * f.buff_speed_mult
			if input_frame.get_rel_x(f.facing) < 0:
				spd *= 0.85
			f.vx = float(input_frame.move_x) * spd
			_set_anim(f, "walk")
			f.anim_frame += 1
		else:
			f.action = BattleState.FighterAction.IDLE
			f.vx = 0.0
			_set_anim(f, "idle")
			f.anim_frame += 1
	else:
		_set_anim(f, "jump")
		f.anim_frame += 1

	_apply_physics(f, stats, moves, state)


static func _apply_physics(
	f: BattleState.FighterState,
	stats: Dictionary,
	moves: Dictionary,
	state: BattleState
) -> void:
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
				_set_anim(f, "idle")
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
					f.active_move_id = ""
					f.move_hit_or_blocked = false
					f.action = BattleState.FighterAction.IDLE
					f.state_frame = 0
					_set_anim(f, "idle")
					state.events.append({"type": "vfx", "kind": "dust", "x": f.x, "y": f.y, "color": "#c9c4e6"})

	if f.y < state.ceiling_y:
		f.y = state.ceiling_y
		if f.vy < 0.0:
			f.vy = 0.0

	if f.x < state.stage_left:
		f.x = state.stage_left
	elif f.x > state.stage_right:
		f.x = state.stage_right


static func _is_btn_buffered(
	f: BattleState.FighterState,
	curr: VirtualInputFrame,
	prev: VirtualInputFrame,
	mask: int,
	allow_held: bool
) -> bool:
	if allow_held and curr.is_pressed(mask):
		return true
	if curr.just_pressed(prev, mask):
		return true
	var buf_len := f.input_buffer.size()
	var start_i := maxi(0, buf_len - 5)
	for i in range(start_i, buf_len):
		var sample := f.input_buffer[i]
		var sample_prev: VirtualInputFrame = f.input_buffer[i - 1] if i > 0 else f.buffer_prev_input
		if sample_prev != null and sample.just_pressed(sample_prev, mask):
			return true
	return false


static func _can_use_move(
	f: BattleState.FighterState,
	curr: VirtualInputFrame,
	moves: Dictionary,
	move_id: String
) -> bool:
	if move_id.is_empty() or not moves.has(move_id):
		return false
	var mv: Dictionary = moves[move_id]
	if bool(mv.get("air_only", false)) and f.grounded:
		return false
	if bool(mv.get("ground_only", false)) and not f.grounded:
		return false
	if bool(mv.get("crouch_only", false)) and (not f.grounded or not curr.is_down()):
		return false
	var cost := int(mv.get("energy_cost", 0))
	return f.can_spend_energy(cost)


static func _select_move(
	f: BattleState.FighterState,
	curr: VirtualInputFrame,
	prev: VirtualInputFrame,
	moves: Dictionary,
	allow_held: bool
) -> String:
	var rel_x := curr.get_rel_x(f.facing)
	var is_down := curr.is_down()

	if _is_btn_buffered(f, curr, prev, VirtualInputFrame.BTN_S3, allow_held):
		if _can_use_move(f, curr, moves, "skill_3"):
			return "skill_3"
	if _is_btn_buffered(f, curr, prev, VirtualInputFrame.BTN_S2, allow_held):
		if _can_use_move(f, curr, moves, "skill_2"):
			return "skill_2"
	if _is_btn_buffered(f, curr, prev, VirtualInputFrame.BTN_S1, allow_held):
		if _can_use_move(f, curr, moves, "skill_1"):
			return "skill_1"
	if _is_btn_buffered(f, curr, prev, VirtualInputFrame.BTN_HEAVY, allow_held):
		var h_id := "heavy_neutral"
		if not f.grounded:
			h_id = "air_heavy"
		elif is_down:
			h_id = "heavy_down"
		elif rel_x > 0:
			h_id = "heavy_forward"
		elif rel_x < 0 and moves.has("heavy_back"):
			h_id = "heavy_back"
		if _can_use_move(f, curr, moves, h_id):
			return h_id
	if _is_btn_buffered(f, curr, prev, VirtualInputFrame.BTN_LIGHT, allow_held):
		var l_id := "light_1"
		if not f.grounded:
			l_id = "air_light"
		elif is_down:
			l_id = "light_down"
		elif rel_x > 0:
			l_id = "light_forward"
		elif rel_x < 0 and moves.has("light_back"):
			l_id = "light_back"
		if _can_use_move(f, curr, moves, l_id):
			return l_id
	return ""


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
	f.buffer_prev_input = f.last_input.clone() if f.last_input != null else VirtualInputFrame.new()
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

	_execute_move_blocks(f, opp, mv, hook, state, data)
	# Advance past frame 0 immediately so the next ATTACK tick executes frame 1 (no double execution!)
	f.move_frame = 1
	f.anim_frame = 1


static func _execute_move_blocks(
	f: BattleState.FighterState,
	opp: BattleState.FighterState,
	mv: Dictionary,
	hook: RefCounted,
	state: BattleState,
	data: Dictionary
) -> void:
	var blocks := ActionBlocks.get_blocks_for_frame(mv, f.move_frame)
	for b in blocks:
		var btype := str(b.get("type", ""))
		match btype:
			"impulse":
				var rel := bool(b.get("relative_facing", true))
				var vx := float(b.get("vx", 0.0))
				var vy := float(b.get("vy", 0.0))
				f.vx = vx * float(f.facing) if rel else vx
				if vy != 0.0:
					f.vy = vy
					if vy < 0.0:
						f.grounded = false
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
					"scope": "fighter",
					"fighter_index": f.index,
					"fighter_id": f.fighter_id,
					"key": str(b.get("key", "swing")),
				})


static func _set_anim(f: BattleState.FighterState, anim_key: String) -> void:
	if f.anim_name != anim_key:
		f.anim_name = anim_key
		f.anim_frame = 0
