extends SceneTree
## Headless automated verification & regression suite for Rift Clash (Godot 4.8, Schema v2.0).
## Run: godot --headless --path . --script res://tests/run_headless_tests.gd

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	print("=== Rift Clash Headless Test Suite (Schema v2.0) ===")
	var loaded := ContentLoader.load_all_from_manifest("res://tests/legacy_manifest.json")
	_assert(loaded.ok, "ContentLoader loads valid v2.0 manifest cleanly")
	if not loaded.ok:
		print("Aborting remaining tests due to content load errors: ", loaded.errors)
		quit(1)
		return

	var reg: Dictionary = loaded.data
	var fighters: Dictionary = reg["fighters"]
	var stages: Dictionary = reg["stages"]
	var fx: Dictionary = reg["fx_profile"]
	var mr: Dictionary = (reg["manifest"] as Dictionary).get("match_rules", {})
	var f0: Dictionary = fighters["qingfeng_swordsman"]
	var f1: Dictionary = fighters["iron_striker"]
	var st: Dictionary = stages["rift_shrine"]

	_test_fail_loudly_content_loader()
	_test_round1_intro_events(f0, f1, st, fx, mr)
	_test_determinism_and_serialization(f0, f1, st, fx, mr)
	_test_dedicated_jump_button(f0, f1, st, fx, mr)
	_test_light_auto_chains_hit_and_whiff(f0, f1, st, fx, mr)
	_test_directional_basic_derivatives(f0, f1, st, fx, mr)
	_test_combat_and_cancels(f0, f1, st, fx, mr)
	_test_same_frame_trade(f0, f1, st, fx, mr)
	_test_universal_block_and_holdback_high_low(f0, f1, st, fx, mr)
	_test_guard_break_and_knockdown(f0, f1, st, fx, mr)
	_test_air_attacks_and_landing_cancel(f0, f1, st, fx, mr)
	_test_skills_energy_system_and_independence(f0, f1, st, fx, mr)
	_test_projectile_hit_and_overdrive(f0, f1, st, fx, mr)
	_test_skill_3_single_freeze(f0, f1, st, fx, mr)
	_test_wall_bounce_gating(f0, f1, st, fx, mr)
	_test_stage_hazard_knockdown_and_pickup(f0, f1, st, fx, mr)
	_test_hooks(f0, f1, st, fx, mr)
	_test_bo3_time_over_and_energy_carryover(f0, f1, st, fx, mr)
	_test_bot_difficulties(f0, f1, st, fx, mr)
	_test_training_mode_and_dummy(f0, f1, st, fx, mr)
	_test_refined_combos_and_v21_assets(f0, f1, st, fx, mr)
	_test_minimal_mechanism_free_stage(f0, f1, fx, mr)
	_test_caiwei_fighter_and_vfx_events(fighters, st, fx, mr)

	print("\n=== SUMMARY: %d PASSED, %d FAILED ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		printerr("[FAIL] %s" % label)


func _advance_to_fighting(ctrl: BattleController) -> void:
	var idle := VirtualInputFrame.new()
	for _i in range(80):
		if ctrl.state.phase == BattleState.MatchPhase.FIGHTING:
			break
		ctrl.step(idle, idle)


func _test_fail_loudly_content_loader() -> void:
	var bad_res := ContentLoader.load_fighter("non_existent_fighter_xyz")
	_assert(not bad_res.ok and bad_res.errors.size() > 0, "ContentLoader fails loudly on missing fighter")
	_assert(bad_res.errors[0].contains("non_existent_fighter_xyz"), "Missing fighter error includes exact path")

	var bad_stage := ContentLoader.load_stage("non_existent_stage_xyz")
	_assert(not bad_stage.ok and bad_stage.errors.size() > 0, "ContentLoader fails loudly on missing stage")


func _test_round1_intro_events(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var ctrl := BattleController.new()
	var init_evs := ctrl.setup(f0, f1, st, 500, fx, mr)
	var saw_intro := false
	var saw_gong := false
	for ev in init_evs:
		if str(ev.get("type", "")) == "round_intro" and int(ev.get("round", 0)) == 1:
			saw_intro = true
		if str(ev.get("type", "")) == "sfx" and str(ev.get("key", "")) == "round_start":
			saw_gong = true
	_assert(saw_intro and saw_gong, "setup() returns Round 1 round_intro and round_start SFX events")
	_assert(ctrl.state.fighters[0].energy_points == 1 and ctrl.state.fighters[0].max_energy_points == 3, "Default manifest starts Round 1 with 1/3 energy points")


func _test_determinism_and_serialization(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var c1 := BattleController.new()
	var c2 := BattleController.new()
	c1.setup(f0, f1, st, 98765, fx, mr)
	c2.setup(f0, f1, st, 98765, fx, mr)
	var b1 := BotAI.new("hard", f0, 111)
	b1.set_fighter_data_context(c1.fighter_data)
	var b2 := BotAI.new("hard", f0, 111)
	b2.set_fighter_data_context(c2.fighter_data)
	var b3 := BotAI.new("medium", f1, 222)
	b3.set_fighter_data_context(c1.fighter_data)
	var b4 := BotAI.new("medium", f1, 222)
	b4.set_fighter_data_context(c2.fighter_data)

	for _t in range(450):
		c1.step(b1.sample_input(c1.state, 0), b3.sample_input(c1.state, 1))
		c2.step(b2.sample_input(c2.state, 0), b4.sample_input(c2.state, 1))

	var h1 := c1.state.compute_state_hash()
	var h2 := c2.state.compute_state_hash()
	_assert(h1 == h2, "60Hz determinism: identical full state hash after 450 ticks")
	_assert(c1.rng.get_state() == c2.rng.get_state(), "60Hz determinism: identical RNG state after 450 ticks")

	var snap_dict := c1.state.to_dict()
	var restored := BattleState.new()
	restored.from_dict(snap_dict)
	_assert(restored.compute_state_hash() == h1, "BattleState to_dict/from_dict round-trip preserves identical state hash")


func _test_dedicated_jump_button(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, st, 1020, fx, mr)
	_advance_to_fighting(ctrl)
	# Attempting move_y=-1 gets clamped to 0 in VirtualInputFrame (no jump!)
	var fake_up := VirtualInputFrame.new(0, -1, 0)
	ctrl.step(fake_up, VirtualInputFrame.new())
	_assert(ctrl.state.fighters[0].grounded and ctrl.state.fighters[0].action == BattleState.FighterAction.IDLE, "move_y alone cannot trigger jump (no accidental up-jump)")

	# Dedicated BTN_JUMP jumps cleanly
	ctrl.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_JUMP), VirtualInputFrame.new())
	_assert(not ctrl.state.fighters[0].grounded and ctrl.state.fighters[0].action == BattleState.FighterAction.JUMP, "Dedicated BTN_JUMP launches fighter airborne")


func _test_light_auto_chains_hit_and_whiff(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	# 1. Qingfeng 3-hit L -> L -> L auto-chain on WHIFF
	var c_qf := BattleController.new()
	c_qf.setup(f0, f1, st, 1021, fx, mr)
	_advance_to_fighting(c_qf)
	c_qf.state.fighters[0].x = 80.0
	c_qf.state.fighters[1].x = 380.0
	var seen_qf: Array[String] = []
	var idle := VirtualInputFrame.new()
	for t in range(45):
		var inp := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT) if (t == 0 or t == 9 or t == 20) else idle
		c_qf.step(inp, idle)
		var mv := c_qf.state.fighters[0].active_move_id
		if not mv.is_empty() and not seen_qf.has(mv):
			seen_qf.append(mv)
	_assert(seen_qf.has("light_1") and seen_qf.has("light_2") and seen_qf.has("light_3"), "Qingfeng L auto-chains light_1 -> light_2 -> light_3 on whiff (saw=%s)" % str(seen_qf))

	# 2. Iron Striker 2-hit L -> L auto-chain on WHIFF (no light_3)
	var c_is := BattleController.new()
	c_is.setup(f1, f0, st, 1022, fx, mr)
	_advance_to_fighting(c_is)
	c_is.state.fighters[0].x = 80.0
	c_is.state.fighters[1].x = 380.0
	var seen_is: Array[String] = []
	for t in range(45):
		var inp := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT) if (t == 0 or t == 10 or t == 22) else idle
		c_is.step(inp, idle)
		var mv := c_is.state.fighters[0].active_move_id
		if not mv.is_empty() and not seen_is.has(mv):
			seen_is.append(mv)
	_assert(seen_is.has("light_1") and seen_is.has("light_2") and not seen_is.has("light_3"), "Iron Striker L auto-chains 2 hits only (saw=%s)" % str(seen_is))

	# 3. Qingfeng 3-hit L -> L -> L combo on HIT
	var c_hit := BattleController.new()
	c_hit.setup(f0, f1, st, 1023, fx, mr)
	_advance_to_fighting(c_hit)
	c_hit.state.fighters[0].x = 200.0
	c_hit.state.fighters[1].x = 232.0
	var max_combo := 0
	var tap_l := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT)
	c_hit.step(tap_l, idle)
	var step_stage := 1
	for _i in range(60):
		var inp := idle
		var p1 := c_hit.state.fighters[0]
		if p1.move_hit_or_blocked:
			if step_stage == 1 and p1.active_move_id == "light_1":
				inp = tap_l
				step_stage = 2
			elif step_stage == 2 and p1.active_move_id == "light_2":
				inp = tap_l
				step_stage = 3
		c_hit.step(inp, idle)
		max_combo = maxi(max_combo, c_hit.state.fighters[1].combo_count)
	_assert(max_combo >= 3, "Qingfeng L -> L -> L connects as 3-hit combo (got %d)" % max_combo)


