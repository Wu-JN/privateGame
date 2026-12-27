extends Node

func _ready() -> void:
	var quick := GameConfig.get_stage_order().size() == 1
	if quick:
		var ids := ["sky_rail", "ember_docks"]
		GameConfig.registry.stage_order = ids
		for id in ids:
			GameConfig.registry.stages[id] = JSON.parse_string(FileAccess.get_file_as_string("res://content/stages/" + id + "/stage.json"))
		GameConfig.stage_id = ids[0]
	var router: MainRouter = load("res://scenes/Main.tscn").instantiate()
	add_child(router)
	await write_frame("main")
	router._current_scene._activate("guide")
	await write_frame("guide")
	router._current_scene._close_guide()
	router.go_to_select("vs_bot")
	await get_tree().create_timer(0.4).timeout
	await write_frame("select")
	if quick:
		var select = router._current_scene
		var portrait_ids := ["yanling", "maoqi"]
		for i in 2:
			var pic := Image.load_from_file(ProjectSettings.globalize_path("res://raw_assets/fighters/" + portrait_ids[i] + "/portrait.png"))
			if i == 1:
				pic.flip_x()
			select._portraits[i] = ImageTexture.create_from_image(pic)
			select._preview.actors[i].scale *= 1.5
		select.queue_redraw()
		await write_frame("portraits")
	if GameConfig.get_stage_order().size() > 1:
		router._current_scene._switch(2, 1)
		router._current_scene._switch(1, -1)
		await write_frame("mirror")
		router._current_scene._switch(1, 1)
		if quick:
			GameConfig.stage_id = "rift_shrine"
			router._current_scene._stages = ["rift_shrine"]
			router._current_scene._stage_index = 0
	router._current_scene._fight_now()
	await get_tree().create_timer(0.4).timeout
	await write_frame("round")
	await get_tree().create_timer(1.4).timeout
	await write_frame("battle")
	var battle = router._current_scene
	battle._controller.state.fighters[0].hook_data.meter = 2
	battle._controller.state.fighters[0].energy_points = 3
	battle._controller.state.fighters[1].combo_count = 4
	battle._controller.state.fighters[1].hp -= 230
	var ev: Array[Dictionary] = [{"type":"super_freeze", "owner_index":0, "duration":35, "banner_text":"岚风无影斩", "color":"#35cccc"}]
	battle._hud.process_events(ev)
	await get_tree().create_timer(.2).timeout
	await write_frame("cutin")
	await get_tree().create_timer(.45).timeout
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	battle._unhandled_input(esc)
	await write_frame("pause")
	battle._move_list.visible = true
	await write_frame("move")
	router.go_to_select("training")
	await get_tree().create_timer(0.4).timeout
	router._current_scene._fight_now()
	await get_tree().create_timer(1.85).timeout
	await write_frame("training")
	router.queue_free()
	await get_tree().create_timer(0.35).timeout
	get_tree().quit()

func write_frame(tag: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	var err := get_viewport().get_texture().get_image().save_png("res://.godot/arcade_" + tag + ".png")
	print("screenshot ", tag, " status ", err)
