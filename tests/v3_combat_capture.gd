extends SceneTree
## Replay taps and held directions with no hardware input. Capture from the game's
## actual scene using --fixed-fps 60 --write-movie .godot/combat.avi.
## --headless ... -- --probe prints action timings without rendering.
## --resolution 1920x1080 --disable-vsync ... -- --bench measures real frames.

const L := VirtualInputFrame.BTN_LIGHT
const H := VirtualInputFrame.BTN_HEAVY
const S1 := VirtualInputFrame.BTN_S1
const S2 := VirtualInputFrame.BTN_S2
const S3 := VirtualInputFrame.BTN_S3
const GUARD := VirtualInputFrame.BTN_BLOCK
const DASH := VirtualInputFrame.BTN_DASH
const JUMP := VirtualInputFrame.BTN_JUMP
const DT := 1.0 / 60.0
# Key, P1 index, P2 index, arena index, initial energy, skipped lead-in, length.
const SHOTS := [
	["spar", 0, 1, 0, 1, 0, 248],
	["rail", 0, 1, 0, 2, 52, 132],
	["blade", 0, 1, 0, 3, 0, 188],
	["plate", 0, 1, 1, 1, 640, 206],
	["mirror", 0, 0, 1, 2, 0, 142],
	["piston", 0, 1, 1, 3, 0, 178],
]

