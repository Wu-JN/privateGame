extends SceneTree
## Deterministic coverage checks plus optional in-engine capture with -- --capture.
const CameraRig = preload("res://src/render/arena_camera.gd")
const Track = preload("res://src/render/pose_track.gd")
const Preview = preload("res://src/debug/wide_arena.gd")
const CASES := [[208,392], [48,552], [48,130], [453,552], [520,80], [102,490]]
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, description: String) -> void:
	if not condition:
		failed += 1
		printerr("FAIL ", description)


func _run() -> void:
	var config := root.get_node("GameConfig")
	if not Preview.install(config):
		quit(1)
		return
	var clip := {"durations":[3,2,4], "loop":false}
	for tick in 12:
		check(Track.slot_at(clip,tick) == (0 if tick < 3 else (1 if tick < 5 else 2)), "pose hold")
	clip.loop = true
	check(Track.slot_at(clip, 9) == 0 and Track.slot_at(clip, 21) == 1, "pose loop")
	var capture := OS.get_cmdline_user_args().has("--capture")
	if capture:
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		root.size = Vector2i(640,360)
	var ids: Array = config.get_fighter_order()
	var first: Dictionary = config.get_fighter_data(ids[0])
	var second: Dictionary = config.get_fighter_data(ids[1])
	for key in config.get_stage_order():
		var stage: Dictionary = config.get_stage_data(key)
		var rig := CameraRig.new()
		rig.setup(stage)
		for pair in CASES:
			var tr := rig.follow(pair[0], pair[1], 1.0/60)
			for foot in pair:
				var p := tr * Vector2(foot,236)
				check(p.x >= 37.5 and p.x <= 442.5, "feet stay in frame %s" % str(p))
				check(absf(p.y - 236.0) < 0.4, "floor stability")
			check(tr.x.x >= 0.7999 and tr.x.x <= 1.0001, "limited zoom")
		var battle := BattleController.new()
		battle.setup(first,second,stage,2305,config.get_fx_profile(),{"training_mode":true})
		var state := battle.state
		var idle := VirtualInputFrame.new()
		for i in 120:
			battle.step(idle,idle)
		for i in 200:
			battle.step(VirtualInputFrame.new(-1),VirtualInputFrame.new(1))
		check(state.fighters[0].x == state.stage_left and state.fighters[1].x == state.stage_right, "both walls reachable")
		if not capture:
			continue
		var holder := Node2D.new()
		holder.scale = Vector2.ONE * (4.0/3.0)
		root.add_child(holder)
		var view := BattleView.new()
		holder.add_child(view)
		view.setup(first,second,stage,config.get_fx_profile())
		for i in CASES.size():
			var pair: Array = CASES[i]
			state.fighters[0].x = pair[0]
			state.fighters[1].x = pair[1]
			view.sync_from_state(state, 1.0)
			await RenderingServer.frame_post_draw
			var path := "res://preview/%s_camera_%d.png" % [key,i]
			check(root.get_texture().get_image().save_png(path) == OK, path)
		holder.free()
	print("CAMERA & POSE: ", failed, " failures")
	quit(int(failed > 0))
