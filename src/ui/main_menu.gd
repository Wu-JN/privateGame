extends Control
## Live title screen. Methods and controls stay independent of fighter and stage IDs.

const ENTRIES := [
	["人机对战", "ARCADE", "vs_bot"],
	["本地双人", "VERSUS", "vs_local"],
	["训练模式", "TRAINING", "training"],
	["操作指南", "CONTROLS", "guide"],
	["退出游戏", "EXIT", "exit"],
]

var _router: MainRouter
var _buttons: Array[UiTheme.Choice] = []
var _guide: _Guide
var _stage_name := ""
var _preview: UiTheme.ArenaPreview


func set_router(router: MainRouter) -> void:
	_router = router


func _ready() -> void:
	theme = UiTheme.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if not GameConfig.content_loaded:
		UiTheme.choice(self, Rect2(22, 195, 100, 23), "退出游戏", get_tree().quit).grab_focus()
		return
	var stage := GameConfig.get_stage_data(GameConfig.stage_id)
	_stage_name = stage["name"]
	_preview = UiTheme.ArenaPreview.new()
	add_child(_preview)
	_preview.set_stage(stage)
	var ids := GameConfig.get_fighter_order()
	for i in 2:
		var actor := _preview.actors[i]
		actor.position.x = 258.0 if i == 0 else 394.5
		actor.select(GameConfig.get_fighter_data(ids[i % ids.size()]), i == 1 and ids.size() == 1)
		# The shadow retains saturated rim highlights against the moving skyline.
		actor.modulate = Color("#556980")
	for i in ENTRIES.size():
		var button := UiTheme.choice(self, Rect2(35 - 4 * i, 110 + i * 26, 158, 23), ENTRIES[i][0], _activate.bind(ENTRIES[i][2]))
		button.menu_index = i + 1
		button.sublabel = ENTRIES[i][1]
		button.focus_entered.connect(_move)
		_buttons.append(button)
	_buttons[0].focus_neighbor_top = _buttons.back().get_path()
	_buttons.back().focus_neighbor_bottom = _buttons[0].get_path()
	_buttons[0].grab_focus()
	_guide = _Guide.new()
	add_child(_guide)
	_guide.hide()


func _move() -> void:
	if _router != null and _guide != null:
		_router.play_ui_sfx("ui_move")


func _activate(action: String) -> void:
	match action:
		"exit":
			get_tree().quit()
		"guide":
			for button in _buttons:
				button.focus_mode = FOCUS_NONE
			_guide.show()
			_guide.close_button.grab_focus()
			if _router:
				_router.play_ui_sfx("ui_confirm")
		_:
			if _router:
				_router.go_to_select(action)


func _close_guide() -> void:
	_guide.hide()
	for button in _buttons:
		button.focus_mode = FOCUS_ALL
	_buttons[3].grab_focus()
	if _router:
		_router.play_ui_sfx("ui_back")


func _unhandled_input(event: InputEvent) -> void:
	if _guide and _guide.visible and event.is_action_pressed("ui_cancel"):
		_close_guide()
		get_viewport().set_input_as_handled()