var _config: Node
var _battle: Node
var _sim: BattleController
var _probe := false
var _bench := false
var _samples: Array[int] = []
var _last_time: int = 0
var _counts := {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_probe = OS.get_cmdline_user_args().has("--probe")
	_bench = OS.get_cmdline_user_args().has("--bench")
	_config = root.get_node("GameConfig")
	var legacy := OS.get_cmdline_user_args().has("--legacy")
	if legacy:
		var sample := ContentLoader.load_all_from_manifest("res://tests/legacy_manifest.json")
		if not sample.ok:
			quit(1)
			return
		_config.registry = sample.data
	elif not _config.content_loaded or _config.registry.manifest.schema_version != "3.0":
		printerr("Recording requires a valid 3.0 content manifest")
		quit(1)
		return
	_config.mode = "vs_local"
	_config.touch_ui_enabled = false
	if _bench:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		RenderingServer.frame_post_draw.connect(_sample_frame)
		print("[bench] ", RenderingServer.get_video_adapter_name(), "  ", root.size)
	for shot in SHOTS:
		if legacy and shot[0] != "spar":
			continue
		_prepare(shot)
		if _bench:
			# Exclude asset loads and warm-up from frame timing.
			for _i in 20:
				await physics_frame
			_last_time = Time.get_ticks_usec()
		var key := str(shot[0])
		for frame in range(int(shot[6])):
			if _bench:
				await physics_frame
			elif not _probe:
				await process_frame
			var pair := _input_at(key, frame)
			var events := _sim.step(pair[0], pair[1])
			_report(events, key, frame)
			if not _probe:
				_present(events)
		_last_time = 0
		print("[replay] ", key, "  hash ", _sim.state.compute_state_hash())
	if _bench:
		if not legacy:
			await _stress()
		_print_stats()
	if not _probe:
		await RenderingServer.frame_post_draw
	print("[replay] events ", _counts)
	quit()


func _prepare(shot: Array) -> void:
	var fighters: Array = _config.get_fighter_order()
	var stages: Array = _config.get_stage_order()
	_config.p1_fighter_id = fighters[int(shot[1])]
	_config.p2_fighter_id = fighters[int(shot[2])]
	_config.stage_id = stages[int(shot[3])]
	var rules: Dictionary = _config.get_match_rules()
	rules["starting_energy_points"] = int(shot[4])
	var first: Dictionary = _config.get_fighter_data(_config.p1_fighter_id)
	var second: Dictionary = _config.get_fighter_data(_config.p2_fighter_id)
	if _probe:
		_sim = BattleController.new()
	else:
		if _battle != null:
			_battle.free()
		_battle = load("res://scenes/BattleScene.tscn").instantiate()
		root.add_child(_battle)
		_battle.set_physics_process(false)
		# We cut directly to the fight, without the round-start announcement.
		for player in _battle._audio._players:
			player.stop()
		_sim = _battle._controller
	_sim.setup(first, second, _config.get_stage_data(_config.stage_id), 710, _config.get_fx_profile(), rules)
	var idle := VirtualInputFrame.new()
	while _sim.state.phase == BattleState.MatchPhase.ROUND_INTRO:
		_sim.step(idle, idle)
	for _i in range(int(shot[5])):
		if shot[0] == "rail":
			_sim.step(VirtualInputFrame.new(1), VirtualInputFrame.new(1))
		else:
			_sim.step(idle, idle)
	if not _probe:
		_battle._hud.setup(first, second)
		_present([])


func _present(events: Array[Dictionary]) -> void:
	_battle._battle_view.process_events(events)
	_battle._audio.process_events(events)
	_battle._hud.process_events(events)
	_battle._battle_view.sync_from_state(_sim.state, DT)
	_battle._hud.sync_from_state(_sim.state, DT)


func _input_at(key: String, t: int) -> Array[VirtualInputFrame]:
	var p := VirtualInputFrame.new()
	var q := VirtualInputFrame.new()
	match key:
		"spar":
			if t == 14: p.buttons = S1
			if t == 13: q.buttons = S1
			if t >= 56 and t < 86:
				p.move_x = 1
				q.move_x = -1
			if t >= 86 and t < 119: q.buttons = GUARD
			if t in [89, 98, 183, 193]: p.buttons = L
			if t == 126: q.buttons = H
			if t >= 164 and t < 181: p.move_x = 1
			if t == 204: p.buttons = H
		"rail":
			if t < 36: p.move_x = 1
			if t == 6: p.buttons = DASH
			if t == 38: p = VirtualInputFrame.new(1, 0, H)
			if t == 60: p.buttons = S2
		"blade", "piston":
			if t >= 6 and t < 35:
				p.move_x = 1
				q.move_x = -1
			var attacker := p if key == "blade" else q
			if t in [36, 45]: attacker.buttons = L
			if t == 57: attacker.buttons = H
			if t == 72: attacker.buttons = S3
		"plate":
			if t < 35: p.move_x = 1
			if t >= 105 and t < 117: q.move_x = -1
			if t == 105: q.buttons = DASH
			if t >= 106 and t < 163: p.buttons = GUARD
			if t == 122: q = VirtualInputFrame.new(-1, 0, H)
			if t == 142: q.buttons = S1
		"mirror":
			if t == 12:
				p.buttons = S1
				q.buttons = S1
			if t == 55: q = VirtualInputFrame.new(-1, 0, JUMP)
			if t >= 53 and t < 76: p.move_x = 1
			if t == 81: q.buttons = H
			if t == 113: p = VirtualInputFrame.new(0, 1, H)
	return [p, q]


func _report(events: Array[Dictionary], key: String, t: int) -> void:
	for ev in events:
		var kind := str(ev.type)
		if kind == "projectile_ended" and ev.reason == "clash":
			kind = "clash"
		if kind == "hit" and ev.get("blocked", false):
			kind = "guard"
		if kind not in ["hit", "guard", "clash", "guard_break", "super_freeze", "pickup", "wall_bounce"]:
			continue
		_counts[kind] = int(_counts.get(kind, 0)) + 1
		if _probe:
			print("%s %03d %s %s ×%d" % [key, t, kind, ev.get("move_id", ""), ev.get("combo_count", 0)])
	if _probe and t % 20 == 0:
		var f := _sim.state.fighters
		print("  %03d   %3d %s %3d %s  %d / %d" % [t, f[0].x, f[0].active_move_id, f[1].x, f[1].active_move_id, f[0].energy_points, f[1].energy_points])


func _stress() -> void:
	# Alternate supers on both stages. The snapshots include meter, frozen
	# counters and positions. Reuse the same view so effect pools stay hot.
	for shot in [SHOTS[2], SHOTS[5]]:
		_prepare(shot)
		for _i in 12:
			await physics_frame
		var snap := _sim.state.to_dict()
		_last_time = Time.get_ticks_usec()
		for _repeat in 2:
			_sim.restore_snapshot(snap)
			for t in range(180):
				await physics_frame
				var pair := _input_at(shot[0], t + 6)
				var ev := _sim.step(pair[0], pair[1])
				_report(ev, "stress", t)
				_present(ev)
		_last_time = 0


func _sample_frame() -> void:
	if _last_time != 0:
		var now := Time.get_ticks_usec()
		_samples.append(now - _last_time)
		_last_time = now


func _print_stats() -> void:
	if _samples.is_empty():
		printerr("No frames captured")
		return
	_samples.sort()
	var total := 0
	var long_frames := 0
	for elapsed in _samples:
		total += elapsed
		if elapsed > 16667:
			long_frames += 1
	var n := _samples.size()
	print("[bench] n=%d avg=%.1f FPS p50=%.2f p95=%.2f p99=%.2f max=%.2f ms over16.67=%d" % [
		n, n * 1e6 / float(total), _samples[n / 2] * 0.001, _samples[int(n * .95)] * 0.001,
		_samples[int(n * .99)] * 0.001, _samples[-1] * 0.001, long_frames,
	])
