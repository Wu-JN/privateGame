extends SceneTree
## Exercise the real two-fighter gameplay packs independently of sheet publication.

var errors := 0
var checks := 0
var idle := VirtualInputFrame.new()
var guard := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_BLOCK)
var special := VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_S3)


func _initialize() -> void:
	var roster: Array[Dictionary] = []
	for name in ["yanling", "maoqi"]:
		roster.append(JSON.parse_string(FileAccess.get_file_as_string("res://content/fighters/%s/fighter.json" % name)))
	for name in ["sky_rail", "ember_docks"]:
		var stage: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/stages/%s/stage.json" % name))
		for owner in range(2):
			for mode in ["hit", "guard", "miss", "ko", "corner", "training"]:
				_special(roster, stage, owner, mode)
		for one in roster:
			for two in roster:
				for mode in ["easy", "medium", "hard", "local", "training"]:
					_simulate(one, two, stage, mode)
	print("Real gameplay packs: %d checks, %d errors" % [checks, errors])
	quit(1 if errors else 0)


func _check(ok: bool, context: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("FAIL ", context)


func _special(roster: Array[Dictionary], stage: Dictionary, owner: int, mode: String) -> void:
	var c := BattleController.new()
	c.setup(roster[0], roster[1], stage, 789, {}, {"starting_energy_points": 3, "training_mode": mode == "training"})
	var s := c.state
	s.phase = BattleState.MatchPhase.FIGHTING
	var target := s.fighters[1-owner]
	s.fighters[0].x = 260
	s.fighters[1].x = 298
	if mode == "miss":
		target.x += 186 * s.fighters[owner].facing
	if mode == "corner":
		target.x = s.stage_right if owner == 0 else s.stage_left
		s.fighters[owner].x = target.x - 38 * s.fighters[owner].facing
	if mode in ["ko","training"]:
		target.hp = 1
	var track: Dictionary = roster[owner].moves.skill_3.cinematic
	var label := "%s %s %s " % [stage.id,roster[owner].id,mode]
	var hits := 0
	var cutins := 0
	var locked := 0
	var saved := {}
	var lock_timer := -1
	var clock_ok := true
	for tick in range(240):
		var a := special if tick == 0 else idle
		var b := guard if mode == "guard" else idle
		var events := c.step(a,b) if owner == 0 else c.step(b,a)
		for event in events:
			if event.type in ["cinematic_start","super_freeze"]:
				cutins += 1
			if event.type == "hit":
				hits += 1
		if not s.cinematic.is_empty():
			if locked == 0:
				lock_timer = s.round_timer_frames
			clock_ok = clock_ok and lock_timer == s.round_timer_frames and s.phase == BattleState.MatchPhase.FIGHTING
			locked += 1
			if locked == 36:
				saved = s.to_dict()
		elif locked:
			break
	var confirmed := mode not in ["guard","miss"]
	_check(cutins == (1 if confirmed else 0), label+"cutin count")
	_check(locked == (int(track.duration) if confirmed else 0) and clock_ok, label+"lock %d" % locked)
	_check(hits == (1 + track.hits.size() if confirmed else (1 if mode == "guard" else 0)), label+"hits %d" % hits)
	_check((s.phase == BattleState.MatchPhase.ROUND_OVER) == (mode == "ko"), label+"round timing")
	_check(mode != "training" or target.hp > 0, label+"training survival")
	_check(not s.fighters[owner].pass_through and s.fighters[0].x >= s.stage_left and s.fighters[1].x <= s.stage_right, label+"release")
	if not saved.is_empty():
		var final_hash := s.compute_state_hash()
		c.restore_snapshot(saved)
		for i in range(180):
			if s.cinematic.is_empty():
				break
			c.step(idle, idle)
		_check(final_hash == s.compute_state_hash(), label+"restored state")


func _simulate(one: Dictionary, two: Dictionary, stage: Dictionary, mode: String) -> void:
	var c := BattleController.new()
	c.setup(one, two, stage, 541, {}, {"training_mode":mode == "training"})
	var left := BotAI.new("hard", one, 192)
	var right := BotAI.new(mode if mode in ["easy","medium","hard"] else "medium", two, 807)
	left.set_fighter_data_context(c.fighter_data)
	right.set_fighter_data_context(c.fighter_data)
	var hits := 0
	for tick in range(1200):
		var a := left.sample_input(c.state, 0)
		var b := right.sample_input(c.state, 1)
		if mode == "training":
			b = idle
		elif mode == "local":
			b = VirtualInputFrame.new(-1, 0, VirtualInputFrame.BTN_HEAVY if tick % 42 == 0 else 0)
		for event in c.step(a, b):
			if event.type == "hit":
				hits += 1
	_check(hits > 0, "%s %s vs %s %s" % [stage.id, one.id, two.id, mode])
