extends Control
## Dynamic Character, Stage & Bot Difficulty Select screen.
## Populated 100% from content/manifest.json (zero hardcoded IDs).

var _router: MainRouter = null
var _p1_index: int = 0
var _p2_index: int = 1
var _stage_index: int = 0
var _fighters: Array = []
var _stages: Array = []
var _p1_card: Dictionary = {}
var _p2_card: Dictionary = {}
var _stage_thumb: TextureRect
var _stage_name_lbl: Label
var _stage_desc_lbl: Label
var _diff_buttons: Dictionary = {}
var _energy_toggle_btn: Button


func set_router(r: MainRouter) -> void:
	_router = r


func _ready() -> void:
	theme = UiTheme.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)

	_fighters = GameConfig.get_fighter_order()
	_stages = GameConfig.get_stage_order()
	if _fighters.is_empty() or _stages.is_empty():
		var err := Label.new()
		err.text = "内容包为空，无法进入选人界面。"
		add_child(err)
		return

	_p1_index = maxi(0, _fighters.find(GameConfig.p1_fighter_id))
	_p2_index = maxi(0, _fighters.find(GameConfig.p2_fighter_id))
	_stage_index = maxi(0, _stages.find(GameConfig.stage_id))

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.06, 0.05, 0.13, 1.0)
	add_child(bg)

	# Header
	var header := Label.new()
	var mode_suffix := " · 单机对战 AI" if GameConfig.mode == "vs_bot" else (" · 练习模式" if GameConfig.mode == "training" else " · 本地双人对战")
	header.text = "选择角色与竞技场" + mode_suffix
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.position = Vector2(0, 6)
	header.size = Vector2(480, 18)
	header.add_theme_font_size_override("font_size", 12)
	header.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	add_child(header)

	# P1 & P2 Cards
	_p1_card = _build_fighter_card(Vector2(14, 28), "P1", Color(0.31, 0.95, 0.82), func(delta: int) -> void:
		_p1_index = posmod(_p1_index + delta, _fighters.size())
		_play_move()
		_refresh_all()
	)
	var p2_title := "AI BOT" if GameConfig.mode == "vs_bot" else ("木桩 DUMMY" if GameConfig.mode == "training" else "P2")
	_p2_card = _build_fighter_card(Vector2(262, 28), p2_title, Color(1.0, 0.56, 0.22), func(delta: int) -> void:
		_p2_index = posmod(_p2_index + delta, _fighters.size())
		_play_move()
		_refresh_all()
	)

	var vs_lbl := Label.new()
	vs_lbl.text = "VS"
	vs_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vs_lbl.position = Vector2(220, 86)
	vs_lbl.size = Vector2(40, 24)
	vs_lbl.add_theme_font_size_override("font_size", 18)
	vs_lbl.add_theme_color_override("font_color", Color(1.0, 0.35, 0.65))
	add_child(vs_lbl)

	# Stage selector strip
	var stage_panel := PanelContainer.new()
	stage_panel.position = Vector2(14, 174)
	stage_panel.size = Vector2(452, 54)
	stage_panel.add_theme_stylebox_override("panel", UiTheme.make_panel_style(Color(0.10, 0.08, 0.20, 0.95), Color(0.45, 0.38, 0.72), 1, 3))
	add_child(stage_panel)

	var shb := HBoxContainer.new()
	shb.add_theme_constant_override("separation", 8)
	stage_panel.add_child(shb)

	_stage_thumb = TextureRect.new()
	_stage_thumb.custom_minimum_size = Vector2(78, 44)
	_stage_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_stage_thumb.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	shb.add_child(_stage_thumb)

	var st_info := VBoxContainer.new()
	st_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shb.add_child(st_info)

	_stage_name_lbl = Label.new()
	_stage_name_lbl.add_theme_color_override("font_color", Color(0.76, 0.70, 1.0))
	st_info.add_child(_stage_name_lbl)

	_stage_desc_lbl = Label.new()
	_stage_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stage_desc_lbl.add_theme_font_size_override("font_size", 8)
	_stage_desc_lbl.add_theme_color_override("font_color", Color(0.84, 0.84, 0.94))
	st_info.add_child(_stage_desc_lbl)

	if _stages.size() > 1:
		var prev_s := Button.new()
		prev_s.text = "<"
		prev_s.custom_minimum_size = Vector2(22, 22)
		prev_s.pressed.connect(func() -> void:
			_stage_index = posmod(_stage_index - 1, _stages.size())
			_refresh_all()
		)
		shb.add_child(prev_s)
		var next_s := Button.new()
		next_s.text = ">"
		next_s.custom_minimum_size = Vector2(22, 22)
		next_s.pressed.connect(func() -> void:
			_stage_index = posmod(_stage_index + 1, _stages.size())
			_refresh_all()
		)
		shb.add_child(next_s)

	# Bottom bar: Difficulty selector (if vs_bot) + Back + Fight!
	var bot_bar := HBoxContainer.new()
	bot_bar.position = Vector2(14, 236)
	bot_bar.size = Vector2(452, 26)
	bot_bar.add_theme_constant_override("separation", 6)
	add_child(bot_bar)

	var back_btn := Button.new()
	back_btn.text = "返回"
	back_btn.custom_minimum_size = Vector2(56, 24)
	back_btn.pressed.connect(func() -> void:
		if _router != null:
			_router.go_to_main_menu()
	)
	bot_bar.add_child(back_btn)

	if GameConfig.mode == "vs_bot":
		var dlbl := Label.new()
		dlbl.text = "AI难度:"
		dlbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		bot_bar.add_child(dlbl)
		for entry in [["easy", "简单"], ["medium", "中等"], ["hard", "困难"]]:
			var diff_key: String = entry[0]
			var diff_txt: String = entry[1]
			var db := Button.new()
			db.text = diff_txt
			db.custom_minimum_size = Vector2(48, 24)
			db.pressed.connect(func() -> void:
				GameConfig.bot_difficulty = diff_key
				_play_move()
				_refresh_all()
			)
			bot_bar.add_child(db)
			_diff_buttons[diff_key] = db
	else:
		var sp := Control.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bot_bar.add_child(sp)

	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bot_bar.add_child(fill)

	_energy_toggle_btn = Button.new()
	_energy_toggle_btn.custom_minimum_size = Vector2(78, 24)
	_energy_toggle_btn.pressed.connect(func() -> void:
		GameConfig.starting_energy_points = 0 if GameConfig.starting_energy_points > 0 else 1
		_play_move()
		_refresh_all()
	)
	bot_bar.add_child(_energy_toggle_btn)

	var fight_btn := Button.new()
	fight_btn.text = "开始对战!"
	fight_btn.custom_minimum_size = Vector2(102, 24)
	fight_btn.add_theme_stylebox_override("normal", UiTheme.make_panel_style(Color(0.68, 0.16, 0.36, 0.96), Color(1.0, 0.78, 0.38), 1, 3))
	fight_btn.pressed.connect(func() -> void:
		GameConfig.p1_fighter_id = str(_fighters[_p1_index])
		GameConfig.p2_fighter_id = str(_fighters[_p2_index])
		GameConfig.stage_id = str(_stages[_stage_index])
		if _router != null:
			_router.go_to_battle()
	)
	bot_bar.add_child(fight_btn)

	_refresh_all()
	fight_btn.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		if _router != null:
			_router.go_to_main_menu()


