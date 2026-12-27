extends SceneTree
## Offline visual check for the stage pipeline, not part of the match loop.
## Run via scripts/art_pipeline/build_stages.py --preview <godot console executable>.

func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		printerr("Expected stage id and output directory")
		quit(2)
		return
	var config_path := "res://content/stages/%s/stage.json" % args[0]
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(config_path))
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(640, 360)
	var grid := Node2D.new()
	grid.scale = Vector2.ONE * (4.0 / 3.0)
	root.add_child(grid)
	var renderer := StageRenderer.new()
	grid.add_child(renderer)
	var rig := preload("res://src/render/arena_camera.gd").new()
	rig.setup(data)
	renderer.setup(data)
	var st := BattleState.new()
	var rng := DeterministicRng.new(334)
	var fighters: Array[Dictionary] = [{}, {}]
	for i in range(2):
		var f := BattleState.FighterState.new()
		f.index = i
		f.x = 100.0 + 280.0 * i
		st.fighters.append(f)
	StageSim.reset_timers(st, data)
	st.stage_frame = 615
	# Showcase the bridge shadow, bumper recoil, prewarning and successful capture.
	renderer.sync_from_state(st, 0.0, 4.9)
	for i in range(100):
		st.events.clear()
		if st.bounce_walls_enabled:
			if i == 16:
				st.wall_flash_left = 18
			if i == 82:
				st.wall_flash_right = 18
		if i == 59:
			st.fighters[0].x = float(data.camera.world_width) * 0.5
		for _tick in range(3):
			StageSim.step(st, data, fighters, null, rng, true)
		var phase := TAU * i / 100.0
		var center := float(data.camera.world_width) * 0.5 - 95.0 * sin(phase)
		var half_gap := 92.0 + 160.0 * pow(sin(phase * 0.5), 6)
		var camera_transform := rig.follow(maxf(data.bounds.left, center - half_gap), minf(data.bounds.right, center + half_gap), 0.05)
		renderer.sync_from_state(st, rig.offset, 0.05)
		renderer.transform = camera_transform
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var out := args[1].path_join("%03d.png" % i)
		if image == null or image.save_png(out) != OK:
			printerr("Cannot capture stage frame ", out)
			quit(1)
			return
	quit(0)
