class_name MoveListPanel
extends PanelContainer
## 100% data-driven Move List overlay read directly from fighter.json.
## Contains zero hardcoded fighter IDs or move names.

var _content_box: VBoxContainer
var _title_lbl: Label
var _passive_lbl: Label
var on_close: Callable


func _ready() -> void:
	theme = UiTheme.get_theme()
	visible = false
	position = Vector2(36, 20)
	size = Vector2(408, 230)
	add_theme_stylebox_override("panel", UiTheme.make_panel_style(Color(0.06, 0.05, 0.14, 0.97), Color(0.31, 0.95, 0.82), 2, 4))

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 4)
	add_child(root_vb)

	var hdr_row := HBoxContainer.new()
	root_vb.add_child(hdr_row)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.add_theme_font_size_override("font_size", 11)
	_title_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.42))
	hdr_row.add_child(_title_lbl)

	var close_btn := Button.new()
	close_btn.text = "关闭"
	close_btn.custom_minimum_size = Vector2(46, 18)
	close_btn.pressed.connect(func() -> void:
		visible = false
		if on_close.is_valid():
			on_close.call()
	)
	hdr_row.add_child(close_btn)

	_passive_lbl = Label.new()
	_passive_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_passive_lbl.add_theme_font_size_override("font_size", 8)
	_passive_lbl.add_theme_color_override("font_color", Color(0.45, 0.95, 0.86))
	root_vb.add_child(_passive_lbl)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vb.add_child(scroll)

	_content_box = VBoxContainer.new()
	_content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_box.add_theme_constant_override("separation", 2)
	scroll.add_child(_content_box)


func populate(fighter_data: Dictionary) -> void:
	if _content_box == null:
		return
	for ch in _content_box.get_children():
		ch.queue_free()

	_title_lbl.text = "%s [%s] · 出招表 (DATA-DRIVEN)" % [str(fighter_data.get("name", "")), str(fighter_data.get("worldview_label", ""))]
	_passive_lbl.text = "被动·%s：%s" % [str(fighter_data.get("passive_name", "")), str(fighter_data.get("passive_desc", ""))]

	var moves: Dictionary = fighter_data.get("moves", {})
	var groups := [
		["基础轻击 (0费)", [
			["light_1", "L (1段)"],
			["light_2", "L->L (2段)"],
			["light_3", "L->L->L (3段)"],
			["light_forward", "→ + L"],
			["light_down", "↓ + L"],
			["light_back", "← + L"],
		]],
		["基础重击 (0费)", [
			["heavy_neutral", "H"],
			["heavy_forward", "→ + H"],
			["heavy_down", "↓ + H"],
			["heavy_back", "← + H"],
		]],
		["空中攻击 (0费)", [
			["air_light", "Jump + L"],
			["air_heavy", "Jump + H"],
		]],
		["特殊技能 (独立释放)", [
			["skill_1", "S1 (U · 1点)"],
			["skill_2", "S2 (I · 2点)"],
			["skill_3", "S3 (O · 3点)"],
		]],
	]

	for grp in groups:
		var ghdr := Label.new()
		ghdr.text = "— %s —" % str(grp[0])
		ghdr.add_theme_font_size_override("font_size", 9)
		ghdr.add_theme_color_override("font_color", Color(1.0, 0.78, 0.42))
		_content_box.add_child(ghdr)

		for entry in grp[1]:
			var mv_id: String = entry[0]
			if not moves.has(mv_id):
				continue
			var mv: Dictionary = moves[mv_id]
			var tags := _extract_props(mv)
			var row := Label.new()
			row.add_theme_font_size_override("font_size", 8)
			row.text = "%-11s | %-8s | %df/%df/%df%s" % [
				str(entry[1]),
				str(mv.get("display_name", mv_id)),
				int(mv.get("startup", 0)),
				int(mv.get("active", 0)),
				int(mv.get("recovery", 0)),
				(" | " + tags) if not tags.is_empty() else "",
			]
			row.add_theme_color_override("font_color", Color(0.92, 0.94, 1.0))
			_content_box.add_child(row)


static func _extract_props(mv: Dictionary) -> String:
	var props: Array[String] = []
	for blk in mv.get("blocks", []):
		if typeof(blk) != TYPE_DICTIONARY:
			continue
		var bt := str(blk.get("type", ""))
		if bt == "hitbox":
			if str(blk.get("hit_level", "")) == "low" and not props.has("低段"):
				props.append("低段")
			if str(blk.get("hit_level", "")) == "high" and not props.has("高段"):
				props.append("高段")
			if bool(blk.get("guard_break", false)) and not props.has("破防"):
				props.append("破防")
			if bool(blk.get("knockdown", false)) and not props.has("击倒"):
				props.append("击倒")
			if bool(blk.get("wall_bounce", false)) and not props.has("反弹墙"):
				props.append("反弹墙")
		elif bt == "projectile" and not props.has("飞行道具"):
			props.append("飞行道具")
		elif bt == "invincible" and not props.has("无敌"):
			props.append("无敌")
		elif bt == "super_freeze" and not props.has("特写"):
			props.append("特写")
	var ai_tags: Array = mv.get("ai_tags", [])
	if ai_tags.has("anti_air") and not props.has("对空"):
		props.append("对空")
	return "·".join(props)