func _test_directional_basic_derivatives(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var idle := VirtualInputFrame.new()
	# Qingfeng facing right: -> + L = light_forward, <- + L = light_back, ↓ + H = heavy_down (anti-air)
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, st, 1024, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.step(VirtualInputFrame.new(1, 0, VirtualInputFrame.BTN_LIGHT), idle)
	_assert(ctrl.state.fighters[0].active_move_id == "light_forward", "Forward + L triggers light_forward")

	ctrl.setup(f0, f1, st, 1025, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.step(VirtualInputFrame.new(-1, 0, VirtualInputFrame.BTN_LIGHT), idle)
	_assert(ctrl.state.fighters[0].active_move_id == "light_back", "Optional Back + L triggers light_back when configured")

	# Iron Striker does NOT configure light_back -> falls back cleanly to light_1
	ctrl.setup(f1, f0, st, 1026, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.step(VirtualInputFrame.new(-1, 0, VirtualInputFrame.BTN_LIGHT), idle)
	_assert(ctrl.state.fighters[0].active_move_id == "light_1", "Back + L falls back to light_1 when fighter omits light_back")

	# Facing-normalized test: P2 faces LEFT, so move_x = -1 is FORWARD!
	ctrl.setup(f0, f1, st, 1027, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.step(idle, VirtualInputFrame.new(-1, 0, VirtualInputFrame.BTN_LIGHT))
	_assert(ctrl.state.fighters[1].active_move_id == "light_forward", "P2 facing left: move_x=-1 + L normalizes to light_forward")

	# Qingfeng ↓ + H triggers heavy_down anti-air launcher
	ctrl.setup(f0, f1, st, 1028, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.state.fighters[0].x = 200.0
	ctrl.state.fighters[1].x = 224.0
	ctrl.state.fighters[1].y = ctrl.state.floor_y - 24.0
	ctrl.state.fighters[1].grounded = false
	ctrl.state.fighters[1].action = BattleState.FighterAction.JUMP
	ctrl.step(VirtualInputFrame.new(0, 1, VirtualInputFrame.BTN_HEAVY), idle)
	_assert(ctrl.state.fighters[0].active_move_id == "heavy_down", "Down + H triggers heavy_down")
	for _i in range(18):
		ctrl.step(idle, idle)
	_assert(ctrl.state.fighters[1].vy < 0.0 or ctrl.state.fighters[1].hp < ctrl.state.fighters[1].max_hp, "Qingfeng heavy_down anti-air intercepts jumping opponent")


func _test_combat_and_cancels(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, st, 1001, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.state.fighters[0].x = 200.0
	ctrl.state.fighters[1].x = 236.0
	var idle := VirtualInputFrame.new()

	var start_hp := ctrl.state.fighters[1].hp
	var max_combo := 0
	ctrl.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT), idle)
	var cancelled := false
	for _i in range(55):
		var inp := idle
		if ctrl.state.fighters[0].move_hit_or_blocked and not cancelled:
			inp = VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY)
			cancelled = true
		ctrl.step(inp, idle)
		max_combo = maxi(max_combo, ctrl.state.fighters[1].combo_count)

	_assert(ctrl.state.fighters[1].hp < start_hp, "Melee hit deals damage (dmg=%d)" % (start_hp - ctrl.state.fighters[1].hp))
	_assert(cancelled, "Light->Heavy cancel window triggers on hit")
	_assert(max_combo >= 2, "Combo counter increments to >=2 on L->H chain (got %d)" % max_combo)


func _test_same_frame_trade(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var ctrl := BattleController.new()
	ctrl.setup(f0, f0, st, 1010, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.state.fighters[0].x = 200.0
	ctrl.state.fighters[1].x = 236.0
	var light := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT)
	var idle := VirtualInputFrame.new()
	var hp0 := ctrl.state.fighters[0].hp
	var hp1 := ctrl.state.fighters[1].hp
	ctrl.step(light, light)
	for _i in range(20):
		ctrl.step(idle, idle)
	_assert(ctrl.state.fighters[0].hp < hp0 and ctrl.state.fighters[1].hp < hp1, "Same-frame trade hits BOTH P1 and P2 fairly")


func _test_universal_block_and_holdback_high_low(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var block_in := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_BLOCK)

	# 1. Option B: Dedicated BTN_BLOCK blocks mid attack (chip only)
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, st, 1002, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.state.fighters[0].x = 200.0
	ctrl.state.fighters[1].x = 236.0
	var got_block := false
	ctrl.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY), block_in)
	for _i in range(30):
		var evs := ctrl.step(VirtualInputFrame.new(), block_in)
		for ev in evs:
			if str(ev.get("type", "")) == "hit" and bool(ev.get("blocked", false)):
				got_block = true
	_assert(got_block and ctrl.state.fighters[1].hp > ctrl.state.fighters[1].max_hp - 25, "Dedicated BTN_BLOCK blocks mid attack with chip only")

	# 2. Option B: Dedicated BTN_BLOCK ALSO blocks LOW attack (light_down)
	var c_blk_low := BattleController.new()
	c_blk_low.setup(f0, f1, st, 1029, fx, mr)
	_advance_to_fighting(c_blk_low)
	c_blk_low.state.fighters[0].x = 200.0
	c_blk_low.state.fighters[1].x = 236.0
	var low_atk := VirtualInputFrame.new(0, 1, VirtualInputFrame.BTN_LIGHT)
	var blk_low_ok := false
	c_blk_low.step(low_atk, block_in)
	for _i in range(20):
		var evs := c_blk_low.step(VirtualInputFrame.new(0, 1, 0), block_in)
		for ev in evs:
			if str(ev.get("type", "")) == "hit" and bool(ev.get("blocked", false)):
				blk_low_ok = true
	_assert(blk_low_ok and c_blk_low.state.fighters[1].hp == c_blk_low.state.fighters[1].max_hp, "Option B: Dedicated BTN_BLOCK blocks low attack")

	# 3. Hold-back (standing ←) LOSES to low attack
	var c_back_low := BattleController.new()
	c_back_low.setup(f0, f1, st, 1011, fx, mr)
	_advance_to_fighting(c_back_low)
	c_back_low.state.fighters[0].x = 200.0
	c_back_low.state.fighters[1].x = 236.0
	var stand_back := VirtualInputFrame.new(1, 0, 0) # P2 faces left -> +1 is back
	var hp_stand := c_back_low.state.fighters[1].hp
	c_back_low.step(low_atk, stand_back)
	for _i in range(20):
		c_back_low.step(VirtualInputFrame.new(0, 1, 0), stand_back)
	_assert(c_back_low.state.fighters[1].hp < hp_stand - 10, "Hold-back standing guard loses to low attack")

	# 4. Hold-back crouching (↓+←) BLOCKS low attack
	var c_crouch_blk := BattleController.new()
	c_crouch_blk.setup(f0, f1, st, 1012, fx, mr)
	_advance_to_fighting(c_crouch_blk)
	c_crouch_blk.state.fighters[0].x = 200.0
	c_crouch_blk.state.fighters[1].x = 236.0
	var crouch_back := VirtualInputFrame.new(1, 1, 0)
	var blocked_low := false
	c_crouch_blk.step(low_atk, crouch_back)
	for _i in range(20):
		var evs := c_crouch_blk.step(VirtualInputFrame.new(0, 1, 0), crouch_back)
		for ev in evs:
			if str(ev.get("type", "")) == "hit" and bool(ev.get("blocked", false)):
				blocked_low = true
	_assert(blocked_low, "Hold-back crouching guard blocks low attack")

	# 5. Hold-back crouching (↓+←) LOSES to high/air attack
	var c_high := BattleController.new()
	c_high.setup(f0, f1, st, 1013, fx, mr)
	_advance_to_fighting(c_high)
	c_high.state.fighters[0].x = 212.0
	c_high.state.fighters[1].x = 236.0
	c_high.state.fighters[0].y = c_high.state.floor_y - 26.0
	c_high.state.fighters[0].grounded = false
	c_high.state.fighters[0].action = BattleState.FighterAction.JUMP
	var hp_crouch := c_high.state.fighters[1].hp
	c_high.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT), crouch_back)
	for _i in range(20):
		c_high.step(VirtualInputFrame.new(), crouch_back)
	_assert(c_high.state.fighters[1].hp < hp_crouch - 10, "Hold-back crouching guard loses to high/air attack")


