class_name BattleHud
extends Control
## Fighting-game HUD: portraits, HP + delayed red drain trail, round pips,
## 99s timer, passive badges, Super meters, combo counter, round banners,
## and dramatic Super Art cut-in overlay.

var _p1_data: Dictionary = {}
var _p2_data: Dictionary = {}
var _p1_portrait_tex: Texture2D = null
var _p2_portrait_tex: Texture2D = null
var _p1_cutin_tex: Texture2D = null
var _p2_cutin_tex: Texture2D = null
var _p1_hp_trail: float = 1.0
var _p2_hp_trail: float = 1.0
var _state_ref: BattleState = null

var _p1_portrait: TextureRect
var _p2_portrait: TextureRect
var _p1_name: Label
var _p2_name: Label
var _p1_badge: Label
var _p2_badge: Label
var _timer_lbl: Label
var _banner_lbl: Label
var _combo_lbl_p1: Label
var _combo_lbl_p2: Label
var _cutin_panel: PanelContainer
var _cutin_portrait: TextureRect
var _cutin_text: Label
var _cutin_timer: float = 0.0
var _bars_canvas: Control
var _banner_timer: float = 0.0


func _ready() -> void:
	theme = UiTheme.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_bars_canvas = _HudBarsCanvas.new(self)
	_bars_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bars_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bars_canvas)

	_p1_portrait = TextureRect.new()
	_p1_portrait.position = Vector2(6, 5)
	_p1_portrait.size = Vector2(28, 28)
	_p1_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_p1_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_p1_portrait)

	_p2_portrait = TextureRect.new()
	_p2_portrait.position = Vector2(446, 5)
	_p2_portrait.size = Vector2(28, 28)
	_p2_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_p2_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_p2_portrait.flip_h = true
	add_child(_p2_portrait)

	_p1_name = Label.new()
	_p1_name.position = Vector2(38, 21)
	_p1_name.add_theme_font_size_override("font_size", 8)
	UiTheme.apply_text_outline(_p1_name, 1)
	add_child(_p1_name)

	_p2_name = Label.new()
	_p2_name.position = Vector2(340, 21)
	_p2_name.size = Vector2(102, 12)
	_p2_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_p2_name.add_theme_font_size_override("font_size", 8)
	UiTheme.apply_text_outline(_p2_name, 1)
	add_child(_p2_name)

	_p1_badge = Label.new()
	_p1_badge.position = Vector2(38, 32)
	_p1_badge.add_theme_font_size_override("font_size", 8)
	_p1_badge.add_theme_color_override("font_color", Color(0.31, 0.95, 0.82))
	UiTheme.apply_text_outline(_p1_badge, 1)
	add_child(_p1_badge)

	_p2_badge = Label.new()
	_p2_badge.position = Vector2(340, 32)
	_p2_badge.size = Vector2(102, 12)
	_p2_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_p2_badge.add_theme_font_size_override("font_size", 8)
	_p2_badge.add_theme_color_override("font_color", Color(1.0, 0.65, 0.25))
	UiTheme.apply_text_outline(_p2_badge, 1)
	add_child(_p2_badge)

	_timer_lbl = Label.new()
	_timer_lbl.position = Vector2(218, 6)
	_timer_lbl.size = Vector2(44, 24)
	_timer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_timer_lbl.add_theme_font_size_override("font_size", 15)
	_timer_lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72))
	UiTheme.apply_text_outline(_timer_lbl, 1)
	add_child(_timer_lbl)

	_combo_lbl_p1 = Label.new()
	_combo_lbl_p1.position = Vector2(14, 72)
	_combo_lbl_p1.add_theme_font_size_override("font_size", 13)
	_combo_lbl_p1.add_theme_color_override("font_color", Color(0.35, 1.0, 0.88))
	_combo_lbl_p1.add_theme_color_override("font_shadow_color", Color.BLACK)
	_combo_lbl_p1.add_theme_constant_override("shadow_offset_x", 1)
	_combo_lbl_p1.add_theme_constant_override("shadow_offset_y", 1)
	UiTheme.apply_text_outline(_combo_lbl_p1, 1)
	add_child(_combo_lbl_p1)

	_combo_lbl_p2 = Label.new()
	_combo_lbl_p2.position = Vector2(360, 72)
	_combo_lbl_p2.size = Vector2(106, 28)
	_combo_lbl_p2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_combo_lbl_p2.add_theme_font_size_override("font_size", 13)
	_combo_lbl_p2.add_theme_color_override("font_color", Color(1.0, 0.65, 0.25))
	_combo_lbl_p2.add_theme_color_override("font_shadow_color", Color.BLACK)
	_combo_lbl_p2.add_theme_constant_override("shadow_offset_x", 1)
	_combo_lbl_p2.add_theme_constant_override("shadow_offset_y", 1)
	UiTheme.apply_text_outline(_combo_lbl_p2, 1)
	add_child(_combo_lbl_p2)

	_banner_lbl = Label.new()
	_banner_lbl.position = Vector2(0, 96)
	_banner_lbl.size = Vector2(480, 40)
	_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_lbl.add_theme_font_size_override("font_size", 24)
	_banner_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.56))
	_banner_lbl.add_theme_color_override("font_shadow_color", Color(0.10, 0.04, 0.18, 0.95))
	_banner_lbl.add_theme_constant_override("shadow_offset_x", 2)
	_banner_lbl.add_theme_constant_override("shadow_offset_y", 2)
	UiTheme.apply_text_outline(_banner_lbl, 2)
	add_child(_banner_lbl)

	# Super Art Cut-In Banner
	_cutin_panel = PanelContainer.new()
	_cutin_panel.visible = false
	_cutin_panel.position = Vector2(0, 92)
	_cutin_panel.size = Vector2(480, 62)
	_cutin_panel.add_theme_stylebox_override("panel", UiTheme.make_panel_style(Color(0.06, 0.04, 0.16, 0.92), Color(1.0, 0.82, 0.35), 2, 0))
	add_child(_cutin_panel)

	var chb := HBoxContainer.new()
	chb.alignment = BoxContainer.ALIGNMENT_CENTER
	chb.add_theme_constant_override("separation", 12)
	_cutin_panel.add_child(chb)

	_cutin_portrait = TextureRect.new()
	_cutin_portrait.custom_minimum_size = Vector2(54, 54)
	_cutin_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_cutin_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	chb.add_child(_cutin_portrait)

	_cutin_text = Label.new()
	_cutin_text.add_theme_font_size_override("font_size", 20)
	_cutin_text.add_theme_color_override("font_color", Color(1.0, 0.98, 0.90))
	chb.add_child(_cutin_text)


