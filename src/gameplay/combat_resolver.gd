class_name CombatResolver
extends RefCounted
## Pushbox separation, fair 2-phase melee trade resolution, high/low guard & chip,
## combo scaling, weight-adjusted knockback, projectiles, and strict wall-bounce gating.
## Zero fighter-ID or stage-ID hardcoding.

const DT := 1.0 / 60.0


static func resolve_pushboxes(
	f0: BattleState.FighterState,
	f1: BattleState.FighterState,
	d0: Dictionary,
	d1: Dictionary,
	state: BattleState
) -> void:
	if f0.pass_through or f1.pass_through:
		return
	var r0 := f0.get_pushbox_rect(d0)
	var r1 := f1.get_pushbox_rect(d1)
	if not r0.intersects(r1):
		return
	# Split displacement evenly. At an arena edge the mobile fighter absorbs
	# the remainder, so a wall cannot leave overlapping pushboxes.
	var left := f0 if f0.x <= f1.x else f1
	var right := f1 if f0.x <= f1.x else f0
	var overlap := r0.end.x - r1.position.x if left == f0 else r1.end.x - r0.position.x
	var push_left := clampf(overlap * 0.5, 0.0, left.x - state.stage_left)
	var push_right := minf(overlap - push_left, state.stage_right - right.x)
	left.x = maxf(state.stage_left, left.x - (overlap - push_right))
	right.x += push_right


static func resolve_melee_hits(
	fighters: Array[BattleState.FighterState],
	fighter_data: Array[Dictionary],
	fighter_hooks: Array[RefCounted],
	state: BattleState,
	stage_data: Dictionary,
	fx_profile: Dictionary = {}
) -> void:
	# Phase 1: Detect all simultaneous hits against unmodified fighter states (fair trades!)
	var pending: Array[Dictionary] = []
	for atk_idx in range(2):
		var def_idx := 1 - atk_idx
		var atk := fighters[atk_idx]
		var dfn := fighters[def_idx]
		if atk.action != BattleState.FighterAction.ATTACK:
			continue
		if dfn.action == BattleState.FighterAction.KO or dfn.action == BattleState.FighterAction.KNOCKDOWN:
			continue
		if dfn.invinc_frames > 0:
			continue

		var moves: Dictionary = fighter_data[atk_idx]["moves"]
		var mv: Dictionary = moves.get(atk.active_move_id, {})
		if mv.is_empty():
			continue

		var hurt_rect := dfn.get_hurtbox_rect(fighter_data[def_idx])
		var active_boxes := ActionBlocks.get_active_hitboxes(mv, atk.move_frame)
		for hb in active_boxes:
			var hb_id := str(hb.get("id", "hit"))
			if atk.hit_ids_connected.has(hb_id):
				continue
			var hr := _to_world_hitbox(atk, hb["rect"])
			if hr.intersects(hurt_rect):
				var hook_mult := HookRunner.call_damage_modifier(fighter_hooks[atk_idx], {
					"battle_state": state,
					"self_fighter": atk,
					"opponent": dfn,
					"move_id": atk.active_move_id,
					"move": mv,
				})
				pending.append({
					"atk_idx": atk_idx,
					"def_idx": def_idx,
					"hb_id": hb_id,
					"hb": hb,
					"move_id": atk.active_move_id,
					"hit_pos": hr.intersection(hurt_rect).get_center(),
					"kb_dir": atk.facing,
					"hook_mult": hook_mult,
				})

	# Phase 2: Commit all collected hits
	for item in pending:
		var atk_idx := int(item["atk_idx"])
		var def_idx := int(item["def_idx"])
		var atk := fighters[atk_idx]
		var dfn := fighters[def_idx]
		var hb_id := str(item["hb_id"])
		if atk.hit_ids_connected.has(hb_id):
			continue
		atk.hit_ids_connected.append(hb_id)
		atk.move_hit_or_blocked = true
		atk.move_blocked = false
		_apply_hit(
			atk, dfn, fighter_data[atk_idx], fighter_data[def_idx],
			fighter_hooks[atk_idx], fighter_hooks[def_idx],
			state, stage_data, fx_profile,
			item["hb"], item["hit_pos"], int(item["kb_dir"]),
			float(item["hook_mult"]), str(item["move_id"])
		)
		var move: Dictionary = fighter_data[atk_idx].moves[item.move_id]
		# Simultaneous trades stay trades. A single clean opener takes ownership.
		if move.has("cinematic") and pending.size() == 1 and not atk.move_blocked and dfn.action == BattleState.FighterAction.HITSTUN:
			state.cinematic = {
				"owner": atk_idx, "frame": 0, "duration": int(move.cinematic.duration),
				"move_id": item.move_id, "next": 0, "start": atk.move_frame,
				"origin": atk.x, "facing": atk.facing, "mult": item.hook_mult
			}
			state.hitstop_frames = 0
			state.events.append({
				"type": "cinematic_start", "owner_index": atk_idx, "duration": 29,
				"banner_text": move.display_name, "color": fighter_data[atk_idx].color_primary
			})
			state.events.append({"type": "sfx", "scope": "global", "key": "super_freeze", "fighter_index": atk_idx})
			for actor in fighters:
				actor.input_buffer.clear()
				actor.vx = 0.0
				actor.vy = 0.0
			return