func _draw() -> void:
	if not GameConfig.content_loaded:
		draw_rect(Rect2(0, 0, 480, 270), UiTheme.INK)
		UiTheme.stamp(self, "内容包加载失败", Rect2(22, 54, 430, 32), 22, UiTheme.ORANGE)
		UiTheme.stamp(self, "发现 %d 个错误，请查看 Godot 控制台。" % GameConfig.load_errors.size(), Rect2(22, 110, 430, 16), 11)
		return
	# The title block's steep right edge repeats the angle of the narrow menu cursor.
	UiTheme.slash(self, Rect2(-100, 0, 275, 270), Color("#0913239a"), 70)
	UiTheme.slash(self, Rect2(-100, 0, 266, 270), UiTheme.INK, 70)
	UiTheme.slash(self, Rect2(167, 0, 3, 270), UiTheme.ORANGE, 70)
	for i in 13:
		UiTheme.slash(self, Rect2(-100 + 7 * i, 0, 2, 270), Color("#1c354983"), 70)
	draw_set_transform_matrix(Transform2D(Vector2(1, 0), Vector2(-0.15, 1), Vector2(36, 0)))
	for j in 3:
		var tint: Color = [Color("#903228"), UiTheme.ORANGE, UiTheme.PAPER][j]
		UiTheme.stamp(self, "裂隙格斗", Rect2(2 - j, 29 - j * 2, 193, 50), 44, tint, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.heavy())
	UiTheme.stamp(self, "R I F T    C L A S H", Rect2(3, 76, 128, 17), 16, UiTheme.PAPER, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.headline())
	for i in 5:
		draw_rect(Rect2(126 + i * 9, 80, 5, 11), UiTheme.ORANGE if i < 3 else Color("#42556a"))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	UiTheme.slash(self, Rect2(354, 14, 142, 17), Color("#0a172ada"))
	UiTheme.stamp(self, "STAGE", Rect2(370, 14, 36, 17), 9, UiTheme.ORANGE, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.headline())
	UiTheme.stamp(self, _stage_name, Rect2(405, 14, 58, 17), 9, UiTheme.PAPER, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_rect(Rect2(0, 248, 480, 22), UiTheme.INK)
	draw_rect(Rect2(0, 248, 480, 1), Color("#34445a"))
	UiTheme.stamp(self, "↑  ↓   选择         Enter   确认", Rect2(16, 248, 220, 22), 9, UiTheme.PAPER)
	UiTheme.stamp(self, "1 – 2  PLAYERS", Rect2(340, 248, 124, 22), 9, UiTheme.DIM, HORIZONTAL_ALIGNMENT_RIGHT, UiTheme.headline())


class _Guide extends Control:
	var close_button: UiTheme.Choice

	func _ready() -> void:
		size = Vector2(480, 270)
		close_button = UiTheme.choice(self, Rect2(346, 209, 78, 22), "返回", get_parent()._close_guide)
		close_button.primary = true

	func _draw() -> void:
		draw_rect(Rect2(0, 0, 480, 270), Color("#040c19cc"))
		draw_rect(Rect2(35, 23, 410, 223), UiTheme.INK)
		draw_rect(Rect2(35, 23, 410, 3), UiTheme.ORANGE)
		UiTheme.stamp(self, "操作指南", Rect2(54, 30, 95, 24), 15, UiTheme.PAPER, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.heavy())
		UiTheme.stamp(self, "CONTROLS", Rect2(352, 30, 72, 24), 11, UiTheme.ORANGE, HORIZONTAL_ALIGNMENT_RIGHT, UiTheme.headline())
		var rows := [
			["", "1P 键盘", "2P 键盘", "手柄"],
			["移动 / 下蹲", "A   D   S", "←   →   ↓", "左摇杆 / 十字键"],
			["跳跃 / 冲刺", "W 或空格 / Shift", "↑ / 小键盘 0", "A / LT"],
			["轻击 / 重击", "J / K", "小键盘 1 / 2", "X / Y"],
			["防御", "L", "小键盘 3", "LB"],
			["技能 1 / 2 / 3", "U / I / O", "小键盘 4 / 5 / 6", "B / RB / RT"],
		]
		for i in rows.size():
			var y := 56 + 17 * i
			if i % 2 == 0:
				draw_rect(Rect2(51, y, 378, 17), UiTheme.PANEL)
			for j in 4:
				UiTheme.stamp(self, rows[i][j], Rect2(57 + 93 * j, y, 90, 17), 9, UiTheme.CYAN if i == 0 else UiTheme.PAPER)
		UiTheme.stamp(self, "连续轻击可派生连段。配合方向键或跳跃，轻重击会变为不同招式。", Rect2(54, 164, 370, 15), 9)
		UiTheme.stamp(self, "后退可防御，蹲防抵挡低段。独立防御键可挡高低段，注意破防技。", Rect2(54, 179, 370, 15), 9)
		UiTheme.stamp(self, "Esc   暂停 / 出招表       F1   判定框       F2   触控", Rect2(54, 208, 283, 22), 9, UiTheme.DIM)