func _test_guard_break_and_knockdown(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	# 1. Iron Striker -> + H (heavy_forward) has guard_break: true and breaks BTN_BLOCK!
	var c_gb := BattleController.new()
	c_gb.setup(f1, f0, st, 1030, fx, mr)
	_advance_to_fighting(c_gb)
	c_gb.state.fighters[0].x = 200.0
	c_gb.state.fighters[1].x = 248.0
	var block_in := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_BLOCK)
	var saw_gb := false
	c_gb.step(VirtualInputFrame.new(1, 0, VirtualInputFrame.BTN_HEAVY), block_in)
	for _i in range(28):
		var evs := c_gb.step(VirtualInputFrame.new(), block_in)
		for ev in evs:
			if str(ev.get("type", "")) == "guard_break":
				saw_gb = true
	_assert(saw_gb, "Iron Striker -> + H triggers guard_break against BTN_BLOCK")
	_assert(c_gb.state.fighters[1].action == BattleState.FighterAction.HITSTUN, "Guard break puts defender into HITSTUN")

	# 2. Iron Striker ↓ + H (heavy_down) low sweep puts defender directly into KNOCKDOWN!
	var c_kd := BattleController.new()
	c_kd.setup(f1, f0, st, 1031, fx, mr)
	_advance_to_fighting(c_kd)
	c_kd.state.fighters[0].x = 200.0
	c_kd.state.fighters[1].x = 238.0
	var saw_kd := false
	c_kd.step(VirtualInputFrame.new(0, 1, VirtualInputFrame.BTN_HEAVY), VirtualInputFrame.new())
	for _i in range(24):
		c_kd.step(VirtualInputFrame.new(), VirtualInputFrame.new())
		if c_kd.state.fighters[1].action == BattleState.FighterAction.KNOCKDOWN:
			saw_kd = true
	_assert(saw_kd, "Iron Striker ↓ + H low sweep triggers KNOCKDOWN")


