class_name StageSim
extends RefCounted
## Data-driven interactive stage hazard & pickup simulator.
## Zero stage-ID or fighter-ID hardcoding.


static func reset_timers(state: BattleState, stage_data: Dictionary) -> void:
	state.hazards.clear()
	state.pickups.clear()
	state.hazard_cooldowns.clear()
	state.pickup_cooldowns.clear()
	state.wall_flash_left = 0
	state.wall_flash_right = 0

	var haz_defs: Array = stage_data.get("hazards", [])
	for hd in haz_defs:
		state.hazard_cooldowns.append(int(hd.get("initial_delay_frames", 240)))

	var pk_defs: Array = stage_data.get("pickups", [])
	for pd in pk_defs:
		state.pickup_cooldowns.append(int(pd.get("initial_delay_frames", 180)))


static func step(
	state: BattleState,
	stage_data: Dictionary,
	fighter_data: Array[Dictionary],
	stage_hook: RefCounted,
	rng: DeterministicRng,
	combat_active: bool
) -> void:
	if state.wall_flash_left > 0:
		state.wall_flash_left -= 1
	if state.wall_flash_right > 0:
		state.wall_flash_right -= 1

	if not combat_active:
		return

	# Spawn hazards
	var haz_defs: Array = stage_data.get("hazards", [])
	for i in range(haz_defs.size()):
		state.hazard_cooldowns[i] -= 1
		if state.hazard_cooldowns[i] <= 0:
			var hd: Dictionary = haz_defs[i]
			state.hazard_cooldowns[i] = int(hd.get("interval_frames", 420))
			var hz := BattleState.HazardState.new()
			hz.uid = state.alloc_uid()
			hz.hazard_id = str(hd.get("id", "hazard"))
			hz.width = float(hd.get("width", 54.0))
			var pad := hz.width * 0.5 + 16.0
			hz.x = rng.next_float_range(state.stage_left + pad, state.stage_right - pad)
			hz.state = "warning"
			hz.timer = int(hd.get("warning_frames", 90))
			hz.active_frames = int(hd.get("active_frames", 18))
			hz.damage = int(hd.get("damage", 75))
			hz.knockback_x = float(hd.get("knockback_x", 110.0))
			hz.knockback_y = float(hd.get("knockback_y", -230.0))
			hz.hitstun = int(hd.get("hitstun", 22))
			hz.color_hex = str(hd.get("color", "#ff55a3"))
			state.hazards.append(hz)
			state.events.append({"type": "sfx", "scope": "stage", "key": "hazard_warn"})
			state.events.append({"type": "hazard_spawn", "x": hz.x, "width": hz.width, "color": hz.color_hex})

	# Update hazards
	var live_hazards: Array[BattleState.HazardState] = []
	for hz in state.hazards:
		hz.timer -= 1
		if hz.state == "warning":
			if hz.timer <= 0:
				hz.state = "active"
				hz.timer = hz.active_frames
				state.events.append({"type": "sfx", "scope": "stage", "key": "hazard_blast"})
				state.events.append({"type": "hazard_blast", "x": hz.x, "y": state.floor_y - 8.0, "width": hz.width, "color": hz.color_hex})
			live_hazards.append(hz)
		else:
			var hz_rect := Rect2(hz.x - hz.width * 0.5, state.ceiling_y, hz.width, state.floor_y - state.ceiling_y)
			for fi in range(2):
				if hz.hit_indices.has(fi):
					continue
				var f := state.fighters[fi]
				if f.invinc_frames > 0 or f.action == BattleState.FighterAction.KO or f.action == BattleState.FighterAction.KNOCKDOWN:
					continue
				if hz_rect.intersects(f.get_hurtbox_rect(fighter_data[fi])):
					hz.hit_indices.append(fi)
					f.hp = maxi(0, f.hp - hz.damage)
					f.action = BattleState.FighterAction.HITSTUN
					f.state_frame = 0
					f.stun_frames = hz.hitstun
					f.active_move_id = ""
					f.move_hit_or_blocked = false
					f.wall_bounce_armed = false
					f.vx = hz.knockback_x * (1.0 if f.x >= hz.x else -1.0)
					f.vy = hz.knockback_y
					f.grounded = false
					f.flash_frames = 6
					f.flash_color_hex = hz.color_hex
					state.hitstop_frames = maxi(state.hitstop_frames, 6)
					state.events.append({
						"type": "hit",
						"blocked": false,
						"strength": "special",
						"attacker_index": -1,
						"defender_index": fi,
						"x": f.x,
						"y": f.y - 24.0,
						"damage": hz.damage,
						"combo_count": f.combo_count,
						"hitstop": 6,
					})
					HookRunner.call_hook(stage_hook, "on_hazard_hit", {
						"battle_state": state,
						"victim": f,
						"hazard_id": hz.hazard_id,
						"events": state.events,
					})
			if hz.timer > 0:
				live_hazards.append(hz)
	state.hazards = live_hazards

	# Spawn pickups
	var pk_defs: Array = stage_data.get("pickups", [])
	for i in range(pk_defs.size()):
		if state.pickups.size() >= 2:
			break
		state.pickup_cooldowns[i] -= 1
		if state.pickup_cooldowns[i] <= 0:
			var pd: Dictionary = pk_defs[i]
			state.pickup_cooldowns[i] = int(pd.get("interval_frames", 540))
			var pk := BattleState.PickupState.new()
			pk.uid = state.alloc_uid()
			pk.pickup_id = str(pd.get("id", "pickup"))
			pk.x = rng.next_float_range(state.stage_left + 70.0, state.stage_right - 70.0)
			pk.y = state.floor_y - float(pd.get("height_offset", 30.0))
			pk.radius = float(pd.get("radius", 14.0))
			pk.lifetime = int(pd.get("lifetime_frames", 360))
			pk.energy_charge_gain = int(pd.get("energy_charge_gain", 60))
			pk.energy_points_gain = int(pd.get("energy_points_gain", 0))
			pk.heal = int(pd.get("heal", 0))
			pk.buff_duration_frames = int(pd.get("buff_duration_frames", 300))
			pk.buff_atk_mult = float(pd.get("buff_atk_mult", 1.15))
			pk.color_hex = str(pd.get("color", "#4ef2d2"))
			state.pickups.append(pk)

	# Update pickups & check collection
	var live_pickups: Array[BattleState.PickupState] = []
	for pk in state.pickups:
		pk.lifetime -= 1
		var collected := false
		var pk_rect := Rect2(pk.x - pk.radius, pk.y - pk.radius, pk.radius * 2.0, pk.radius * 2.0)
		for fi in range(2):
			var f := state.fighters[fi]
			if f.action == BattleState.FighterAction.KO:
				continue
			if pk_rect.intersects(f.get_hurtbox_rect(fighter_data[fi])):
				collected = true
				f.add_energy_charge(pk.energy_charge_gain)
				if pk.energy_points_gain > 0:
					f.add_energy_points(pk.energy_points_gain)
				if pk.heal > 0:
					f.hp = mini(f.max_hp, f.hp + pk.heal)
				if pk.buff_duration_frames > 0:
					f.buff_frames = pk.buff_duration_frames
					f.buff_atk_mult = pk.buff_atk_mult
				f.aura_color_hex = pk.color_hex
				f.aura_frames = 24
				state.events.append({"type": "sfx", "scope": "stage", "key": "buff_pickup"})
				state.events.append({"type": "pickup", "fighter_index": fi, "x": pk.x, "y": pk.y, "color": pk.color_hex})
				HookRunner.call_hook(stage_hook, "on_pickup", {
					"battle_state": state,
					"collector": f,
					"pickup_id": pk.pickup_id,
					"events": state.events,
				})
				break
		if not collected and pk.lifetime > 0:
			live_pickups.append(pk)
	state.pickups = live_pickups
