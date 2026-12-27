extends Node2D
## BattleScene orchestrator: connects fixed 60Hz BattleController with
## Player/Bot/TrainingDummy InputProviders, BattleView, AudioManager, BattleHud,
## TouchControls, MoveListPanel, HitboxOverlay (F1), and Pause/Rematch menu (Esc).

var _router: MainRouter = null
var _controller: BattleController
var _p1_provider: PlayerInputProvider
var _p2_provider: InputProvider
var _battle_view: BattleView
var _audio: AudioManager
var _hud: BattleHud
var _touch_ui: TouchControls
var _move_list: MoveListPanel
var _debug_overlay: HitboxOverlay
var _pause_panel: PanelContainer
var _pause_first_btn: Button
var _result_panel: PanelContainer
var _result_first_btn: Button
var _result_title: Label
var _training_panel: PanelContainer
var _training_lbl: Label
var _input_history: Array[String] = []
var _last_hist_str: String = ""
var _paused: bool = false
var _training_mechanics := true
var _shade: ColorRect
var _match_seed: int = 0
var _p1_data: Dictionary = {}
var _p2_data: Dictionary = {}
var _stage_data: Dictionary = {}


func set_router(r: MainRouter) -> void:
	_router = r


func _ready() -> void:
	if not GameConfig.content_loaded:
		push_error("[BattleScene] Content not loaded; aborting battle setup.")
		return

	var canvas := UiTheme.add_pixel_world(self)
	_battle_view = BattleView.new()
	canvas.add_child(_battle_view)

	_debug_overlay = HitboxOverlay.new()
	_debug_overlay.z_index = 18
	_battle_view.add_child(_debug_overlay)

	_audio = AudioManager.new()
	add_child(_audio)

	var ui_layer := CanvasLayer.new()
	add_child(ui_layer)

	_hud = BattleHud.new()
	ui_layer.add_child(_hud)

	_touch_ui = TouchControls.new()
	ui_layer.add_child(_touch_ui)

	_build_training_strip(ui_layer)
	_shade = ColorRect.new()
	_shade.size = Vector2(480, 270)
	_shade.color = Color("#040a1a99")
	ui_layer.add_child(_shade)
	_build_pause_panel(ui_layer)
	_build_result_panel(ui_layer)

	_move_list = MoveListPanel.new()
	_move_list.on_close = func() -> void:
		if _paused and _pause_first_btn != null:
			_pause_panel.show()
			_pause_first_btn.grab_focus()
	ui_layer.add_child(_move_list)

	_start_match()


func _start_match() -> void:
	_paused = false
	_shade.hide()
	_pause_panel.visible = false
	_result_panel.visible = false
	if _move_list != null:
		_move_list.visible = false
	_input_history.clear()
	_last_hist_str = ""

	_p1_data = GameConfig.get_fighter_data(GameConfig.p1_fighter_id)
	_p2_data = GameConfig.get_fighter_data(GameConfig.p2_fighter_id)
	_stage_data = GameConfig.get_stage_data(GameConfig.stage_id)
	var fx_profile := GameConfig.get_fx_profile()
	_match_seed = GameConfig.next_match_seed()

	var rules := GameConfig.get_match_rules()
	rules["training_mode"] = (GameConfig.mode == "training")
	rules["stage_mechanics"] = (GameConfig.mode != "training" or _training_mechanics)

	_controller = BattleController.new()
	var init_events := _controller.setup(_p1_data, _p2_data, _stage_data, _match_seed, fx_profile, rules)

	_p1_provider = PlayerInputProvider.new(0, GameConfig.mode in ["vs_bot", "training"])
	if GameConfig.mode == "vs_bot":
		var bot := BotAI.new(GameConfig.bot_difficulty, _p2_data, _match_seed + 99)
		bot.set_fighter_data_context(_controller.fighter_data)
		_p2_provider = bot
	elif GameConfig.mode == "training":
		_p2_provider = TrainingDummyProvider.new()
	else:
		_p2_provider = PlayerInputProvider.new(1, false)

	_training_panel.visible = (GameConfig.mode == "training" and not _debug_overlay.enabled)
	if _move_list != null:
		_move_list.populate(_p1_data, _p2_data)

	_battle_view.setup(_p1_data, _p2_data, _stage_data, fx_profile)
	_audio.setup_global(fx_profile)
	_audio.setup_match(_p1_data, _p2_data, _stage_data)
	_hud.setup(_p1_data, _p2_data)
	_battle_view.process_events(init_events)
	_audio.process_events(init_events)
	_hud.process_events(init_events)