func _test_air_attacks_and_landing_cancel(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, st, 1014, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.state.fighters[0].y = ctrl.state.floor_y - 2.0
	ctrl.state.fighters[0].vy = 200.0
	ctrl.state.fighters[0].grounded = false
	ctrl.state.fighters[0].action = BattleState.FighterAction.JUMP
	ctrl.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT), VirtualInputFrame.new())
	_assert(ctrl.state.fighters[0].active_move_id == "air_light" or ctrl.state.fighters[0].grounded, "Jump + L triggers air_light")
	for _i in range(5):
		ctrl.step(VirtualInputFrame.new(), VirtualInputFrame.new())
	_assert(ctrl.state.fighters[0].grounded and ctrl.state.fighters[0].action == BattleState.FighterAction.IDLE, "Air attack cancels cleanly to IDLE upon landing")

	# Jump + H triggers air_heavy
	ctrl.setup(f0, f1, st, 1032, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.state.fighters[0].y = ctrl.state.floor_y - 40.0
	ctrl.state.fighters[0].vy = 0.0
	ctrl.state.fighters[0].grounded = false
	ctrl.state.fighters[0].action = BattleState.FighterAction.JUMP
	ctrl.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY), VirtualInputFrame.new())
	_assert(ctrl.state.fighters[0].active_move_id == "air_heavy", "Jump + H triggers air_heavy")


func _test_skills_energy_system_and_independence(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var fs := BattleState.FighterState.new()
	fs.max_energy_points = 3
	fs.energy_points = 0
	fs.energy_charge = 0
	var gained := fs.add_energy_charge(145)
	_assert(gained == 1 and fs.energy_points == 1 and fs.energy_charge == 45, "Charge rollover: +145% -> 1 pt + 45%")
	_assert(fs.spend_energy(1) and fs.energy_points == 0 and fs.energy_charge == 45, "Spending S1 deducts 1 integer point and preserves 45% charge")
	_assert(not fs.spend_energy(1), "Cannot spend energy when insufficient points")
	fs.add_energy_charge(500)
	_assert(fs.energy_points == 3 and fs.energy_charge == 0, "Option A cap: reaching max 3 points locks charge to 0%")

	# Expandable max_energy_points = 5 via match_rules (zero engine hardcoding)
	var ctrl_exp := BattleController.new()
	ctrl_exp.setup(f0, f1, st, 1033, fx, {"max_energy_points": 5, "starting_energy_points": 0, "carry_energy_across_rounds": true})
	_assert(ctrl_exp.state.fighters[0].max_energy_points == 5 and ctrl_exp.state.fighters[0].energy_points == 0, "match_rules supports max_energy_points=5 and starting_energy_points=0")
	ctrl_exp.state.fighters[0].add_energy_charge(420)
	_assert(ctrl_exp.state.fighters[0].energy_points == 4 and ctrl_exp.state.fighters[0].energy_charge == 20, "Expanded 5-orb system rolls over cleanly to 4 pts + 20%")

	# Skills are blocked when energy insufficient & preserve partial charge when cast
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, st, 1034, fx, mr)
	_advance_to_fighting(ctrl)
	var p1 := ctrl.state.fighters[0]
	p1.energy_points = 0
	p1.energy_charge = 45
	ctrl.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S1), VirtualInputFrame.new())
	_assert(p1.active_move_id.is_empty(), "S1 blocked when energy_points == 0")

	p1.energy_points = 2
	p1.energy_charge = 45
	ctrl.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S1), VirtualInputFrame.new())
	_assert(p1.active_move_id == "skill_1" and p1.energy_points == 1 and p1.energy_charge == 45, "Casting S1 consumes 1 pt and preserves 45% charge")

	# Skills independence: skill_1 cannot cancel into skill_2/skill_3
	var s1_mv: Dictionary = f0["moves"]["skill_1"]
	var s2_mv: Dictionary = f0["moves"]["skill_2"]
	var s3_mv: Dictionary = f0["moves"]["skill_3"]
	_assert((s1_mv["cancel_into"] as Array).is_empty() and (s2_mv["cancel_into"] as Array).is_empty() and (s3_mv["cancel_into"] as Array).is_empty(), "S1/S2/S3 are independent (empty cancel_into)")


