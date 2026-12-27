extends Node

var router: MainRouter
var count := 0
var errors := 0

func _ready() -> void:
	if OS.get_cmdline_user_args().has("--wide"):
		if not preload("res://src/debug/wide_arena.gd").install(GameConfig):
			get_tree().quit(2)
			return
	router = load("res://scenes/Main.tscn").instantiate()
	add_child(router)
	await frames(4)
	var menu = router._current_scene
	check(menu._buttons[0].has_focus(), "Main menu starts on arcade")
	await key(KEY_DOWN)
	check(menu._buttons[1].has_focus(), "Down selects local")
	await key(KEY_DOWN)
	await key(KEY_DOWN)
	await key(KEY_ENTER)
	check(menu._guide.visible and menu._guide.close_button.has_focus(), "Open controls via keyboard")
	await key(KEY_ESCAPE)
	check(not menu._guide.visible and menu._buttons[3].has_focus(), "Close controls")
	await key(KEY_UP)
	await key(KEY_ENTER, 26)
	check(GameConfig.mode == "training", "Training mode")
	var select = router._current_scene
	check(select._fight.has_focus(), "Enter selected")
	var initial = select._indices[0]
	await key(KEY_D)
	check(select._indices[0] != initial, "Switch P1")
	await key(KEY_A)
	check(select._indices[0] == initial, "Restore P1")
	if GameConfig.get_stage_order().size() > 1:
		await key(KEY_E)
		check(select._stage_index == 1, "Next arena")
	await key(KEY_ENTER, 85)
	var battle = router._current_scene
	check(battle._controller.training_mode, "Start training")
	await key(KEY_F1)
	check(battle._debug_overlay.enabled and not battle._training_panel.visible, "Debug view")
	await key(KEY_F1)
	check(not battle._debug_overlay.enabled and battle._training_panel.visible, "Restore training strip")
	await key(KEY_F2)
	check(battle._touch_ui.visible, "Enable touch")
	await key(KEY_F2)
	check(not battle._touch_ui.visible, "Disable touch")
	await key(KEY_F3)
	check(battle._p2_provider.mode == 1, "Guard dummy")
	await key(KEY_F4)
	check(battle._controller.state.fighters[0].energy_points == 3, "Max energy")
	await key(KEY_F6)
	check(not battle._controller.state.stage_mechanics, "Training disable stage mechanics")
	await key(KEY_F5)
	check(not battle._controller.state.stage_mechanics, "Keep stage toggle on restart")
	await key(KEY_F6)
	check(battle._controller.state.stage_mechanics, "Reactivate stage mechanics")
	await key(KEY_ESCAPE)
	check(battle._paused and battle._pause_panel.visible, "Pause")
	await key(KEY_DOWN)
	await key(KEY_ENTER)
	check(battle._move_list.visible and not battle._pause_panel.visible, "Move list")
	await key(KEY_LEFT)
	await key(KEY_ENTER)
	check(battle._move_list._tab == 1, "P2 move list")
	await key(KEY_ESCAPE)
	check(not battle._move_list.visible and battle._pause_panel.visible, "Close move list")
	await key(KEY_ENTER)
	check(not battle._paused, "Resume")
	await key(KEY_ESCAPE)
	for i in 4:
		await key(KEY_DOWN)
	await key(KEY_ENTER, 24)
	if not router._current_scene.has_method("_fight_now"):
		check(false, "Failed to return to select screen")
		get_tree().quit(2)
		return
	await key(KEY_ESCAPE,24)
	check(router._current_scene.has_method("_activate"), "Return to mode select")
	await key(KEY_DOWN)
	await key(KEY_ENTER,24)
	check(GameConfig.mode == "vs_local", "Local multiplayer")
	await key(KEY_ENTER,90)
	battle = router._current_scene
	check(battle._p2_provider is PlayerInputProvider, "Local input")
	var st: BattleState = battle._controller.state
	st.fighters[1].hp = 0
	await frames(180)
	check(st.fighters[0].round_wins == 1 and st.round_number == 2, "Win first round")
	st.fighters[1].hp = 0
	await frames(105)
	check(battle._result_panel.visible and battle._result_first_btn.has_focus(), "Result rematch available")
	await key(KEY_ENTER,4)
	check(not battle._result_panel.visible and battle._controller.state.round_number == 1, "Rematch")
	router.queue_free()
	await frames(20)
	print("UI_FLOW ", count, " checks, ", errors, " errors.")
	get_tree().quit(errors)

func check(ok: bool, info: String) -> void:
	count += 1
	if ok:
		print("PASS ", info)
	else:
		errors += 1
		printerr("FAIL ", info)

func key(code: Key, wait: int = 2) -> void:
	for held in [true,false]:
		var ev := InputEventKey.new()
		ev.pressed = held
		ev.keycode = code
		ev.physical_keycode = code
		Input.parse_input_event(ev)
		await frames(1)
	await frames(wait)

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
	# UI tweens advance on the render clock, which may differ from physics ticks.
	if n >= 20 and is_instance_valid(router):
		for attempt in 120:
			if not router._switching:
				break
			await get_tree().process_frame