static func resolve_projectiles(
	fighters: Array[BattleState.FighterState],
	fighter_data: Array[Dictionary],
	fighter_hooks: Array[RefCounted],
	state: BattleState,
	stage_data: Dictionary,
	fx_profile: Dictionary = {}
) -> void:
	for pr in state.projectiles:
		# Spawn is already frame zero, including a possible point-blank collision.
		if not pr.active or state.tick == pr.spawn_tick:
			continue
		pr.x += pr.vx * DT
		pr.y += pr.vy * DT
		pr.lifetime -= 1
		if pr.lifetime <= 0 or pr.x < state.stage_left - 40.0 or pr.x > state.stage_right + 40.0:
			pr.active = false
			state.events.append({"type": "projectile_ended", "uid": pr.uid, "x": pr.x, "y": pr.y, "reason": "expire"})

	# Projectile vs Projectile clash
	for i in range(state.projectiles.size()):
		var a := state.projectiles[i]
		if not a.active:
			continue
		for j in range(i + 1, state.projectiles.size()):
			var b := state.projectiles[j]
			if not b.active or a.owner_index == b.owner_index:
				continue
			if Vector2(a.x, a.y).distance_to(Vector2(b.x, b.y)) <= a.radius + b.radius:
				a.active = false
				b.active = false
				state.events.append({"type": "projectile_ended", "uid": a.uid, "x": a.x, "y": a.y, "reason": "clash"})
				state.events.append({"type": "projectile_ended", "uid": b.uid, "x": b.x, "y": b.y, "reason": "clash"})
				state.events.append({
					"type": "vfx",
					"kind": "burst",
					"x": (a.x + b.x) * 0.5,
					"y": (a.y + b.y) * 0.5,
					"color": "#ffffff",
				})
				state.events.append({"type": "sfx", "scope": "global", "key": "guard"})
				break

	# Projectile vs Fighter (uses snapshotted pr.damage_mult & pr.source_move_id!)
	for pr in state.projectiles:
		if not pr.active:
			continue
		var atk_idx := pr.owner_index
		var def_idx := 1 - atk_idx
		var atk := fighters[atk_idx]
		var dfn := fighters[def_idx]
		if dfn.invinc_frames > 0 or dfn.action == BattleState.FighterAction.KO or dfn.action == BattleState.FighterAction.KNOCKDOWN:
			continue
		var hurt_rect := dfn.get_hurtbox_rect(fighter_data[def_idx])
		var pr_rect := Rect2(pr.x - pr.radius, pr.y - pr.radius, pr.radius * 2.0, pr.radius * 2.0)
		if pr_rect.intersects(hurt_rect):
			pr.active = false
			state.events.append({"type": "projectile_ended", "uid": pr.uid, "x": pr.x, "y": pr.y, "reason": "hit"})
			var dir := 1 if pr.vx >= 0.0 else -1
			var hit_spec := {
				"damage": pr.damage,
				"chip_damage": pr.chip_damage,
				"hitstun": pr.hitstun,
				"blockstun": pr.blockstun,
				"hitstop": pr.hitstop,
				"knockback_x": pr.knockback_x,
				"knockback_y": pr.knockback_y,
				"launch": false,
				"wall_bounce": false,
				"hit_level": "mid",
				"strength": pr.strength,
				"energy_gain": pr.energy_gain,
				"block_energy_gain": int(pr.energy_gain / 2),
			}
			_apply_hit(
				atk, dfn, fighter_data[atk_idx], fighter_data[def_idx],
				fighter_hooks[atk_idx], fighter_hooks[def_idx],
				state, stage_data, fx_profile,
				hit_spec, Vector2(pr.x, pr.y), dir,
				pr.damage_mult, pr.source_move_id
			)

	var alive: Array[BattleState.ProjectileState] = []
	for pr in state.projectiles:
		if pr.active:
			alive.append(pr)
	state.projectiles = alive