func _test_projectile_hit_and_overdrive(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, st, 1003, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.state.fighters[0].x = 140.0
	ctrl.state.fighters[1].x = 280.0
	ctrl.state.fighters[0].energy_points = 1
	var idle := VirtualInputFrame.new()
	var start_hp := ctrl.state.fighters[1].hp
	var spawned := false
	ctrl.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S1), idle)
	for _i in range(60):
		ctrl.step(idle, idle)
		if ctrl.state.projectiles.size() > 0:
			spawned = true
	_assert(spawned, "S1 spawns projectile")
	_assert(ctrl.state.fighters[1].hp < start_hp, "S1 projectile travels across arena and hits opponent")

	# Iron Striker Thermal Overdrive boosts S1 projectile damage
	var c_base := BattleController.new()
	var c_od := BattleController.new()
	c_base.setup(f1, f0, st, 1015, fx, mr)
	c_od.setup(f1, f0, st, 1015, fx, mr)
	_advance_to_fighting(c_base)
	_advance_to_fighting(c_od)
	c_base.state.fighters[0].x = 140.0
	c_base.state.fighters[1].x = 280.0
	c_base.state.fighters[0].energy_points = 1
	c_od.state.fighters[0].x = 140.0
	c_od.state.fighters[1].x = 280.0
	c_od.state.fighters[0].energy_points = 1
	c_od.state.fighters[0].hook_data["thermal_stacks"] = 3
	c_base.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S1), idle)
	c_od.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S1), idle)
	for _i in range(80):
		c_base.step(idle, idle)
		c_od.step(idle, idle)
	var base_dmg := c_base.state.fighters[1].max_hp - c_base.state.fighters[1].hp
	var od_dmg := c_od.state.fighters[1].max_hp - c_od.state.fighters[1].hp
	_assert(base_dmg > 0 and od_dmg > base_dmg + 40, "Thermal Overdrive boosts S1 projectile damage (base=%d, overdrive=%d)" % [base_dmg, od_dmg])


func _test_skill_3_single_freeze(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, st, 1004, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.state.fighters[0].energy_points = 3
	ctrl.state.fighters[0].energy_charge = 0
	ctrl.state.fighters[0].x = 200.0
	ctrl.state.fighters[1].x = 250.0
	var idle := VirtualInputFrame.new()
	var freeze_count := 0
	var evs0 := ctrl.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S3), idle)
	for ev in evs0:
		if str(ev.get("type", "")) == "super_freeze":
			freeze_count += 1
	_assert(ctrl.state.fighters[0].energy_points == 0, "S3 consumes 3 energy points")
	for _i in range(130):
		var evs := ctrl.step(idle, idle)
		for ev in evs:
			if str(ev.get("type", "")) == "super_freeze":
				freeze_count += 1
	var super_dmg := ctrl.state.fighters[1].max_hp - ctrl.state.fighters[1].hp
	_assert(freeze_count == 1, "S3 triggers EXACTLY 1 super_freeze (got %d)" % freeze_count)
	_assert(super_dmg >= 150, "S3 deals heavy multi-hit damage (dmg=%d)" % super_dmg)


func _test_wall_bounce_gating(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	# 1. Iron Striker heavy_neutral (wall_bounce: true) SHOULD bounce at corner
	var ctrl := BattleController.new()
	ctrl.setup(f1, f0, st, 1005, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.state.fighters[0].x = 402.0
	ctrl.state.fighters[1].x = 432.0
	var idle := VirtualInputFrame.new()
	var bounced := false
	ctrl.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY), idle)
	for _i in range(55):
		var evs := ctrl.step(idle, idle)
		for ev in evs:
			if str(ev.get("type", "")) == "wall_bounce":
				bounced = true
	_assert(bounced, "Wall-bounce true attack triggers stage bounce barrier")

	# 2. Qingfeng heavy_neutral (wall_bounce: false) MUST NOT bounce at corner
	var c_no := BattleController.new()
	c_no.setup(f0, f1, st, 1016, fx, mr)
	_advance_to_fighting(c_no)
	c_no.state.fighters[0].x = 398.0
	c_no.state.fighters[1].x = 432.0
	var bad_bounce := false
	c_no.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY), idle)
	for _i in range(55):
		var evs := c_no.step(idle, idle)
		for ev in evs:
			if str(ev.get("type", "")) == "wall_bounce":
				bad_bounce = true
	_assert(not bad_bounce, "Non-wall-bounce move (wall_bounce:false) does NOT trigger bounce barrier")


