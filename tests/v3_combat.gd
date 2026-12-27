extends SceneTree
## Run with --headless --path . --script res://tests/v3_combat.gd.
## Logic fixtures isolate the boundary cases from individual fighters' balance.


const Action := BattleState.FighterAction
var idle := VirtualInputFrame.new()
var _passed := 0
var _failed := 0
var standard: Dictionary
var rail: Dictionary
var docks: Dictionary


func _init() -> void:
	var fixture := ContentLoader.load_all_from_manifest("res://tests/legacy_manifest.json")
	if not fixture.ok:
		quit(1)
		return
	standard = fixture.data.fighters[fixture.data.fighter_order[0]].duplicate(true)
	standard.erase("hook")
	standard.format_version = 3
	standard._meta.animations.land = {"durations": [2, 2, 2]}
	standard.moves.light_1 = {
		"anim": "light", "startup": 4, "active": 2, "recovery": 12, "energy_cost": 0,
		"cancel_into": ["light_2", "heavy_neutral", "heavy_down"], "chain_next": "light_2",
		"cancel_windows": {"hit": [6, 10], "block": [8, 9], "whiff": [10, 11]},
		"blocks": [
			{"type": "vfx", "frame": 4, "kind": "wind_cut"},
			{"type": "hitbox", "id": "tap", "frame": 4, "duration": 2, "strength": "light",
				"rect": {"x": 12, "y": -45, "w": 36, "h": 16}, "hitstop": 4,
				"hitstun": 15, "hit_sfx": "contact", "knockback_x": 0, "damage": 40},
		],
	}
	rail = _stage("sky_rail")
	docks = _stage("ember_docks")
	_test_frame_contract()
	_test_cancel_windows()
	_test_edges()
	_test_zone()
	_test_replay()
	_test_walls()
	_test_crossup()
	_test_movement()
	_test_ai()
	if not OS.get_cmdline_user_args().has("--fixtures"):
		_test_live_content()
	print("V3 combat: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


func _stage(key: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://content/stages/%s/stage.json" % key))


func _check(ok: bool, label: String) -> void:
	if ok:
		_passed += 1
		print("[PASS] ", label)
	else:
		_failed += 1
		printerr("[FAIL] ", label)


func _match(stage: Dictionary, distance: float = 36.0, mechanics: bool = true) -> BattleController:
	var c := BattleController.new()
	c.setup(standard, standard, stage, 123, {}, {"training_mode": true, "stage_mechanics": mechanics})
	c.state.phase = BattleState.MatchPhase.FIGHTING
	c.state.fighters[0].x = 200.0
	c.state.fighters[1].x = 200.0 + distance
	return c


func _advance(c: BattleController, frames: int) -> void:
	for _i in range(frames):
		c.step(idle, idle)


func _count(events: Array, event_type: String, key: String = "") -> int:
	var result := 0
	for e in events:
		if e.type == event_type and (key.is_empty() or e.get("key", "") == key):
			result += 1
	return result


func _test_frame_contract() -> void:
	var c := _match(rail)
	var attacker := c.state.fighters[0]
	var target := c.state.fighters[1]
	var strike := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT)
	var sync := true
	for frame in range(5):
		var ev := c.step(strike, idle)
		var contacts := 1 if frame == 4 else 0
		sync = sync and attacker.move_frame == frame and attacker.anim_frame == frame
		sync = sync and _count(ev, "hit") == contacts and _count(ev, "vfx") == contacts
		sync = sync and _count(ev, "sfx", "contact") == contacts
		for item in ev:
			if item.type == "hit":
				sync = sync and item.move_id == "light_1" and item.facing == 1
	_check(sync, "Frame 0 to 4, pose, hitbox, VFX, contact sound and facing agree")
	_check(target.anim_name == "hitstun" and target.anim_frame == 0, "Defender reacts immediately")
	for _i in range(4):
		sync = sync and c.step(strike, idle).is_empty()
	_check(sync and attacker.move_frame == 4 and target.anim_frame == 0, "Four frozen frames produce no duplicate events")
	var no_retrigger := true
	for _i in range(30):
		var ev := c.step(strike, idle)
		no_retrigger = no_retrigger and _count(ev, "hit") == 0
	_check(no_retrigger and attacker.action == Action.IDLE, "Held attack does not retrigger on thaw or after recovery")


func _test_cancel_windows() -> void:
	var light := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT)
	var heavy := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY)
	var guard := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_BLOCK)
	var c := _match(rail)
	c.step(light, idle)
	_advance(c, 4)
	c.step(VirtualInputFrame.new(0, 1, VirtualInputFrame.BTN_HEAVY), idle)
	_advance(c, 4)
	_check(c.state.fighters[0].move_frame == 5, "Early cancel waits for the configured hit window")
	c.step(idle, idle)
	_check(c.state.fighters[0].active_move_id == "heavy_down", "Directional cancel pressed during freeze survives release")

	c = _match(rail)
	c.step(light, guard)
	for _i in range(4):
		c.step(idle, guard)
	_check(c.state.fighters[1].anim_name == "guard" and c.state.fighters[0].move_blocked, "Guard pose and block outcome agree on contact")
	c.step(heavy, guard)
	_advance(c, 6)
	_check(c.state.fighters[0].active_move_id == "light_1", "Block cannot cancel into heavy")
	c.step(light, guard)
	_check(c.state.fighters[0].active_move_id == "light_2", "Block permits configured light follow-up")
	for timing in [4, 5, 11, 12]:
		c = _match(rail, 180.0)
		c.step(light, idle)
		_advance(c, timing - 1)
		c.step(light, idle)
		_advance(c, maxi(0, 10 - timing))
		var expected := "light_2" if timing in [5, 11] else "light_1"
		_check(c.state.fighters[0].active_move_id == expected, "Six-frame buffer and inclusive whiff window, tap at frame %d" % timing)