static func resolve_wall_bounces(
	fighters: Array[BattleState.FighterState],
	fighter_hooks: Array[RefCounted],
	state: BattleState,
	stage_data: Dictionary
) -> void:
	var bw: Dictionary = stage_data.get("bounce_walls", {})
	if not state.bounce_walls_enabled:
		return
	var bounce_vx := float(bw.get("bounce_vx", 185.0))
	var bounce_vy := float(bw.get("bounce_vy", -190.0))
	var bonus_dmg := int(bw.get("bonus_damage", 24))
	var bw_stun := int(bw.get("hitstun", 22))
	var bw_color := str(bw.get("color", "#5be7ff"))

	for i in range(2):
		var f := fighters[i]
		if f.action != BattleState.FighterAction.HITSTUN or not f.wall_bounce_armed or f.wall_bounce_used_in_combo:
			continue
		var hit_left := f.x <= state.stage_left + 1.5 and f.vx < -140.0
		var hit_right := f.x >= state.stage_right - 1.5 and f.vx > 140.0
		if hit_left or hit_right:
			f.wall_bounce_armed = false
			f.wall_bounce_used_in_combo = true
			f.vx = bounce_vx if hit_left else -bounce_vx
			f.vy = bounce_vy
			f.grounded = false
			f.stun_frames = maxi(f.stun_frames, bw_stun)
			f.hp = maxi(1, f.hp - bonus_dmg) if f.hp > 1 else f.hp
			if hit_left:
				state.wall_flash_left = 18
			else:
				state.wall_flash_right = 18
			state.hitstop_frames = maxi(state.hitstop_frames, 6)
			state.events.append({
				"type": "wall_bounce",
				"facing": -1 if hit_left else 1,
				"fighter_index": i,
				"side": "left" if hit_left else "right",
				"x": state.stage_left if hit_left else state.stage_right,
				"y": f.y - 24.0,
				"color": bw_color,
			})
			state.events.append({"type": "sfx", "scope": "stage", "key": "wall_bounce"})
			HookRunner.call_hook(fighter_hooks[i], "on_wall_bounce", {
				"battle_state": state,
				"self_fighter": f,
				"opponent": fighters[1 - i],
				"events": state.events,
			})