func _test_stage_hazard_knockdown_and_pickup(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, st, 1006, fx, mr)
	_advance_to_fighting(ctrl)
	var idle := VirtualInputFrame.new()
	var saw_pickup_spawn := false
	var saw_hazard_spawn := false
	var saw_hazard_blast := false
	for _i in range(380):
		var evs := ctrl.step(idle, idle)
		if ctrl.state.pickups.size() > 0:
			saw_pickup_spawn = true
		for ev in evs:
			if str(ev.get("type", "")) == "hazard_spawn":
				saw_hazard_spawn = true
			if str(ev.get("type", "")) == "hazard_blast":
				saw_hazard_blast = true
	_assert(saw_pickup_spawn, "Stage spawns Rift Energy Orb pickup")
	_assert(saw_hazard_spawn and saw_hazard_blast, "Stage spawns telegraphed hazard and triggers blast")

	# Direct pickup collection test (grants +60% charge & buff)
	ctrl.state.fighters[0].x = 240.0
	ctrl.state.fighters[0].energy_points = 1
	ctrl.state.fighters[0].energy_charge = 50
	var pk := BattleState.PickupState.new()
	pk.uid = ctrl.state.alloc_uid()
	pk.x = 240.0
	pk.y = ctrl.state.floor_y - 24.0
	pk.radius = 16.0
	pk.lifetime = 100
	pk.energy_charge_gain = 60
	pk.energy_points_gain = 0
	pk.buff_duration_frames = 300
	pk.buff_atk_mult = 1.15
	ctrl.state.pickups.clear()
	ctrl.state.pickups.append(pk)
	ctrl.step(idle, idle)
	_assert(ctrl.state.fighters[0].energy_points == 2 and ctrl.state.fighters[0].energy_charge == 10 and ctrl.state.fighters[0].buff_frames > 0, "Pickup grants +60% charge (50%->+1 pt 10%) and attack buff")

	# Hazard ignores KNOCKDOWN fighter
	var c_kd := BattleController.new()
	c_kd.setup(f0, f1, st, 1017, fx, mr)
	_advance_to_fighting(c_kd)
	c_kd.state.fighters[0].x = 240.0
	c_kd.state.fighters[0].action = BattleState.FighterAction.KNOCKDOWN
	c_kd.state.fighters[0].state_frame = 2
	var hz := BattleState.HazardState.new()
	hz.uid = c_kd.state.alloc_uid()
	hz.x = 240.0
	hz.width = 60.0
	hz.state = "active"
	hz.timer = 10
	c_kd.state.hazards.append(hz)
	var hp_kd := c_kd.state.fighters[0].hp
	c_kd.step(idle, idle)
	_assert(c_kd.state.fighters[0].hp == hp_kd, "Stage hazard ignores KNOCKDOWN fighter")


func _test_hooks(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, st, 1007, fx, mr)
	_advance_to_fighting(ctrl)
	var base_rim := ctrl.state.stage_rim_color_hex
	ctrl.state.fighters[1].hp = int(ctrl.state.fighters[1].max_hp * 0.25)
	ctrl.step(VirtualInputFrame.new(), VirtualInputFrame.new())
	_assert(ctrl.state.stage_rim_color_hex != base_rim, "Stage hook shifts rim light color below 35% HP")

	var c2 := BattleController.new()
	c2.setup(f0, f1, st, 1008, fx, mr)
	_advance_to_fighting(c2)
	c2.state.fighters[0].x = 200.0
	c2.state.fighters[1].x = 236.0
	var block_in := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_BLOCK)
	c2.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT), block_in)
	for _i in range(25):
		c2.step(VirtualInputFrame.new(), block_in)
	_assert(int(c2.state.fighters[1].hook_data.get("thermal_stacks", 0)) >= 1, "Thermal Overdrive hook grants stack on block")

	var c3 := BattleController.new()
	c3.setup(f0, f1, st, 1009, fx, mr)
	_advance_to_fighting(c3)
	var qf_hook = c3.fighter_hooks[0]
	c3.state.fighters[1].combo_count = 3
	c3.state.fighters[0].energy_points = 1
	c3.state.fighters[0].energy_charge = 0
	HookRunner.call_hook(qf_hook, "on_hit", {
		"battle_state": c3.state,
		"self_fighter": c3.state.fighters[0],
		"opponent": c3.state.fighters[1],
		"move_id": "light_3",
		"events": c3.state.events,
	})
	_assert(c3.state.fighters[0].energy_charge == 10, "Sword Intent hook grants +10% energy charge at 3+ hits")


func _test_bo3_time_over_and_energy_carryover(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, st, 1018, fx, mr)
	var idle := VirtualInputFrame.new()
	_advance_to_fighting(ctrl)
	# Give P1 2 points + 65% charge before Round 1 ends
	ctrl.state.fighters[0].energy_points = 2
	ctrl.state.fighters[0].energy_charge = 65
	ctrl.state.fighters[1].hp = 400
	ctrl.state.round_timer_frames = 1
	var saw_to := false
	for _i in range(110):
		var evs := ctrl.step(idle, idle)
		for ev in evs:
			if str(ev.get("type", "")) == "round_over" and str(ev.get("reason", "")) == "TIME_OVER":
				saw_to = true
	_assert(saw_to and ctrl.state.fighters[0].round_wins == 1, "TIME_OVER awards round to higher HP ratio fighter")
	_assert(ctrl.state.round_number == 2 and ctrl.state.fighters[0].energy_points == 2 and ctrl.state.fighters[0].energy_charge == 65, "Energy points AND charge carry over to Round 2")

	# Round 2 KO wins BO3 match
	_advance_to_fighting(ctrl)
	ctrl.state.fighters[1].hp = 0
	for _i in range(110):
		ctrl.step(idle, idle)
	_assert(ctrl.state.phase == BattleState.MatchPhase.MATCH_OVER and ctrl.state.match_winner == 0, "Best-of-3 match concludes after 2 round wins")