func _test_edges() -> void:
	var c := _match(rail, 180.0)
	c.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT), idle)
	_advance(c, 4)
	c.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT), idle)
	c.state.hitstop_frames = 13
	for i in range(13):
		c.step(VirtualInputFrame.new(i % 3 - 1, i % 2), idle)
	_advance(c, 5)
	_check(c.state.fighters[0].active_move_id == "light_2", "Changing directions during hitstop does not evict queued attack")
	_check(c.state.fighters[0].input_buffer.is_empty(), "Move consumes queued edges exactly once")


func _test_zone() -> void:
	var c := _match(docks, 180.0)
	var s := c.state
	var z := s.zone
	var a := s.fighters[0]
	var b := s.fighters[1]
	a.x = float(docks.control_zone.x)
	_advance(c, 659)
	_check(z.phase == "idle" and z.timer == 1, "Plate remains idle through combat frame 659")
	var warn := c.step(idle, idle)
	_check(z.phase == "warning" and z.timer == 60 and _count(warn, "sfx", "hazard_warn") == 1, "Frame 660 warning sounds once")
	s.hitstop_frames = 4
	s.super_freeze_frames = 6
	_advance(c, 10)
	_check(z.timer == 60 and s.stage_frame == 660, "Super freeze and hitstop pause stage clock")
	_advance(c, 60)
	_check(z.phase == "active" and z.timer == 180 and z.progress == 1, "First open frame 720 counts as control frame one")
	_advance(c, 16)
	_check(z.progress == 17 and a.energy_charge == 0, "17 frames do not grant energy")
	b.x = float(docks.control_zone.x) + 38.0
	c.step(idle, idle)
	_check(z.progress == 0 and z.owner == -1, "Simultaneous occupation resets progress")
	a.x = 112.0
	b.action = Action.HITSTUN
	b.stun_frames = 12
	_advance(c, 8)
	_check(z.progress == 0, "Stunned fighter cannot capture")
	b.action = Action.IDLE
	b.stun_frames = 0
	_advance(c, 17)
	var reward := c.step(idle, idle)
	_check(z.phase == "claimed" and z.owner == 1 and b.energy_charge == 50 and _count(reward, "pickup") == 1, "New owner earns 50 charge on frame 18")
	_advance(c, 899 - s.stage_frame)
	_check(z.phase == "claimed" and b.energy_charge == 50, "Claim cannot be duplicated")
	c.step(idle, idle)
	_check(z.phase == "idle" and z.progress == 0 and z.owner == -1, "Frame 900 clears the plate")
	_advance(c, 540)
	_check(z.phase == "active" and z.progress == 1, "Next opening is exactly frame 1440")
	_check(s.hazards.is_empty() and s.pickups.is_empty(), "No random map hits or pickups")
	c = _match(docks, 180.0, false)
	_advance(c, 755)
	_check(c.state.zone.is_empty() and c.state.fighters[0].energy_charge == 0, "Training can turn off the plate")


