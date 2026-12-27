class_name MoveListPanel
extends Control
## The move table derives its numbers from the same data used in combat.

const SLOTS := {
	"light_1": "轻",
	"light_2": "轻  轻",
	"light_3": "轻  轻  轻",
	"light_forward": "前 + 轻",
	"light_down": "下 + 轻",
	"light_back": "后 + 轻",
	"heavy_neutral": "重",
	"heavy_forward": "前 + 重",
	"heavy_down": "下 + 重",
	"heavy_back": "后 + 重",
	"air_light": "空中 + 轻",
	"air_heavy": "空中 + 重",
	"skill_1": "S1",
	"skill_2": "S2",
	"skill_3": "S3",
}

var on_close: Callable
var _fighters: Array[Dictionary]
var _tab := 0
var _tabs: Array[UiTheme.Choice]
var _close: UiTheme.Choice


func _ready() -> void:
	hide()
	size = Vector2(480, 270)
	for i in 2:
		var tab := UiTheme.choice(self, Rect2(225 + 74 * i, 14, 73, 19), "", _pick.bind(i))
		tab.accent = UiTheme.SIDE[i]
		_tabs.append(tab)
	_close = UiTheme.choice(self, Rect2(391, 14, 65, 19), "返回", _close_panel)
	visibility_changed.connect(_focus_close)


func _focus_close() -> void:
	if visible:
		_close.grab_focus()


func populate(p1: Dictionary, p2: Dictionary = {}) -> void:
	_fighters = [p1, p2]
	_tabs[1].visible = not p2.is_empty()
	_tabs[0].text = "1P  " + str(p1["name"])
	_tabs[1].text = "2P  " + str(p2.get("name", ""))
	_pick(0)


func _close_panel() -> void:
	hide()
	if on_close.is_valid():
		on_close.call()


func _pick(index: int) -> void:
	_tab = index
	for i in 2:
		_tabs[i].fixed_selection = i == index
		_tabs[i].queue_redraw()
	queue_redraw()


func _draw() -> void:
	if _fighters.is_empty():
		return
	var data := _fighters[_tab]
	var accent: Color = UiTheme.SIDE[_tab]
	draw_rect(Rect2(14, 8, 452, 254), UiTheme.INK)
	draw_rect(Rect2(14, 8, 452, 2), accent)
	UiTheme.stamp(self, "出招表", Rect2(24, 12, 55, 22), 14, UiTheme.PAPER, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.heavy())
	var controls := "轻 J   重 K   技能 U / I / O" if _tab == 0 else "小键盘  轻 1   重 2   技能 4 / 5 / 6"
	UiTheme.stamp(self, controls, Rect2(81, 12, 139, 22), 9, UiTheme.DIM)
	UiTheme.stamp(self, "%s     %s" % [data["passive_name"], data["passive_desc"]], Rect2(25, 34, 427, 16), 9, accent)
	var columns := [
		[25, 73, "操作"], [102, 75, "招式"], [180, 36, "能量"],
		[224, 34, "前摇"], [262, 34, "判定"], [300, 35, "收招"], [340, 114, "属性"],
	]
	for col in columns:
		UiTheme.stamp(self, col[2], Rect2(col[0], 50, col[1], 15), 9, UiTheme.YELLOW)
	var moves: Dictionary = data["moves"]
	var row := 0
	for key in SLOTS:
		if not moves.has(key):
			continue
		var mv: Dictionary = moves[key]
		var cost := int(mv["energy_cost"])
		var values := [SLOTS[key], mv["display_name"], str(cost) if cost > 0 else "–", str(int(mv["startup"])), str(int(mv["active"])), str(int(mv["recovery"])), _extract_props(mv)]
		var y := 65 + row * 13
		if row % 2 == 0:
			draw_rect(Rect2(21, y, 438, 13), UiTheme.PANEL)
		for n in columns.size():
			var col: Array = columns[n]
			var tint := accent if n == 0 or (n == 2 and cost > 0) else (UiTheme.DIM if n == 6 else UiTheme.PAPER)
			UiTheme.stamp(self, values[n], Rect2(col[0], y, col[1], 13), 8, tint)
		row += 1


static func _extract_props(mv: Dictionary) -> String:
	var props: Array[String] = []
	for block in mv["blocks"]:
		if block["type"] == "hitbox":
			match block.get("hit_level", "mid"):
				"low": props.append("低段")
				"high": props.append("高段")
			if block.get("guard_break", false):
				props.append("破防")
			if block.get("knockdown", false):
				props.append("击倒")
			if block.get("wall_bounce", false):
				props.append("弹墙")
		elif block["type"] == "projectile":
			props.append("飞行道具")
		elif block["type"] == "invincible":
			props.append("无敌")
		elif block["type"] == "super_freeze":
			props.append("特写")
	if mv["ai_tags"].has("anti_air"):
		props.append("对空")
	var distinct: Array[String] = []
	for item in props:
		if not distinct.has(item):
			distinct.append(item)
	return " · ".join(distinct)