func _test_bot_difficulties(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var counts: Dictionary = {}
	for diff in ["easy", "medium", "hard"]:
		var ctrl := BattleController.new()
		ctrl.setup(f0, f1, st, 2026, fx, mr)
		var b_p1 := BotAI.new(diff, f0, 300)
		b_p1.set_fighter_data_context(ctrl.fighter_data)
		var b_p2 := BotAI.new("medium", f1, 400)
		b_p2.set_fighter_data_context(ctrl.fighter_data)
		var active_inputs := 0
		for _t in range(900):
			var i1 := b_p1.sample_input(ctrl.state, 0)
			var i2 := b_p2.sample_input(ctrl.state, 1)
			if i1.buttons != 0:
				active_inputs += 1
			ctrl.step(i1, i2)
			if ctrl.state.phase == BattleState.MatchPhase.MATCH_OVER:
				break
		counts[diff] = active_inputs
		_assert(active_inputs > 0, "Bot difficulty '%s' generates active combat inputs (%d)" % [diff, active_inputs])
	_assert(int(counts["hard"]) >= int(counts["easy"]), "Hard bot is at least as active as Easy bot (hard=%d, easy=%d)" % [int(counts["hard"]), int(counts["easy"])])


func _test_training_mode_and_dummy(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	var dummy := TrainingDummyProvider.new()
	var ctrl := BattleController.new()
	var rules := mr.duplicate()
	rules["training_mode"] = true
	ctrl.setup(f0, f1, st, 3001, fx, rules)
	_advance_to_fighting(ctrl)

	# Verify dummy modes produce expected virtual input flags
	var i_stand := dummy.sample_input(ctrl.state, 1)
	_assert(i_stand.buttons == 0 and i_stand.move_x == 0, "TrainingDummy STAND outputs idle")
	dummy.cycle_mode()
	var i_blk := dummy.sample_input(ctrl.state, 1)
	_assert(i_blk.is_pressed(VirtualInputFrame.BTN_BLOCK), "TrainingDummy BLOCK holds BTN_BLOCK")
	dummy.cycle_mode()
	var i_cback := dummy.sample_input(ctrl.state, 1)
	_assert(i_cback.is_down() and i_cback.get_rel_x(ctrl.state.fighters[1].facing) < 0, "TrainingDummy CROUCH_BACK holds down + back")
	dummy.cycle_mode()
	var jumped := false
	for _k in range(25):
		if dummy.sample_input(ctrl.state, 1).is_pressed(VirtualInputFrame.BTN_JUMP):
			jumped = true
			break
	_assert(jumped, "TrainingDummy JUMP periodically triggers BTN_JUMP")

	# Verify infinite timer + auto-heal after combo ends
	ctrl.state.round_timer_frames = 5
	ctrl.state.fighters[1].hp = 200
	ctrl.state.fighters[1].action = BattleState.FighterAction.IDLE
	var idle := VirtualInputFrame.new()
	for _t in range(55):
		ctrl.step(idle, idle)
	_assert(ctrl.state.round_timer_frames == BattleController.ROUND_TIME_FRAMES, "Training mode keeps infinite round timer")
	_assert(ctrl.state.fighters[1].hp == ctrl.state.fighters[1].max_hp, "Training mode auto-heals dummy after returning to IDLE")


func _test_refined_combos_and_v21_assets(f0: Dictionary, f1: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	# 1. Stage hazard_fx loaded & projectile visual_style preserved in serialization
	_assert(st["assets"].has("hazard_fx") and FileAccess.file_exists(str(st["assets"]["hazard_fx"])), "Stage pack provides hazard_fx.png spritesheet")
	var c_vs := BattleController.new()
	c_vs.setup(f0, f1, st, 3002, fx, mr)
	_advance_to_fighting(c_vs)
	c_vs.state.fighters[0].energy_points = 1
	c_vs.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S1), VirtualInputFrame.new())
	for _i in range(14):
		c_vs.step(VirtualInputFrame.new(), VirtualInputFrame.new())
	_assert(c_vs.state.projectiles.size() > 0 and c_vs.state.projectiles[0].visual_style == "crescent", "Qingfeng S1 projectile sets visual_style='crescent'")
	var h_before := c_vs.state.compute_state_hash()
	var rt := BattleState.new()
	rt.from_dict(c_vs.state.to_dict())
	_assert(rt.compute_state_hash() == h_before and rt.projectiles[0].visual_style == "crescent", "ProjectileState visual_style round-trips cleanly")

	# 2. Iron Striker ->+H guard_break lets follow-up H punish during guard_break_stun!
	var c_gb := BattleController.new()
	c_gb.setup(f1, f0, st, 3003, fx, mr)
	_advance_to_fighting(c_gb)
	c_gb.state.fighters[0].x = 200.0
	c_gb.state.fighters[1].x = 248.0
	var blk := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_BLOCK)
	var saw_gb := false
	var saw_followup := false
	c_gb.step(VirtualInputFrame.new(1, 0, VirtualInputFrame.BTN_HEAVY), blk)
	for _i in range(55):
		var p1 := c_gb.state.fighters[0]
		var inp := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S2) if (p1.active_move_id == "heavy_forward" and p1.move_hit_or_blocked) else VirtualInputFrame.new()
		c_gb.state.fighters[0].energy_points = 2
		var evs := c_gb.step(inp, blk)
		for ev in evs:
			if str(ev.get("type", "")) == "guard_break":
				saw_gb = true
			if str(ev.get("type", "")) == "hit" and not bool(ev.get("blocked", true)) and not bool(ev.get("guard_break", false)):
				saw_followup = true
	_assert(saw_gb and saw_followup, "Iron Striker guard_break (→+H) cancels cleanly into S2 punish")

	# 3. Qingfeng ↓+L -> H -> S2 combo chain connects cleanly
	var c_qf := BattleController.new()
	c_qf.setup(f0, f1, st, 3004, fx, mr)
	_advance_to_fighting(c_qf)
	c_qf.state.fighters[0].x = 200.0
	c_qf.state.fighters[1].x = 236.0
	c_qf.state.fighters[0].energy_points = 2
	var idle := VirtualInputFrame.new()
	var max_combo := 0
	var stage_step := 1
	c_qf.step(VirtualInputFrame.new(0, 1, VirtualInputFrame.BTN_LIGHT), idle)
	for _i in range(70):
		var p1 := c_qf.state.fighters[0]
		var inp := idle
		if p1.move_hit_or_blocked:
			if stage_step == 1 and p1.active_move_id == "light_down":
				inp = VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY)
				stage_step = 2
			elif stage_step == 2 and p1.active_move_id == "heavy_neutral":
				inp = VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S2)
				stage_step = 3
		c_qf.step(inp, idle)
		max_combo = maxi(max_combo, c_qf.state.fighters[1].combo_count)
	_assert(max_combo >= 3, "Qingfeng ↓+L -> H -> S2 connects as 3+ hit combo (got %d)" % max_combo)


