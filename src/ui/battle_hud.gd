class_name BattleHud
extends Control
## Screen-space instruments and super cut-ins. All animation clocks are advanced by BattleScene.

var _data: Array[Dictionary] = []
var _portraits: Array[Texture2D] = []
var _cutins: Array[Texture2D] = []
var _trail := [1.0, 1.0]
var _hold := [0.0, 0.0]
var _energy := [0.0, 0.0]
var _combo := [0, 0]
var _combo_age := [0.0, 0.0]
var _state: BattleState
var _clock := 0.0
var _announcement := ""
var _announcement_left := 0.0
var _announcement_span := 0.0
var _cutin_owner := 0
var _cutin_remaining := 0.0
var _cutin_length := 0.0
var _cutin_text := ""
var _cutin_accent := Color.WHITE


func _ready() -> void:
	theme = UiTheme.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_NEAREST


func setup(p1_data: Dictionary, p2_data: Dictionary) -> void:
	_data = [p1_data, p2_data]
	_portraits.clear()
	_cutins.clear()
	for fd in _data:
		var assets: Dictionary = fd["assets"]
		_portraits.append(load(str(assets["portrait"])))
		_cutins.append(load(str(assets.get("ult_cutin", assets["portrait"]))))
	_announcement_left = 0
	_cutin_remaining = 0
	_state = null
	_clock = 0
	queue_redraw()


func process_events(events: Array[Dictionary]) -> void:
	for ev in events:
		match ev.get("type", ""):
			"round_intro":
				_trail.fill(1.0)
				_hold.fill(0.0)
				_energy.fill(-1.0)
				_combo_age.fill(0.0)
				_combo.fill(0)
				_cutin_remaining = 0
				_announce("ROUND  %d" % int(ev["round"]), 1.0)
			"fight_start":
				_announce("FIGHT!", 0.44)
			"round_over":
				var title := "K.O." if ev.get("reason") == "KO" else "TIME OVER"
				_announce("DRAW" if int(ev.get("winner", -1)) < 0 else title, 1.34)
			"super_freeze", "cinematic_start":
				_announcement_left = 0
				_cutin_owner = int(ev["owner_index"])
				_cutin_accent = Color.html(str(ev["color"]))
				_cutin_length = float(ev["duration"]) / 60.0
				_cutin_remaining = _cutin_length
				_cutin_text = str(ev["banner_text"])
			"hit":
				var hurt := int(ev["defender_index"])
				if int(ev.get("damage", 0)) > 0:
					_hold[hurt] = 0.24
				var source := int(ev.get("attacker_index", -1))
				if source >= 0 and int(ev.get("combo_count", 0)) > 1:
					_combo[source] = int(ev["combo_count"])
					_combo_age[source] = 0.66


func _announce(title: String, seconds: float) -> void:
	_announcement = title
	_announcement_left = seconds
	_announcement_span = seconds


func sync_from_state(state: BattleState, dt: float) -> void:
	_state = state
	_clock += dt
	_announcement_left = maxf(0.0, _announcement_left - dt)
	_cutin_remaining = maxf(0.0, _cutin_remaining - dt)
	for i in 2:
		var f := state.fighters[i]
		var hp := float(f.hp) / f.max_hp
		if _hold[i] > 0:
			_hold[i] -= dt
		else:
			_trail[i] = move_toward(_trail[i], hp, dt * 0.63)
		_trail[i] = maxf(hp, _trail[i])
		var energy := f.energy_points + f.energy_charge / 100.0
		_energy[i] = energy if energy < _energy[i] or _energy[i] < 0 else move_toward(_energy[i], energy, dt * 6.0)
		_combo_age[i] = maxf(0.0, _combo_age[i] - dt)
	queue_redraw()


func _draw() -> void:
	if not _state:
		return
	for i in 2:
		_draw_status(i)
		_draw_meter(i)
		if _combo_age[i] > 0:
			_draw_combo(i)
	_draw_clock()
	if _announcement_left > 0:
		_draw_announcement()
	if _cutin_remaining > 0:
		_draw_cutin()