func setup(p1_data: Dictionary, p2_data: Dictionary) -> void:
	_p1_data = p1_data
	_p2_data = p2_data
	_p1_portrait_tex = load(str(p1_data["assets"]["portrait"]))
	_p2_portrait_tex = load(str(p2_data["assets"]["portrait"]))
	_p1_cutin_tex = load(str(p1_data["assets"]["ult_cutin"])) if p1_data["assets"].has("ult_cutin") and ResourceLoader.exists(str(p1_data["assets"]["ult_cutin"])) else _p1_portrait_tex
	_p2_cutin_tex = load(str(p2_data["assets"]["ult_cutin"])) if p2_data["assets"].has("ult_cutin") and ResourceLoader.exists(str(p2_data["assets"]["ult_cutin"])) else _p2_portrait_tex
	_p1_portrait.texture = _p1_portrait_tex
	_p2_portrait.texture = _p2_portrait_tex
	_p1_name.text = "%s · %s" % [str(p1_data["name"]), str(p1_data["worldview_label"])]
	var opp_tag := "AI" if GameConfig.mode == "vs_bot" else "P2"
	_p2_name.text = "%s · %s (%s)" % [str(p2_data["name"]), str(p2_data["worldview_label"]), opp_tag]
	_p1_hp_trail = 1.0
	_p2_hp_trail = 1.0
	_cutin_panel.visible = false
	_banner_lbl.text = ""


func process_events(events: Array[Dictionary]) -> void:
	for ev in events:
		var etype := str(ev.get("type", ""))
		if etype == "round_intro":
			_show_banner("ROUND %d" % int(ev.get("round", 1)), 1.05)
		elif etype == "fight_start":
			_show_banner("FIGHT!", 0.65)
		elif etype == "round_over":
			var reason := str(ev.get("reason", "KO"))
			_show_banner("K.O.!" if reason == "KO" else "TIME OVER", 1.55)
		elif etype == "super_freeze":
			var owner_idx := int(ev.get("owner_index", 0))
			var owner_d := _p1_data if owner_idx == 0 else _p2_data
			var use_wide: bool = (owner_d["assets"] as Dictionary).has("ult_cutin")
			_cutin_portrait.custom_minimum_size = Vector2(96, 54) if use_wide else Vector2(54, 54)
			_cutin_portrait.texture = _p1_cutin_tex if owner_idx == 0 else _p2_cutin_tex
			_cutin_text.text = "%s · %s!" % [str(owner_d["name"]), str(ev.get("banner_text", "超杀"))]
			_cutin_text.add_theme_color_override("font_color", Color.html(str(ev.get("color", "#ffffff"))))
			_cutin_panel.visible = true
			_cutin_timer = float(ev.get("duration", 34)) / 60.0