func _test_minimal_mechanism_free_stage(f0: Dictionary, f1: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	# Pure core stage with NO hazards, NO pickups, NO bounce_walls, NO props, NO hazard_fx
	var min_stage := {
		"id": "minimal_arena",
		"name": "Minimal Arena",
		"worldview_label": "Pure",
		"description": "No built-in stage gimmicks.",
		"bounds": {"left": 38.0, "right": 442.0, "floor_y": 236.0, "ceiling_y": 16.0},
		"rim_light": {"color": "#7ce7ff", "strength": 0.4, "dir_x": 0.0, "dir_y": -1.0},
		"assets": {},
		"audio": {},
	}
	var ctrl := BattleController.new()
	ctrl.setup(f0, f1, min_stage, 4001, fx, mr)
	_advance_to_fighting(ctrl)
	var idle := VirtualInputFrame.new()
	for _i in range(180):
		ctrl.step(idle, idle)
	_assert(ctrl.state.hazards.is_empty() and ctrl.state.pickups.is_empty(), "Minimal mechanism-free stage runs cleanly with zero hazards/pickups")


func _test_caiwei_fighter_and_vfx_events(fighters: Dictionary, st: Dictionary, fx: Dictionary, mr: Dictionary) -> void:
	_assert(fighters.has("caiwei"), "ContentLoader loads caiwei fighter from manifest")
	if not fighters.has("caiwei"):
		return
	var cw: Dictionary = fighters["caiwei"]
	var qf: Dictionary = fighters["qingfeng_swordsman"]
	var orb_cfg: Dictionary = (cw.get("presentation", {}) as Dictionary).get("orbit_talismans", {})
	_assert(bool(orb_cfg.get("enabled", false)) and ResourceLoader.exists(str(orb_cfg.get("texture", ""))), "caiwei orbit_talismans config & texture valid")
	_assert(ResourceLoader.exists(str((cw["assets"] as Dictionary).get("ult_cutin", ""))), "caiwei ult_cutin texture exists")

	# Test skill_1: charge_talisman -> sleeve_seal_flash -> projectile_spawn (consume_orbit) -> projectile_ended on hit
	var ctrl := BattleController.new()
	ctrl.setup(cw, qf, st, 3001, fx, mr)
	_advance_to_fighting(ctrl)
	ctrl.state.fighters[0].x = 140.0
	ctrl.state.fighters[1].x = 290.0
	ctrl.state.fighters[0].energy_points = 3
	var idle := VirtualInputFrame.new()
	var saw_charge := false
	var saw_flash := false
	var saw_spawn_orbit := false
	var saw_end := false
	var evs0 := ctrl.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S1), idle)
	for ev in evs0:
		if str(ev.get("type", "")) == "vfx" and str(ev.get("kind", "")) == "charge_talisman":
			saw_charge = true
	for _i in range(90):
		var evs := ctrl.step(idle, idle)
		for ev in evs:
			var et := str(ev.get("type", ""))
			if et == "vfx" and str(ev.get("kind", "")) == "charge_talisman":
				saw_charge = true
			if et == "vfx" and str(ev.get("kind", "")) == "sleeve_seal_flash":
				saw_flash = true
			if et == "projectile_spawn" and bool(ev.get("consume_orbit", false)):
				saw_spawn_orbit = true
			if et == "projectile_ended":
				saw_end = true
	_assert(saw_charge and saw_flash, "caiwei skill_1 emits charge_talisman and cast-point sleeve_seal_flash events")
	_assert(saw_spawn_orbit, "caiwei skill_1 emits projectile_spawn with consume_orbit=true")
	_assert(saw_end, "caiwei talisman projectile emits projectile_ended for pixel dissolve")
	_assert(ctrl.state.fighters[1].hp < ctrl.state.fighters[1].max_hp, "caiwei skill_1 talisman hits opponent")

	# Test skill_3: single super_freeze + cinnabar_seal_slam event + heavy multi-hit damage
	var c_s3 := BattleController.new()
	c_s3.setup(cw, qf, st, 3002, fx, mr)
	_advance_to_fighting(c_s3)
	c_s3.state.fighters[0].x = 190.0
	c_s3.state.fighters[1].x = 250.0
	c_s3.state.fighters[0].energy_points = 3
	var freezes := 0
	var saw_seal := false
	var evs_s3 := c_s3.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S3), idle)
	for ev in evs_s3:
		if str(ev.get("type", "")) == "super_freeze":
			freezes += 1
	for _i in range(130):
		var evs := c_s3.step(idle, idle)
		for ev in evs:
			if str(ev.get("type", "")) == "super_freeze":
				freezes += 1
			if str(ev.get("type", "")) == "vfx" and str(ev.get("kind", "")) == "cinnabar_seal_slam":
				saw_seal = true
	_assert(freezes == 1, "caiwei skill_3 triggers EXACTLY 1 super_freeze (got %d)" % freezes)
	_assert(saw_seal, "caiwei skill_3 emits cinnabar_seal_slam VFX event")
	_assert(c_s3.state.fighters[1].hp < c_s3.state.fighters[1].max_hp - 180, "caiwei skill_3 deals heavy damage")

	# Determinism check for caiwei vs qingfeng
	var d1 := BattleController.new()
	var d2 := BattleController.new()
	d1.setup(cw, qf, st, 4242, fx, mr)
	d2.setup(cw, qf, st, 4242, fx, mr)
	var b1 := BotAI.new("hard", cw, 11)
	b1.set_fighter_data_context(d1.fighter_data)
	var b2 := BotAI.new("hard", cw, 11)
	b2.set_fighter_data_context(d2.fighter_data)
	var b3 := BotAI.new("medium", qf, 22)
	b3.set_fighter_data_context(d1.fighter_data)
	var b4 := BotAI.new("medium", qf, 22)
	b4.set_fighter_data_context(d2.fighter_data)
	for _t in range(360):
		d1.step(b1.sample_input(d1.state, 0), b3.sample_input(d1.state, 1))
		d2.step(b2.sample_input(d2.state, 0), b4.sample_input(d2.state, 1))
	_assert(d1.state.compute_state_hash() == d2.state.compute_state_hash(), "caiwei 60Hz determinism: identical state hash after 360 ticks")