func _build_fighter_card(pos: Vector2, tag: String, accent: Color, on_switch: Callable) -> Dictionary:
	var panel := PanelContainer.new()
	panel.position = pos
	panel.size = Vector2(204, 140)
	panel.add_theme_stylebox_override("panel", UiTheme.make_panel_style(Color(0.09, 0.08, 0.19, 0.96), accent, 1, 3))
	add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	panel.add_child(vb)

	var top := HBoxContainer.new()
	vb.add_child(top)
	var tag_lbl := Label.new()
	tag_lbl.text = tag
	tag_lbl.add_theme_color_override("font_color", accent)
	top.add_child(tag_lbl)

	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(fill)

	var prev_b := Button.new()
	prev_b.text = "<"
	prev_b.custom_minimum_size = Vector2(20, 18)
	prev_b.pressed.connect(func() -> void: on_switch.call(-1))
	top.add_child(prev_b)

	var next_b := Button.new()
	next_b.text = ">"
	next_b.custom_minimum_size = Vector2(20, 18)
	next_b.pressed.connect(func() -> void: on_switch.call(1))
	top.add_child(next_b)

	var mid := HBoxContainer.new()
	mid.add_theme_constant_override("separation", 8)
	vb.add_child(mid)

	var portrait := TextureRect.new()
	portrait.custom_minimum_size = Vector2(68, 68)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mid.add_child(portrait)

	var stats_box := VBoxContainer.new()
	stats_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_box.add_theme_constant_override("separation", 2)
	mid.add_child(stats_box)

	var name_lbl := Label.new()
	name_lbl.add_theme_font_size_override("font_size", 11)
	stats_box.add_child(name_lbl)

	var world_lbl := Label.new()
	world_lbl.add_theme_font_size_override("font_size", 8)
	stats_box.add_child(world_lbl)

	var stat_lbl := Label.new()
	stat_lbl.add_theme_font_size_override("font_size", 8)
	stat_lbl.add_theme_color_override("font_color", Color(0.92, 0.90, 0.80))
	stats_box.add_child(stat_lbl)

	var passive_lbl := Label.new()
	passive_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	passive_lbl.add_theme_font_size_override("font_size", 8)
	passive_lbl.add_theme_color_override("font_color", Color(0.80, 0.86, 0.96))
	vb.add_child(passive_lbl)

	return {
		"portrait": portrait,
		"name": name_lbl,
		"world": world_lbl,
		"stats": stat_lbl,
		"passive": passive_lbl,
	}