func _unhandled_input(event: InputEvent) -> void:
	var is_pause: bool = event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START)
	if is_pause and not _result_panel.visible:
		if _move_list.visible:
			_move_list.hide()
			_pause_panel.show()
			_pause_first_btn.grab_focus()
		else:
			_set_pause(not _paused)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F1:
			_debug_overlay.enabled = not _debug_overlay.enabled
			_debug_overlay.queue_redraw()
			_training_panel.visible = GameConfig.mode == "training" and not _debug_overlay.enabled
		elif event.physical_keycode == KEY_F2:
			GameConfig.touch_ui_enabled = not GameConfig.touch_ui_enabled
			_touch_ui.visible = GameConfig.touch_ui_enabled
		elif event.physical_keycode == KEY_F3 and GameConfig.mode == "training" and _p2_provider is TrainingDummyProvider:
			(_p2_provider as TrainingDummyProvider).cycle_mode()
		elif event.physical_keycode == KEY_F4 and GameConfig.mode == "training" and _controller != null:
			var p1 := _controller.state.fighters[0]
			p1.energy_points = p1.max_energy_points
			p1.energy_charge = 0
		elif event.physical_keycode == KEY_F5 and GameConfig.mode == "training":
			_start_match()
		elif event.physical_keycode == KEY_F6 and GameConfig.mode == "training":
			_training_mechanics = not _training_mechanics
			_start_match()


func _set_pause(value: bool) -> void:
	_paused = value
	_shade.visible = _paused
	_pause_panel.visible = _paused
	if _paused:
		_pause_first_btn.grab_focus()


func _physics_process(delta: float) -> void:
	if _controller == null or _paused:
		return

	_p1_provider.set_touch_override(_touch_ui.sample_frame())
	var p1_in := _p1_provider.sample_input(_controller.state, 0)
	var p2_in := _p2_provider.sample_input(_controller.state, 1)

	var events := _controller.step(p1_in, p2_in)
	_battle_view.process_events(events)
	_audio.process_events(events)
	_hud.process_events(events)

	_battle_view.sync_from_state(_controller.state, delta)
	_hud.sync_from_state(_controller.state, delta)
	_touch_ui.set_energy_points(_controller.state.fighters[0].energy_points)

	if GameConfig.mode == "training" and _training_panel.visible:
		var inp_s := p1_in.to_debug_string()
		if inp_s != "-" and inp_s != _last_hist_str:
			_input_history.push_front(inp_s)
			if _input_history.size() > 6:
				_input_history.pop_back()
		_last_hist_str = inp_s
		var p1 := _controller.state.fighters[0]
		var dummy_lbl := (_p2_provider as TrainingDummyProvider).get_mode_label() if _p2_provider is TrainingDummyProvider else "-"
		var mv_info := "待机"
		if not p1.active_move_id.is_empty():
			mv_info = "%s  %df" % [_p1_data["moves"][p1.active_move_id]["display_name"], p1.move_frame]
		_training_lbl.text = "F3  %s      F4  满能      F5  重开      F6  场地%s\n%s     %s" % [dummy_lbl, "开" if _training_mechanics else "关", mv_info, " › ".join(_input_history)]

	var bot_info := "2P LOCAL"
	if _p2_provider is BotAI:
		var bot := _p2_provider as BotAI
		bot_info = "BOT(%s):%s" % [bot.difficulty.to_upper(), bot.debug_intent]
	elif _p2_provider is TrainingDummyProvider:
		bot_info = "DUMMY:%s" % (_p2_provider as TrainingDummyProvider).get_mode_label()
	_debug_overlay.set_data(_controller.state, _controller.fighter_data, _match_seed, bot_info)

	if _controller.state.phase == BattleState.MatchPhase.MATCH_OVER and not _result_panel.visible:
		_shade.show()
		var winner := _controller.state.match_winner
		if winner == 0:
			_result_title.text = "P1 %s 获胜!" % str(_p1_data["name"])
		elif winner == 1:
			_result_title.text = "%s %s 获胜!" % ["AI" if GameConfig.mode == "vs_bot" else "P2", str(_p2_data["name"])]
		else:
			_result_title.text = "平局 DRAW"
		_result_panel.visible = true
		if _result_first_btn != null:
			_result_first_btn.grab_focus()