func _test_replay() -> void:
	var c := _match(docks, 155.0)
	c.state.fighters[1].x = float(docks.control_zone.x)
	c.state.stage_frame = 722
	_advance(c, 8)
	var snap := c.state.to_dict()
	var clone := _match(docks)
	clone.restore_snapshot(snap)
	_check(clone.state.compute_state_hash() == c.state.compute_state_hash(), "Round-trip includes capture progress and combat clock")
	var external := clone.state.to_public_snapshot(0)
	external.zone.progress = 0
	_check(clone.state.zone.progress == 8, "Public observation does not alias internal state")
	clone.state.zone.progress = 0
	_check(clone.state.compute_state_hash() != c.state.compute_state_hash(), "Changed capture progress changes state hash")
	clone.restore_snapshot(snap)
	_advance(c, 120)
	_advance(clone, 120)
	_check(clone.state.compute_state_hash() == c.state.compute_state_hash(), "Restored match stays deterministic across reward and training timer")
	c = _match(rail)
	c.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT), idle)
	_advance(c, 4)
	c.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY), idle)
	snap = c.state.to_dict()
	clone = _match(rail)
	clone.restore_snapshot(snap)
	var same := true
	for _i in range(35):
		same = same and c.step(idle, idle) == clone.step(idle, idle)
		same = same and c.state.compute_state_hash() == clone.state.compute_state_hash()
	_check(same, "Buffered input snapshot mid-hitstop reproduces events and states")


func _test_walls() -> void:
	for enabled in [true, false]:
		var c := _match(rail, 36.0, enabled)
		var f := c.state.fighters[1]
		f.x = c.state.stage_right
		f.vx = 260.0
		f.grounded = false
		f.y -= 10.0
		f.action = Action.HITSTUN
		f.stun_frames = 15
		f.wall_bounce_armed = true
		var ev := c.step(idle, idle)
		_check(_count(ev, "wall_bounce") == int(enabled), "Wall bounce follows training rules, active %s" % enabled)
		if enabled:
			var hp := f.hp
			c.state.hitstop_frames = 0
			f.x = c.state.stage_right
			f.vx = 260.0
			f.wall_bounce_armed = true
			ev = c.step(idle, idle)
			_check(_count(ev, "wall_bounce") == 0 and f.hp == hp, "Bounce limited to once per combo, without stage damage")


func _test_crossup() -> void:
	var c := _match(rail)
	c.fighter_data[0] = standard.duplicate(true)
	var attack: Dictionary = c.fighter_data[0].moves.heavy_neutral
	attack.startup = 8
	attack.active = 1
	attack.recovery = 5
	attack.cancel_into = []
	attack.blocks = [
		{"type": "impulse", "frame": 0, "pass_through": true, "vx": 1050.0},
		{"type": "impulse", "frame": 8, "vx": 0.0},
		{"type": "vfx", "kind": "wind_final", "frame": 8, "offset_x": 12.0},
		{"type": "hitbox", "id": "slash", "frame": 8, "duration": 1, "strength": "super",
			"rect": {"x": 5, "y": -40, "w": 55, "h": 35}, "hitstop": 10, "damage": 100},
	]
	var a := c.state.fighters[0]
	var b := c.state.fighters[1]
	var heavy := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_HEAVY)
	var snap := c.state.to_dict()
	c.step(heavy, idle)
	_advance(c, 7)
	var normal_travel := a.x - 200.0
	_check(a.pass_through and a.x > b.x and a.facing == -1, "Pass-through impulse crosses defender and turns")
	var ev := c.step(idle, idle)
	var fx_sync := false
	for event in ev:
		if event.type == "vfx":
			fx_sync = event.facing == -1 and is_equal_approx(float(event.x), a.x - 12.0)
	_check(not a.pass_through and _count(ev, "hit") == 1 and fx_sync, "Recovery impulse restores pushboxes and aligns turned hit and slash")
	c.restore_snapshot(snap)
	c.state.fighters[0].hook_data.travel_mult = 1.25
	c.step(heavy, idle)
	_advance(c, 7)
	_check(is_equal_approx(c.state.fighters[0].x - 200.0, normal_travel * 1.25), "Hook scales horizontal travel without affecting frame count")

	c = _match(rail, 145.0)
	c.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S1), idle)
	var aligned := false
	for i in range(25):
		ev = c.step(idle, idle)
		for event in ev:
			if event.type == "projectile_spawn" and not c.state.projectiles.is_empty():
				aligned = c.state.projectiles[0].x == event.x and c.state.projectiles[0].y == event.y
	_check(aligned, "Projectile spawns at its reported muzzle position")