func sync_from_state(state: BattleState, dt: float) -> void:
	_state_ref = state
	var f0 := state.fighters[0]
	var f1 := state.fighters[1]
	var r0 := clampf(float(f0.hp) / maxf(1.0, float(f0.max_hp)), 0.0, 1.0)
	var r1 := clampf(float(f1.hp) / maxf(1.0, float(f1.max_hp)), 0.0, 1.0)
	_p1_hp_trail = move_toward(_p1_hp_trail, r0, dt * 0.48)
	_p2_hp_trail = move_toward(_p2_hp_trail, r1, dt * 0.48)

	var secs := ceili(float(state.round_timer_frames) / 60.0)
	_timer_lbl.text = "%02d" % clampi(secs, 0, 99)

	var b0 := str(f0.hook_data.get("badge_text", ""))
	if f0.buff_frames > 0:
		b0 = (b0 + " " if not b0.is_empty() else "") + "增益+%d%%" % int(round((f0.buff_atk_mult - 1.0) * 100.0))
	_p1_badge.text = b0

	var b1 := str(f1.hook_data.get("badge_text", ""))
	if f1.buff_frames > 0:
		b1 = (b1 + " " if not b1.is_empty() else "") + "增益+%d%%" % int(round((f1.buff_atk_mult - 1.0) * 100.0))
	_p2_badge.text = b1

	_combo_lbl_p1.text = ("%d HITS!" % f1.combo_count) if f1.combo_count >= 2 else ""
	_combo_lbl_p2.text = ("%d HITS!" % f0.combo_count) if f0.combo_count >= 2 else ""

	if _banner_timer > 0.0:
		_banner_timer -= dt
		if _banner_timer <= 0.0:
			_banner_lbl.text = ""

	if _cutin_timer > 0.0:
		_cutin_timer -= dt
		if _cutin_timer <= 0.0:
			_cutin_panel.visible = false

	_bars_canvas.queue_redraw()


func _show_banner(text: String, duration: float) -> void:
	_banner_lbl.text = text
	_banner_timer = duration