static func _apply_hit(
	atk: BattleState.FighterState,
	dfn: BattleState.FighterState,
	atk_data: Dictionary,
	def_data: Dictionary,
	atk_hook: RefCounted,
	def_hook: RefCounted,
	state: BattleState,
	_stage_data: Dictionary,
	fx_profile: Dictionary,
	hb: Dictionary,
	hit_pos: Vector2,
	kb_dir: int,
	hook_damage_mult: float,
	source_move_id: String
) -> void:
	var strength := str(hb.get("strength", "light"))
	var hit_level := str(hb.get("hit_level", "mid"))
	var hit_profiles: Dictionary = fx_profile.get("hit_profiles", {})
	var atk_worldview := str(atk_data.get("worldview", ""))
	var is_blocking := _is_blocking(dfn, hit_level)
	# The contact pose is part of the resolved frame, including during hitstop.
	dfn.pass_through = false
	dfn.anim_name = "guard" if is_blocking and not bool(hb.get("guard_break", false)) else "hitstun"
	dfn.anim_frame = 0
	dfn.move_blocked = false

	var weight := maxf(0.5, float((def_data.get("stats", {}) as Dictionary).get("weight", 1.0)))

	if is_blocking:
		var blk_prof: Dictionary = hit_profiles.get("block", {})
		var chip := int(hb.get("chip_damage", 0))
		if bool(hb.get("guard_break", false)):
			if chip > 0:
				dfn.hp = maxi(1, dfn.hp - chip)
			dfn.action = BattleState.FighterAction.HITSTUN
			dfn.state_frame = 0
			dfn.stun_frames = int(hb.get("guard_break_stun", 22))
			dfn.active_move_id = ""
			dfn.move_hit_or_blocked = false
			dfn.vx = (float(hb.get("knockback_x", 110.0)) * 0.5 / weight) * float(kb_dir)
			dfn.flash_frames = 7
			dfn.flash_color_hex = "#ff4466"
			atk.add_energy_charge(int(hb.get("block_energy_gain", 12)))
			dfn.add_energy_charge(4)
			var gb_hs := maxi(int(hb.get("hitstop", 8)), 7)
			state.hitstop_frames = maxi(state.hitstop_frames, gb_hs)
			state.events.append({
				"type": "guard_break",
				"facing": kb_dir,
				"move_id": source_move_id,
				"attacker_index": atk.index,
				"defender_index": dfn.index,
				"x": hit_pos.x,
				"y": hit_pos.y,
				"color": "#ff4466",
			})
			state.events.append({
				"type": "hit",
				"facing": kb_dir,
				"move_id": source_move_id,
				"blocked": false,
				"guard_break": true,
				"strength": "heavy",
				"worldview": atk_worldview,
				"attacker_index": atk.index,
				"defender_index": dfn.index,
				"x": hit_pos.x,
				"y": hit_pos.y,
				"damage": chip,
				"hitstop": gb_hs,
			})
			state.events.append({
				"type": "sfx",
				"scope": "global",
				"key": "guard_break",
				"fighter_index": dfn.index,
			})
			HookRunner.call_hook(def_hook, "on_block", {
				"battle_state": state,
				"self_fighter": dfn,
				"opponent": atk,
				"is_defender": true,
				"strength": strength,
				"move_id": source_move_id,
				"events": state.events,
			})
			HookRunner.call_hook(atk_hook, "on_block", {
				"battle_state": state,
				"self_fighter": atk,
				"opponent": dfn,
				"is_defender": false,
				"strength": strength,
				"move_id": source_move_id,
				"events": state.events,
			})
			return

		if chip > 0:
			dfn.hp = maxi(1, dfn.hp - chip)
		if atk.active_move_id == source_move_id:
			atk.move_blocked = true
		dfn.action = BattleState.FighterAction.BLOCKSTUN
		dfn.state_frame = 0
		dfn.stun_frames = int(hb.get("blockstun", 10))
		dfn.vx = (float(hb.get("knockback_x", 90.0)) * 0.65 / weight) * float(kb_dir)
		dfn.flash_frames = 4
		dfn.flash_color_hex = str(blk_prof.get("flash_color", "#8be6ff"))
		atk.add_energy_charge(int(hb.get("block_energy_gain", 0)))
		dfn.add_energy_charge(6)
		var blk_hs := int(blk_prof.get("hitstop", maxi(3, int(hb.get("hitstop", 4)) - 1)))
		state.hitstop_frames = maxi(state.hitstop_frames, blk_hs)
		state.events.append({
			"type": "hit",
			"facing": kb_dir,
			"move_id": source_move_id,
			"blocked": true,
			"strength": "block",
			"worldview": atk_worldview,
			"attacker_index": atk.index,
			"defender_index": dfn.index,
			"x": hit_pos.x,
			"y": hit_pos.y,
			"damage": chip,
			"hitstop": blk_hs,
		})
		state.events.append({"type": "sfx", "scope": "global", "key": "guard"})
		HookRunner.call_hook(def_hook, "on_block", {
			"battle_state": state,
			"self_fighter": dfn,
			"opponent": atk,
			"is_defender": true,
			"strength": strength,
			"move_id": source_move_id,
			"events": state.events,
		})
		HookRunner.call_hook(atk_hook, "on_block", {
			"battle_state": state,
			"self_fighter": atk,
			"opponent": dfn,
			"is_defender": false,
			"strength": strength,
			"move_id": source_move_id,
			"events": state.events,
		})
		return

	# Unblocked hit! Apply combo scaling, buffs & weight-scaled knockback
	var prof: Dictionary = hit_profiles.get(strength, {})
	var scaling := maxf(0.30, 1.0 - float(dfn.combo_count) * 0.12)
	var raw_dmg := float(hb.get("damage", 50))
	var final_dmg := maxi(1, int(round(raw_dmg * scaling * atk.buff_atk_mult * hook_damage_mult)))

	dfn.hp = maxi(0, dfn.hp - final_dmg)
	dfn.combo_count += 1
	dfn.combo_damage += final_dmg
	dfn.action = BattleState.FighterAction.HITSTUN
	dfn.state_frame = 0
	dfn.stun_frames = int(hb.get("hitstun", 15))
	dfn.active_move_id = ""
	dfn.move_hit_or_blocked = false

	var kb_x := (float(hb.get("knockback_x", 100.0)) / weight) * float(kb_dir)
	var kb_y := float(hb.get("knockback_y", 0.0)) / weight
	dfn.vx = kb_x
	var will_launch := bool(hb.get("launch", false)) or kb_y < -40.0 or not dfn.grounded
	if will_launch:
		dfn.vy = kb_y if kb_y < -20.0 else (-120.0 / weight)
		dfn.grounded = false

	# Strict wall-bounce gating: only moves with wall_bounce: true arm bounce, once per combo
	if state.bounce_walls_enabled and bool(hb.get("wall_bounce", false)) and not dfn.wall_bounce_used_in_combo:
		dfn.wall_bounce_armed = true
	else:
		dfn.wall_bounce_armed = false

	# Hard knockdown support (sweep ↓+H or aerial finishers)
	if bool(hb.get("knockdown", false)):
		if dfn.grounded and not will_launch:
			dfn.action = BattleState.FighterAction.KNOCKDOWN
			dfn.state_frame = 0
			dfn.stun_frames = 0
			dfn.combo_count = 0
			dfn.combo_damage = 0
			dfn.wall_bounce_armed = false
			dfn.wall_bounce_used_in_combo = false
			dfn.hard_knockdown_pending = false
			dfn.vx = kb_x * 0.7
			dfn.anim_name = "knockdown"
			dfn.anim_frame = 0
		else:
			dfn.hard_knockdown_pending = true

	dfn.flash_frames = 5
	dfn.flash_color_hex = str(prof.get("flash_color", "#ffffff"))
	atk.add_energy_charge(int(hb.get("energy_gain", 0)))
	dfn.add_energy_charge(10)

	var hstop := int(hb.get("hitstop", prof.get("hitstop", 5)))
	state.hitstop_frames = maxi(state.hitstop_frames, hstop)

	state.events.append({
		"type": "hit",
		"facing": kb_dir,
		"move_id": source_move_id,
		"blocked": false,
		"strength": strength,
		"worldview": atk_worldview,
		"attacker_index": atk.index,
		"defender_index": dfn.index,
		"x": hit_pos.x,
		"y": hit_pos.y,
		"damage": final_dmg,
		"combo_count": dfn.combo_count,
		"combo_damage": dfn.combo_damage,
		"hitstop": hstop,
	})
	var sfx_key := str(hb.get("hit_sfx", "light_hit" if strength == "light" else "heavy_hit"))
	state.events.append({
		"type": "sfx",
		"scope": "fighter",
		"fighter_index": atk.index,
		"fighter_id": atk.fighter_id,
		"key": sfx_key,
	})

	HookRunner.call_hook(atk_hook, "on_hit", {
		"battle_state": state,
		"self_fighter": atk,
		"opponent": dfn,
		"strength": strength,
		"damage": final_dmg,
		"move_id": source_move_id,
		"events": state.events,
	})