func _draw_status(i: int) -> void:
	var f := _state.fighters[i]
	var col: Color = UiTheme.SIDE[i]
	var hp := clampf(float(f.hp) / f.max_hp, 0.0, 1.0)
	var hp_color := UiTheme.YELLOW if hp > 0.25 else Color("#ff5a40")
	# Mirror only the gauge geometry. Lettering remains upright.
	if i == 1:
		draw_set_transform(Vector2(480, 0), 0, Vector2(-1, 1))
	UiTheme.slash(self, Rect2(-5, 4, 207, 30), Color("#091323e8"), 12)
	UiTheme.slash(self, Rect2(38, 6, 171, 14), UiTheme.PAPER)
	UiTheme.slash(self, Rect2(39, 7, 169, 12), UiTheme.INK)
	UiTheme.slash(self, Rect2(40, 8, 167, 10), Color("#493448"), 4)
	for pair in [[float(_trail[i]), Color("#e33444")], [hp, hp_color]]:
		var width := roundf(167 * float(pair[0]))
		if width >= 1:
			UiTheme.slash(self, Rect2(207 - width, 8, width, 10), pair[1], 4)
	var filled := roundf(hp * 167.0)
	if filled >= 1:
		UiTheme.slash(self, Rect2(210 - filled, 8, filled, 2), Color("#fff8bd"), 1)
		UiTheme.slash(self, Rect2(207 - filled, 16, filled, 2), Color("#c35032"), 1)
	for n in 3:
		UiTheme.slash(self, Rect2(81 + n * 42, 8, 1, 10), Color("#2e162c70"), 4)
	# Portrait and the player's side trim.
	draw_rect(Rect2(0, 3, 39, 33), UiTheme.INK)
	draw_rect(Rect2(0, 4, 37, 31), col.darkened(0.50))
	draw_rect(Rect2(0, 33, 37, 2), col)
	var tex := _portraits[i]
	var s := tex.get_size()
	var w := minf(s.x, s.y * 1.12)
	draw_texture_rect_region(tex, Rect2(2, 3, 34, 30), Rect2((s.x - w) / 2, 0, w, w / 1.14))
	UiTheme.slash(self, Rect2(38, 4, 3, 30), col, 5)
	for n in 2:
		var lit := n < f.round_wins
		UiTheme.slash(self, Rect2(189 - 11 * n, 23, 8, 7), UiTheme.YELLOW if lit else Color("#465772"), 3)
		if lit:
			UiTheme.slash(self, Rect2(191 - 11 * n, 23, 8, 2), UiTheme.PAPER, 1)
	for n in 3:
		var charge := int(f.hook_data.get("meter", 0))
		var shade := col if n < charge else Color("#334156")
		UiTheme.slash(self, Rect2(137 + n * 9, 24, 7, 6), shade, 2)
	draw_set_transform_matrix(Transform2D.IDENTITY)

	var align := HORIZONTAL_ALIGNMENT_LEFT if i == 0 else HORIZONTAL_ALIGNMENT_RIGHT
	var name_tag := "1P" if i == 0 else ("CPU" if GameConfig.mode == "vs_bot" else ("练习" if GameConfig.mode == "training" else "2P"))
	UiTheme.stamp(self, name_tag, Rect2(45 if i == 0 else 415, 20, 20, 13), 8, col, align, UiTheme.heavy())
	UiTheme.stamp(self, _data[i]["name"], Rect2(66 if i == 0 else 380, 20, 34, 13), 10, UiTheme.PAPER, align, UiTheme.heavy())
	UiTheme.stamp(self, _data[i]["passive_name"], Rect2(100 if i == 0 else 347, 20, 33, 13), 8, col, align)


func _draw_clock() -> void:
	draw_colored_polygon(PackedVector2Array([Vector2(212, 3), Vector2(268, 3), Vector2(257, 36), Vector2(223, 36)]), UiTheme.PAPER)
	draw_colored_polygon(PackedVector2Array([Vector2(214, 4), Vector2(266, 4), Vector2(256, 35), Vector2(224, 35)]), UiTheme.INK)
	draw_rect(Rect2(226, 32, 28, 2), UiTheme.ORANGE)
	var secs := clampi(ceili(_state.round_timer_frames / 60.0), 0, 99)
	var infinite := GameConfig.mode == "training"
	var value := "∞" if infinite else "%02d" % secs
	var col := UiTheme.ORANGE if secs <= 10 and not infinite else UiTheme.PAPER
	UiTheme.stamp(self, value, Rect2(217, 2, 46, 30), 24, col, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.heavy() if infinite else UiTheme.headline())