func _test_movement() -> void:
	var c := _match(rail, 56.0)
	var a := c.state.fighters[0]
	c.step(VirtualInputFrame.new(-1), idle)
	_check(a.anim_name == "walk_back", "Backward movement uses distinct pose")
	c.step(VirtualInputFrame.new(-1, 0, VirtualInputFrame.BTN_DASH), idle)
	_check(a.anim_name == "dash_back", "Backward dash uses distinct pose")
	c = _match(rail, 56.0)
	a = c.state.fighters[0]
	c.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_JUMP), idle)
	var seen := {}
	for i in range(80):
		seen[a.anim_name] = true
		if a.anim_name == "land":
			break
		c.step(idle, idle)
	_check(seen.has("jump") and seen.has("fall") and seen.has("land"), "Jump, descent and landing are distinct")
	c.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_LIGHT), idle)
	_check(a.active_move_id == "light_1", "Landing art does not block input")
	c = _match(rail, 56.0)
	var jumps := 0
	for _i in range(108):
		jumps += _count(c.step(VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_JUMP), idle), "sfx", "jump")
	_check(jumps == 1 and c.state.fighters[0].grounded, "Holding jump does not spend the same press twice")


func _test_ai() -> void:
	var c := _match(docks, 235.0)
	c.state.fighters[0].x = 50.0
	c.state.stage_frame = 659
	c.step(idle, idle)
	var bot := BotAI.new("hard", standard, 818)
	bot.set_fighter_data_context(c.fighter_data)
	var sought := false
	var instant := false
	for i in range(48):
		var cmd := bot.sample_input(c.state, 0)
		if i < 5 and (cmd.move_x != 0 or cmd.buttons != 0):
			instant = true
		sought = sought or bot.debug_intent == "SEEK_ZONE"
		c.step(cmd, idle)
	_check(not instant and sought, "Hard bot observes reaction delay, then seeks visible zone")
	var obs := c.state.to_public_snapshot(0, c.fighter_data)
	_check(not obs.opp.has("last_input") and not obs.opp.has("input_buffer"), "Public observation contains no opposing inputs")


func _test_live_content() -> void:
	var live := ContentLoader.load_all_from_manifest("res://content/manifest.json")
	if not live.ok or live.data.manifest.schema_version != "3.0":
		_check(false, "v3 live manifest available")
		return
	_check(live.data.fighter_order.size() == 2 and live.data.stage_order.size() == 2, "Two live fighters and two stages")
	for stage in live.data.stages.values():
		for one in live.data.fighters.values():
			for two in live.data.fighters.values():
				var game := BattleController.new()
				game.setup(one, two, stage, 541, live.data.fx_profile)
				var bot1 := BotAI.new("hard", one, 192)
				var bot2 := BotAI.new("medium", two, 807)
				bot1.set_fighter_data_context(game.fighter_data)
				bot2.set_fighter_data_context(game.fighter_data)
				var hits := 0
				var poses := true
				for tick in range(18000):
					var ev := game.step(bot1.sample_input(game.state, 0), bot2.sample_input(game.state, 1))
					hits += _count(ev, "hit")
					for f in game.state.fighters:
						poses = poses and game.fighter_data[f.index]._meta.animations.has(f.anim_name)
					if game.state.phase == BattleState.MatchPhase.MATCH_OVER:
						break
				_check(hits > 0 and poses and game.state.phase == BattleState.MatchPhase.MATCH_OVER, "%s vs %s @ %s finishes with valid poses" % [one.id, two.id, stage.id])