func _refresh_all() -> void:
	_apply_fighter_card(_p1_card, str(_fighters[_p1_index]))
	_apply_fighter_card(_p2_card, str(_fighters[_p2_index]))

	var sd := GameConfig.get_stage_data(str(_stages[_stage_index]))
	_stage_thumb.texture = load(str(sd["assets"]["thumbnail"]))
	_stage_name_lbl.text = "%s · [%s]" % [str(sd["name"]), str(sd["worldview_label"])]
	_stage_desc_lbl.text = str(sd["description"])

	for key in _diff_buttons.keys():
		var b: Button = _diff_buttons[key]
		var active: bool = (GameConfig.bot_difficulty == key)
		var border := Color(1.0, 0.82, 0.35) if active else Color(0.35, 0.32, 0.56)
		var bg := Color(0.28, 0.22, 0.48, 0.98) if active else Color(0.11, 0.09, 0.22, 0.90)
		b.add_theme_stylebox_override("normal", UiTheme.make_panel_style(bg, border, 1, 2))
	if _energy_toggle_btn != null:
		_energy_toggle_btn.text = "开局能量: %d点" % GameConfig.starting_energy_points


func _apply_fighter_card(card: Dictionary, fighter_id: String) -> void:
	var fd := GameConfig.get_fighter_data(fighter_id)
	var col := Color.html(str(fd["color_primary"]))
	(card["portrait"] as TextureRect).texture = load(str(fd["assets"]["portrait"]))
	(card["name"] as Label).text = str(fd["name"])
	var w_lbl := card["world"] as Label
	w_lbl.text = "[%s]" % str(fd["worldview_label"])
	w_lbl.add_theme_color_override("font_color", col)
	var st: Dictionary = fd["stats"]
	var pwr := int(st.get("power_rating", 3))
	var spd := int(st.get("speed_rating", 3))
	(card["stats"] as Label).text = "HP %d\n力量 %s\n速度 %s" % [int(st["max_hp"]), "★".repeat(pwr), "★".repeat(spd)]
	(card["passive"] as Label).text = "被动·%s：%s" % [str(fd["passive_name"]), str(fd["passive_desc"])]


func _play_move() -> void:
	if _router != null:
		_router.play_ui_sfx("ui_move")