static func _is_blocking(dfn: BattleState.FighterState, hit_level: String) -> bool:
	if dfn.action == BattleState.FighterAction.ATTACK:
		return false
	if dfn.action == BattleState.FighterAction.HITSTUN or dfn.action == BattleState.FighterAction.KNOCKDOWN:
		return false
	if not dfn.grounded:
		return false
	var inp := dfn.last_input
	if inp == null:
		return false
	# Option B: Dedicated BTN_BLOCK provides simplified universal guard (high/mid/low),
	# broken only by guard_break: true attacks.
	if inp.is_pressed(VirtualInputFrame.BTN_BLOCK):
		return true
	var holding_back := (inp.get_rel_x(dfn.facing) < 0)
	if not holding_back:
		return false
	var crouching := inp.is_down() or dfn.action == BattleState.FighterAction.CROUCH
	# Hold-back keeps classic high/low mixup rules:
	# Low attacks beat standing back-guard; high/overhead attacks beat crouching back-guard.
	if hit_level == "low":
		return crouching
	if hit_level == "high":
		return not crouching
	return true


static func _to_world_hitbox(atk: BattleState.FighterState, rect_dict: Dictionary) -> Rect2:
	var rx := float(rect_dict["x"])
	var ry := float(rect_dict["y"])
	var rw := float(rect_dict["w"])
	var rh := float(rect_dict["h"])
	if atk.facing >= 0:
		return Rect2(atk.x + rx, atk.y + ry, rw, rh)
	return Rect2(atk.x - rx - rw, atk.y + ry, rw, rh)