func _draw_meter(i: int) -> void:
	var f := _state.fighters[i]
	var ready := f.energy_points == f.max_energy_points
	var col: Color = UiTheme.YELLOW if ready else UiTheme.SIDE[i]
	var slot := 117.0 / maxi(f.max_energy_points, 1)
	if i == 1:
		draw_set_transform(Vector2(480, 0), 0, Vector2(-1, 1))
	UiTheme.slash(self, Rect2(-10, 245, 162, 21), Color("#091323ed"), 8)
	UiTheme.slash(self, Rect2(4, 243, 23, 24), col, 7)
	for n in f.max_energy_points:
		var x := 34 + n * slot
		var amount := clampf(_energy[i] - n, 0.0, 1.0)
		UiTheme.slash(self, Rect2(x, 249, slot - 4, 12), Color("#36455a"), 4)
		if amount > 0.015:
			UiTheme.slash(self, Rect2(x, 249, (slot - 4) * amount, 12), col, 4)
			UiTheme.slash(self, Rect2(x + 3, 249, (slot - 4) * amount, 2), col.lightened(0.65), 1)
			UiTheme.slash(self, Rect2(x, 259, (slot - 4) * amount, 2), col.darkened(0.5), 1)
		if ready:
			UiTheme.slash(self, Rect2(x, 249, slot - 4, 12), Color(1, 1, 1, 0.18 + sin(_clock * 7 - n) * 0.14), 4)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	UiTheme.stamp(self, str(f.energy_points), Rect2(6 if i == 0 else 448, 242, 26, 24), 19, UiTheme.INK, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.headline())
	for n in f.max_energy_points:
		var x := 34 + n * slot
		var box := Rect2(x if i == 0 else 480 - x - slot, 249, slot, 12)
		UiTheme.stamp(self, "S%d" % (n + 1), box, 8, UiTheme.INK if f.energy_points > n else UiTheme.PAPER, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.headline())


func _draw_combo(i: int) -> void:
	var accent: Color = UiTheme.SIDE[i]
	var x := 14 if i == 0 else 394
	var count_size := 27 if _combo_age[i] > 0.54 else 23
	UiTheme.slash(self, Rect2(x, 67, 66, 16), UiTheme.INK)
	UiTheme.stamp(self, str(_combo[i]), Rect2(x, 53, 35, 35), count_size, accent, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.headline(), 2)
	UiTheme.stamp(self, "HITS", Rect2(x + 37, 65, 29, 18), 12, UiTheme.PAPER, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.headline())


func _draw_announcement() -> void:
	var entry := clampf((_announcement_span - _announcement_left) * 9, 0, 1)
	var leave := clampf(_announcement_left * 9, 0, 1)
	var x := 240 + roundf(360 * (pow(1 - leave, 2) - pow(1 - entry, 2)))
	var is_big := not _announcement.begins_with("ROUND")
	var col := UiTheme.ORANGE if is_big else UiTheme.CYAN
	var y := 93 if _announcement == "FIGHT!" else 102
	UiTheme.slash(self, Rect2(x - 99, y, 186, 36), UiTheme.INK, 13)
	UiTheme.slash(self, Rect2(x - 105, y, 4, 36), col, 13)
	UiTheme.slash(self, Rect2(x + 90, y, 4, 36), col, 13)
	UiTheme.slash(self, Rect2(x - 106, y + 37, 187, 2), col)
	draw_set_transform_matrix(Transform2D(Vector2(1, 0), Vector2(-0.14, 1), Vector2(x + 2, y)))
	UiTheme.stamp(self, _announcement, Rect2(-86, -4, 178, 39), 32 if is_big else 26, col if is_big else UiTheme.PAPER, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.headline())
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_cutin() -> void:
	var elapsed := 1.0 - _cutin_remaining / _cutin_length
	var envelope := clampf(minf(elapsed * 5, (1 - elapsed) * 5), 0, 1)
	var direction := 1 if _cutin_owner == 0 else -1
	var offset := roundf((1 - envelope) * 180) * direction
	var tex := _cutins[_cutin_owner]
	var accent := _cutin_accent
	var owner_data: Dictionary = _data[_cutin_owner]
	if _cutin_owner:
		draw_set_transform(Vector2(480, 0), 0, Vector2(-1, 1))
	draw_rect(Rect2(0, 65, 480, 114), UiTheme.INK)
	draw_rect(Rect2(0, 66, 480, 3), accent)
	draw_rect(Rect2(0, 174, 480, 3), accent)
	var travel := roundf(elapsed * 12) - absf(offset)
	var size_px := tex.get_size()
	var scale_factor := maxf(252.0 / size_px.x, 105.0 / size_px.y)
	draw_texture_rect_region(tex, Rect2(travel - 12, 69, 252, 105), Rect2((size_px.x - 252 / scale_factor) * 0.5, 0, 252 / scale_factor, 105 / scale_factor))
	UiTheme.slash(self, Rect2(185, 69, 310, 105), UiTheme.INK, 48)
	UiTheme.slash(self, Rect2(179, 69, 6, 105), accent, 48)
	for n in 18:
		var x := 244 + fposmod(n * 87.0 - elapsed * 186, 280)
		draw_rect(Rect2(x, 70 + (n * 13) % 102, 15 + (n * 7) % 52, 1), Color(accent, 0.28))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	var text_x := (228 if _cutin_owner == 0 else 32) + offset
	UiTheme.stamp(self, "SUPER ART     /     " + str(owner_data["name"]), Rect2(text_x, 87, 219, 20), 12, accent, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.heavy())
	UiTheme.stamp(self, _cutin_text, Rect2(text_x, 104, 219, 48), 28, UiTheme.PAPER, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.heavy(), 2)
