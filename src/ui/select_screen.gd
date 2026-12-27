extends Control
## Both fighters preview their live idle clips in the selected arena. All selections use registry order.

var _router: MainRouter
var _preview: UiTheme.ArenaPreview
var _fighters: Array
var _stages: Array
var _indices: Array[int] = [0, 0]
var _stage_index := 0
var _sides: Array[Dictionary] = [{}, {}]
var _portraits: Array[Texture2D] = [null, null]
var _stage: Dictionary
var _difficulty: Dictionary
var _energy: UiTheme.Choice
var _fight: UiTheme.Choice


func set_router(router: MainRouter) -> void:
	_router = router


func _ready() -> void:
	theme = UiTheme.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_fighters = GameConfig.get_fighter_order()
	_stages = GameConfig.get_stage_order()
	if _fighters.is_empty() or _stages.is_empty():
		push_error("[SelectScreen] No registered fighters or arenas.")
		return
	_indices[0] = maxi(0, _fighters.find(GameConfig.p1_fighter_id))
	_indices[1] = maxi(0, _fighters.find(GameConfig.p2_fighter_id))
	_stage_index = maxi(0, _stages.find(GameConfig.stage_id))

	_preview = UiTheme.ArenaPreview.new()
	_preview.position.y = -58
	add_child(_preview)
	for i in 2:
		_preview.actors[i].position.x = 187.5 if i == 0 else 292.5
		var x := 10 if i == 0 else 365
		var prev := UiTheme.choice(self, Rect2(x, 82, 23, 22), "◀", _switch.bind(i, -1))
		var next := UiTheme.choice(self, Rect2(x + 83, 82, 23, 22), "▶", _switch.bind(i, 1))
		prev.accent = UiTheme.SIDE[i]
		next.accent = UiTheme.SIDE[i]
	if _stages.size() > 1:
		UiTheme.choice(self, Rect2(12, 192, 24, 21), "◀", _switch.bind(2, -1))
		UiTheme.choice(self, Rect2(135, 192, 24, 21), "▶", _switch.bind(2, 1))
	UiTheme.choice(self, Rect2(12, 233, 51, 25), "返回", _back)
	if GameConfig.mode == "vs_bot":
		var idx := 0
		for entry in [["easy", "简单"], ["medium", "中等"], ["hard", "困难"]]:
			var b := UiTheme.choice(self, Rect2(99 + idx * 46, 233, 45, 25), entry[1], _set_difficulty.bind(entry[0]))
			b.accent = UiTheme.CYAN
			_difficulty[entry[0]] = b
			idx += 1
	_energy = UiTheme.choice(self, Rect2(243, 233, 92, 25), "", _toggle_energy)
	_fight = UiTheme.choice(self, Rect2(347, 231, 120, 29), "开始对战   ▶", _fight_now)
	_fight.primary = true
	_fight.label_size = 13
	_refresh()
	_fight.grab_focus()


func _set_difficulty(value: String) -> void:
	GameConfig.bot_difficulty = value
	_changed()


func _toggle_energy() -> void:
	GameConfig.starting_energy_points = 0 if GameConfig.starting_energy_points else 1
	_changed()


func _switch(group: int, amount: int) -> void:
	if group == 2:
		_stage_index = posmod(_stage_index + amount, _stages.size())
	else:
		_indices[group] = posmod(_indices[group] + amount, _fighters.size())
	_changed()


func _changed() -> void:
	if _router:
		_router.play_ui_sfx("ui_move")
	_refresh()


func _refresh() -> void:
	_stage = GameConfig.get_stage_data(_stages[_stage_index])
	_preview.set_stage(_stage)
	for i in 2:
		_sides[i] = GameConfig.get_fighter_data(_fighters[_indices[i]])
		_portraits[i] = load(str(_sides[i]["assets"]["portrait"]))
		_preview.actors[i].select(_sides[i], i == 1 and _indices[0] == _indices[1])
	for key in _difficulty:
		_difficulty[key].fixed_selection = GameConfig.bot_difficulty == key
		_difficulty[key].queue_redraw()
	_energy.text = "开局能量   %d" % GameConfig.starting_energy_points
	_energy.queue_redraw()
	queue_redraw()


func _fight_now() -> void:
	GameConfig.p1_fighter_id = _fighters[_indices[0]]
	GameConfig.p2_fighter_id = _fighters[_indices[1]]
	GameConfig.stage_id = _stages[_stage_index]
	if _router:
		_router.go_to_battle()


func _back() -> void:
	if _router:
		_router.go_to_main_menu()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_back()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_A: _switch(0, -1)
			KEY_D: _switch(0, 1)
			KEY_J: _switch(1, -1)
			KEY_L: _switch(1, 1)
			KEY_Q: _switch(2, -1)
			KEY_E: _switch(2, 1)
			_: return
	elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START:
		_fight_now()
	else:
		return
	get_viewport().set_input_as_handled()


