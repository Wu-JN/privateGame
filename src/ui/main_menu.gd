extends Control
## Main Menu screen: title showcase over live Rift Shrine background.

var _router: MainRouter = null
var _controls_panel: PanelContainer = null


func set_router(r: MainRouter) -> void:
	_router = r


func _ready() -> void:
	theme = UiTheme.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)

	# Background using registered first stage art if available
	var stages: Array = GameConfig.get_stage_order()
	if not stages.is_empty():
		var sd := GameConfig.get_stage_data(str(stages[0]))
		var bg_far := TextureRect.new()
		bg_far.texture = load(str(sd["assets"]["bg_far"]))
		bg_far.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg_far.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_far.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_far.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(bg_far)

		var bg_mid := TextureRect.new()
		bg_mid.texture = load(str(sd["assets"]["bg_mid"]))
		bg_mid.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg_mid.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_mid.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_mid.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		bg_mid.modulate = Color(1, 1, 1, 0.8)
		add_child(bg_mid)

	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.04, 0.03, 0.10, 0.45)
	add_child(shade)

	# Content error banner if manifest failed validation (fail loudly!)
	if not GameConfig.content_loaded:
		var err_lbl := Label.new()
		err_lbl.text = "内容包校验失败: %d 个错误（请查看控制台）" % GameConfig.load_errors.size()
		err_lbl.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35))
		err_lbl.position = Vector2(12, 10)
		add_child(err_lbl)

	# Center title & menu buttons
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 6)
	center.add_child(vbox)

	var sub_tag := Label.new()
	sub_tag.text = "CROSS-UNIVERSE 2D PIXEL FIGHTER"
	sub_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_tag.add_theme_font_size_override("font_size", 8)
	sub_tag.add_theme_color_override("font_color", Color(0.31, 0.95, 0.82))
	UiTheme.apply_text_outline(sub_tag, 1)
	vbox.add_child(sub_tag)

	var title := Label.new()
	title.text = "RIFT CLASH · 裂隙格斗"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(1.0, 0.97, 0.90))
	title.add_theme_color_override("font_shadow_color", Color(0.45, 0.20, 0.78, 0.95))
	title.add_theme_constant_override("shadow_offset_x", 2)
	title.add_theme_constant_override("shadow_offset_y", 2)
	vbox.add_child(title)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	vbox.add_child(spacer)

	var btn_bot := _make_btn("1P 对战 AI（简单 / 中等 / 困难）")
	btn_bot.pressed.connect(func() -> void:
		if _router != null:
			_router.go_to_select("vs_bot")
	)
	vbox.add_child(btn_bot)

	var btn_local := _make_btn("2P 本地双人对战")
	btn_local.pressed.connect(func() -> void:
		if _router != null:
			_router.go_to_select("vs_local")
	)
	vbox.add_child(btn_local)

	var btn_train := _make_btn("练习模式（木桩 / 帧数 / 出招表）")
	btn_train.pressed.connect(func() -> void:
		if _router != null:
			_router.go_to_select("training")
	)
	vbox.add_child(btn_train)

	var btn_ctrl := _make_btn("操作说明")
	btn_ctrl.pressed.connect(func() -> void:
		if _router != null:
			_router.play_ui_sfx("ui_confirm")
		_controls_panel.visible = not _controls_panel.visible
	)
	vbox.add_child(btn_ctrl)

	var btn_quit := _make_btn("退出游戏")
	btn_quit.pressed.connect(func() -> void:
		get_tree().quit()
	)
	vbox.add_child(btn_quit)

	var footer := Label.new()
	footer.text = "Godot 4.8 | 60Hz Deterministic Core | F1 判定框 | F2 触控预览"
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.position = Vector2(0, 250)
	footer.size = Vector2(480, 16)
	footer.add_theme_font_size_override("font_size", 8)
	footer.add_theme_color_override("font_color", Color(0.75, 0.72, 0.90, 0.85))
	UiTheme.apply_text_outline(footer, 1)
	add_child(footer)

	_build_controls_modal()
	btn_bot.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		if _controls_panel != null and _controls_panel.visible:
			_controls_panel.visible = false
			if _router != null:
				_router.play_ui_sfx("ui_back")


func _make_btn(label_text: String) -> Button:
	var b := Button.new()
	b.text = label_text
	b.custom_minimum_size = Vector2(210, 24)
	b.mouse_entered.connect(func() -> void:
		if _router != null:
			_router.play_ui_sfx("ui_move")
	)
	return b


func _build_controls_modal() -> void:
	_controls_panel = PanelContainer.new()
	_controls_panel.visible = false
	_controls_panel.add_theme_stylebox_override("panel", UiTheme.make_panel_style(Color(0.07, 0.06, 0.16, 0.96), Color(0.31, 0.95, 0.82), 1, 3))
	_controls_panel.position = Vector2(60, 42)
	_controls_panel.size = Vector2(360, 186)
	add_child(_controls_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	_controls_panel.add_child(vb)

	var hdr := Label.new()
	hdr.text = "操作说明（所有输入源走统一虚拟指令接口）"
	hdr.add_theme_color_override("font_color", Color(1.0, 0.82, 0.42))
	vb.add_child(hdr)

	var lines := [
		"P1 方向/跳: A/D/S (1P支持方向键) | W/Space 独立跳跃",
		"P1 基础: J 轻(L) | K 重(H) | L 独立防御(全防，破防技可破)",
		"P1 技能: U=S1(1点) | I=S2(2点) | O=S3(3点) | Shift 冲刺",
		"派生: L连按2~3段 / →+L / ↓+L / H / →+H / ↓+H / 空+L·H",
		"后拉(←)保留高低段防御 | 能量珠上限3点(回合间保留)",
		"P2 本地: ←/→/↓ ↑跳 | 小键盘1L 2H 3防 4S1 5S2 6S3 0冲",
		"快捷键: F1 判定框调试 | F2 触控UI预览 | Esc 暂停菜单",
	]
	for ln in lines:
		var l := Label.new()
		l.text = ln
		l.add_theme_font_size_override("font_size", 9)
		vb.add_child(l)

	var close_btn := Button.new()
	close_btn.text = "关闭"
	close_btn.custom_minimum_size = Vector2(80, 22)
	close_btn.pressed.connect(func() -> void:
		_controls_panel.visible = false
	)
	vb.add_child(close_btn)