func _build_training_strip(layer: CanvasLayer) -> void:
	_training_panel = PanelContainer.new()
	_training_panel.visible = false
	_training_panel.theme = UiTheme.get_theme()
	_training_panel.position = Vector2(133, 41)
	_training_panel.size = Vector2(214, 32)
	_training_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_training_panel.add_theme_stylebox_override("panel", UiTheme.make_panel_style(Color("#091323d8"), UiTheme.CYAN, 0))
	layer.add_child(_training_panel)

	_training_lbl = Label.new()
	_training_lbl.clip_text = true
	_training_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_training_lbl.add_theme_font_size_override("font_size", 8)
	_training_lbl.add_theme_color_override("font_color", Color(0.88, 0.96, 1.0))
	_training_panel.add_child(_training_lbl)


func _build_pause_panel(layer: CanvasLayer) -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.visible = false
	_pause_panel.theme = UiTheme.get_theme()
	_pause_panel.position = Vector2(150, 40)
	_pause_panel.size = Vector2(180, 190)
	_pause_panel.add_theme_stylebox_override("panel", UiTheme.make_panel_style(UiTheme.INK, UiTheme.ORANGE))
	layer.add_child(_pause_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	_pause_panel.add_child(vb)

	var t := Label.new()
	t.text = "已暂停   /   PAUSE"
	t.add_theme_font_size_override("font_size", 13)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", Color(1.0, 0.85, 0.42))
	vb.add_child(t)

	_pause_first_btn = _add_menu_btn(vb, "继续对战", func() -> void:
		_set_pause(false)
	)
	_add_menu_btn(vb, "查看出招表", func() -> void:
		if _move_list != null:
			_pause_panel.hide()
			_move_list.populate(_p1_data, _p2_data)
			_move_list.visible = true
	)
	_add_menu_btn(vb, "重新开局", func() -> void: _start_match())
	_add_menu_btn(vb, "切换触控   F2", func() -> void:
		GameConfig.touch_ui_enabled = not GameConfig.touch_ui_enabled
		_touch_ui.visible = GameConfig.touch_ui_enabled
	)
	_add_menu_btn(vb, "返回选人", func() -> void:
		if _router != null:
			_router.go_to_select(GameConfig.mode)
	)
	_add_menu_btn(vb, "返回主菜单", func() -> void:
		if _router != null:
			_router.go_to_main_menu()
	)


func _build_result_panel(layer: CanvasLayer) -> void:
	_result_panel = PanelContainer.new()
	_result_panel.visible = false
	_result_panel.theme = UiTheme.get_theme()
	_result_panel.position = Vector2(130, 74)
	_result_panel.size = Vector2(220, 122)
	_result_panel.add_theme_stylebox_override("panel", UiTheme.make_panel_style(UiTheme.INK, UiTheme.YELLOW))
	layer.add_child(_result_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_result_panel.add_child(vb)

	_result_title = Label.new()
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title.add_theme_font_size_override("font_size", 14)
	_result_title.add_theme_color_override("font_color", Color(1.0, 0.90, 0.45))
	vb.add_child(_result_title)

	_result_first_btn = _add_menu_btn(vb, "再来一局", func() -> void: _start_match())
	_add_menu_btn(vb, "重新选人 / 难度", func() -> void:
		if _router != null:
			_router.go_to_select(GameConfig.mode)
	)
	_add_menu_btn(vb, "返回主菜单", func() -> void:
		if _router != null:
			_router.go_to_main_menu()
	)


func _add_menu_btn(parent: Node, label_text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label_text
	b.custom_minimum_size = Vector2(0, 22)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