func _draw() -> void:
	if _stage.is_empty():
		return
	var mode := "人机对战" if GameConfig.mode == "vs_bot" else ("训练模式" if GameConfig.mode == "training" else "本地双人")
	draw_rect(Rect2(0, 0, 480, 25), UiTheme.INK)
	UiTheme.slash(self, Rect2(-8, 0, 98, 25), UiTheme.ORANGE, 8)
	UiTheme.stamp(self, mode, Rect2(14, 0, 72, 25), 12, UiTheme.INK, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.heavy())
	UiTheme.stamp(self, "选择角色", Rect2(108, 0, 72, 25), 11, UiTheme.PAPER, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.heavy())
	UiTheme.stamp(self, "A / D   选己方       J / L   选对手       Q / E   选场地", Rect2(187, 0, 278, 25), 9, UiTheme.DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	UiTheme.stamp(self, "VS", Rect2(210, 38, 60, 36), 28, UiTheme.PAPER, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.headline(), 3)
	for i in 2:
		_draw_side(i)
	draw_rect(Rect2(0, 184, 480, 86), UiTheme.INK)
	draw_rect(Rect2(0, 184, 480, 2), UiTheme.ORANGE)
	draw_rect(Rect2(0, 220, 480, 1), Color("#33455c"))
	UiTheme.stamp(self, _stage["name"], Rect2(38, 190, 94, 24), 13, UiTheme.PAPER, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.heavy())
	UiTheme.slash(self, Rect2(169, 193, 2, 18), UiTheme.ORANGE)
	UiTheme.stamp(self, _stage["description"], Rect2(185, 188, 280, 28), 10, UiTheme.PAPER)
	if GameConfig.mode == "vs_bot":
		UiTheme.stamp(self, "难度", Rect2(69, 233, 26, 25), 9, UiTheme.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	elif GameConfig.mode == "training":
		UiTheme.stamp(self, "F3   切换木桩      F6   场地机制", Rect2(73, 233, 165, 25), 9, UiTheme.DIM)
	else:
		UiTheme.stamp(self, "1P   主键盘        2P   小键盘", Rect2(73, 233, 165, 25), 9, UiTheme.DIM)


func _draw_side(i: int) -> void:
	var data: Dictionary = _sides[i]
	var col: Color = UiTheme.SIDE[i]
	var x := 10 if i == 0 else 365
	var tag := "1P" if i == 0 else ("CPU" if GameConfig.mode == "vs_bot" else ("木桩" if GameConfig.mode == "training" else "2P"))
	if i == 1:
		draw_set_transform(Vector2(480, 0), 0, Vector2(-1, 1))
	UiTheme.slash(self, Rect2(-32, 25, 152, 159), UiTheme.INK, 22)
	UiTheme.slash(self, Rect2(-16, 25, 147, 80), col.darkened(0.63), 11)
	for n in 9:
		UiTheme.slash(self, Rect2(14 * n - 30, 25, 5, 78), col.darkened(0.47), 40)
	var tex := _portraits[i]
	var crop_height := 79.0 / 142 * tex.get_width() / tex.get_height()
	draw_polygon(PackedVector2Array([Vector2(0,25), Vector2(142,25), Vector2(131,104), Vector2(0,104)]),
		PackedColorArray([Color.WHITE]), PackedVector2Array([Vector2.ZERO, Vector2.RIGHT,
		Vector2(131.0 / 142, crop_height), Vector2(0, crop_height)]), tex)
	UiTheme.slash(self, Rect2(-22, 81, 151, 24), Color("#091323cb"), 4)
	UiTheme.slash(self, Rect2(120, 25, 2, 159), col, 22)
	UiTheme.slash(self, Rect2(-5, 28, 39, 15), col)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	UiTheme.stamp(self, tag, Rect2(4 if i == 0 else 445, 28, 31, 15), 9, UiTheme.INK, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.heavy())
	UiTheme.stamp(self, data["name"], Rect2(x + 23, 79, 60, 26), 17, UiTheme.PAPER, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.heavy())
	UiTheme.stamp(self, data.get("role", data["worldview_label"]), Rect2(x + 1, 105, 104, 14), 9, UiTheme.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	var stats: Dictionary = data["stats"]
	for j in 2:
		var val := int(stats.get("power_rating" if j == 0 else "speed_rating", 3))
		var left := x + j * 54
		UiTheme.stamp(self, "力" if j == 0 else "速", Rect2(left, 119, 10, 11), 8, UiTheme.DIM)
		for n in 5:
			UiTheme.slash(self, Rect2(left + 11 + n * 8, 122, 6, 5), col if n < val else Color("#3a5066"), 2)
	UiTheme.stamp(self, "被动  " + str(data["passive_name"]), Rect2(x, 130, 107, 14), 9, col, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.heavy())
	draw_multiline_string(UiTheme.get_font(), Vector2(x, 153), data["passive_desc"], HORIZONTAL_ALIGNMENT_LEFT, 107, 8, 3, UiTheme.PAPER)