class _HudBarsCanvas extends Control:
	var hud: BattleHud

	func _init(p_hud: BattleHud) -> void:
		hud = p_hud

	func _draw() -> void:
		var st := hud._state_ref
		if st == null:
			return
		var f0 := st.fighters[0]
		var f1 := st.fighters[1]
		var r0 := clampf(float(f0.hp) / maxf(1.0, float(f0.max_hp)), 0.0, 1.0)
		var r1 := clampf(float(f1.hp) / maxf(1.0, float(f1.max_hp)), 0.0, 1.0)

		# Portrait frames
		draw_rect(Rect2(5, 4, 30, 30), Color(0.08, 0.06, 0.16, 0.92))
		draw_rect(Rect2(5, 4, 30, 30), Color(0.31, 0.95, 0.82), false, 1.0)
		draw_rect(Rect2(445, 4, 30, 30), Color(0.08, 0.06, 0.16, 0.92))
		draw_rect(Rect2(445, 4, 30, 30), Color(1.0, 0.56, 0.22), false, 1.0)

		# Timer backdrop
		draw_rect(Rect2(218, 6, 44, 22), Color(0.07, 0.05, 0.16, 0.90))
		draw_rect(Rect2(218, 6, 44, 22), Color(0.75, 0.65, 0.98), false, 1.0)

		# P1 HP bar (drains toward center)
		var p1_rect := Rect2(38, 8, 174, 12)
		draw_rect(p1_rect, Color(0.08, 0.06, 0.14, 0.92))
		var t1_w := p1_rect.size.x * hud._p1_hp_trail
		draw_rect(Rect2(p1_rect.end.x - t1_w, p1_rect.position.y + 1, t1_w, p1_rect.size.y - 2), Color(0.95, 0.22, 0.30, 0.88))
		var h1_w := p1_rect.size.x * r0
		draw_rect(Rect2(p1_rect.end.x - h1_w, p1_rect.position.y + 1, h1_w, p1_rect.size.y - 2), Color(0.28, 0.92, 0.72))
		draw_rect(p1_rect, Color(0.88, 0.95, 1.0, 0.85), false, 1.0)

		# P2 HP bar (drains toward center)
		var p2_rect := Rect2(268, 8, 174, 12)
		draw_rect(p2_rect, Color(0.08, 0.06, 0.14, 0.92))
		var t2_w := p2_rect.size.x * hud._p2_hp_trail
		draw_rect(Rect2(p2_rect.position.x, p2_rect.position.y + 1, t2_w, p2_rect.size.y - 2), Color(0.95, 0.22, 0.30, 0.88))
		var h2_w := p2_rect.size.x * r1
		draw_rect(Rect2(p2_rect.position.x, p2_rect.position.y + 1, h2_w, p2_rect.size.y - 2), Color(1.0, 0.56, 0.22))
		draw_rect(p2_rect, Color(1.0, 0.92, 0.82, 0.85), false, 1.0)

		# Round win pips
		for i in range(2):
			var c1 := Color(1.0, 0.85, 0.28) if i < f0.round_wins else Color(0.22, 0.20, 0.34)
			draw_circle(Vector2(204 - i * 10, 26), 3.0, c1)
			var c2 := Color(1.0, 0.85, 0.28) if i < f1.round_wins else Color(0.22, 0.20, 0.34)
			draw_circle(Vector2(276 + i * 10, 26), 3.0, c2)

		# Bottom Discrete Energy Orbs (0..max_energy_points) + Internal Charge Bar (0..100%)
		_draw_energy_cluster(f0, 14.0, 238.0, false, Color(0.28, 0.85, 1.0))
		_draw_energy_cluster(f1, 466.0, 238.0, true, Color(1.0, 0.56, 0.22))

	func _draw_energy_cluster(f: BattleState.FighterState, anchor_x: float, y: float, right_align: bool, accent: Color) -> void:
		var font := UiTheme.get_font()
		var max_pts := maxi(1, f.max_energy_points)
		var is_max := f.energy_points >= max_pts
		var orb_r := 4.5
		var orb_gap := 13.0
		var orb_total_w := float(max_pts - 1) * orb_gap + orb_r * 2.0
		var bar_w := maxf(88.0, orb_total_w + 38.0)
		var start_x := (anchor_x - bar_w) if right_align else anchor_x

		# Orbs row
		var orb_cy := y + 5.0
		for i in range(max_pts):
			var ox := (anchor_x - orb_r - float(i) * orb_gap) if right_align else (start_x + orb_r + float(i) * orb_gap)
			var lit := i < f.energy_points
			var fill_col := Color(1.0, 0.88, 0.30) if (lit and is_max) else (accent if lit else Color(0.11, 0.09, 0.20, 0.92))
			draw_circle(Vector2(ox, orb_cy), orb_r + 1.0, Color(0.04, 0.03, 0.10, 0.95))
			draw_circle(Vector2(ox, orb_cy), orb_r, fill_col)
			if lit:
				draw_circle(Vector2(ox - 1.2, orb_cy - 1.2), 1.6, Color(1.0, 1.0, 1.0, 0.82))
			draw_arc(Vector2(ox, orb_cy), orb_r, 0.0, TAU, 16, Color(1.0, 0.94, 0.72) if is_max else Color(0.82, 0.90, 1.0, 0.78), 1.0)

		# Charge bar (0..100%)
		var bar_rect := Rect2(start_x, y + 13.0, bar_w, 6.0)
		draw_rect(bar_rect, Color(0.06, 0.05, 0.14, 0.90))
		var charge_frac := 1.0 if is_max else clampf(float(f.energy_charge) / float(BattleState.FighterState.CHARGE_PER_POINT), 0.0, 1.0)
		var fill_w := (bar_rect.size.x - 2.0) * charge_frac
		var bar_col := Color(1.0, 0.86, 0.28) if is_max else accent
		if right_align:
			draw_rect(Rect2(bar_rect.end.x - 1.0 - fill_w, bar_rect.position.y + 1.0, fill_w, bar_rect.size.y - 2.0), bar_col)
		else:
			draw_rect(Rect2(bar_rect.position.x + 1.0, bar_rect.position.y + 1.0, fill_w, bar_rect.size.y - 2.0), bar_col)
		draw_rect(bar_rect, Color(0.85, 0.92, 1.0, 0.80), false, 1.0)

		# Compact label + S1/S2/S3 readiness pills
		var status_txt := "MAX" if is_max else ("%d/%d %d%%" % [f.energy_points, max_pts, f.energy_charge])
		var status_pos := Vector2(start_x if right_align else (start_x + orb_total_w + 6.0), y + 8.0)
		var status_col := Color(1.0, 0.95, 0.72) if is_max else Color(0.92, 0.90, 0.84)
		draw_string_outline(font, status_pos, status_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 2, Color(0.04, 0.03, 0.10, 0.92))
		draw_string(font, status_pos, status_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, status_col)
		var pill_y := y + 21.0
		var pill_h := 8.0
		var pill_fsize := 6
		var pill_baseline := pill_y + (pill_h + font.get_ascent(pill_fsize) - font.get_descent(pill_fsize)) * 0.5
		for si in range(3):
			var cost := si + 1
			var ready := f.energy_points >= cost
			var px := start_x + float(si) * 26.0
			var pr := Rect2(px, pill_y, 22.0, pill_h)
			draw_rect(pr, Color(bar_col.r, bar_col.g, bar_col.b, 0.85) if ready else Color(0.14, 0.12, 0.24, 0.72))
			draw_string(font, Vector2(px, pill_baseline), "S%d" % cost, HORIZONTAL_ALIGNMENT_CENTER, 22.0, pill_fsize, Color(0.06, 0.05, 0.12) if ready else Color(0.55, 0.55, 0.65))
