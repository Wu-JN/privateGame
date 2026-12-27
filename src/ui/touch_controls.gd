class_name TouchControls
extends Control
## Android-ready multi-touch virtual controls using InputEventScreenTouch /
## InputEventScreenDrag pointer tracking (with mouse fallback for desktop F2 preview).
## Left: 3-way pad (Left / Right / Down only — no Up to prevent accidental jumps).
## Right: Thumb arc covering 5 primary buttons (L / H / S1 / S2 / S3) + independent Jump / Block.

var _move_x: int = 0
var _move_y: int = 0
var _buttons: int = 0
var _energy_points: int = 0
var _active_pointers: Dictionary = {} # pointer_id (int) -> zone_id (String)
var _zones: Array[Dictionary] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = GameConfig.touch_ui_enabled
	visibility_changed.connect(_reset_state)

	_zones = [
		# Left 3-way directional pad (no Up button to prevent mis-jumps)
		{"id": "left", "label": "◀", "rect": Rect2(14, 186, 30, 30), "dx": -1, "dy": 0, "mask": 0, "cost": 0, "color": Color(0.72, 0.78, 0.96, 0.78)},
		{"id": "right", "label": "▶", "rect": Rect2(78, 186, 30, 30), "dx": 1, "dy": 0, "mask": 0, "cost": 0, "color": Color(0.72, 0.78, 0.96, 0.78)},
		{"id": "down", "label": "▼", "rect": Rect2(46, 206, 30, 28), "dx": 0, "dy": 1, "mask": 0, "cost": 0, "color": Color(0.72, 0.78, 0.96, 0.78)},
		# Right thumb arc: 5 primary combat buttons (L, H, S1, S2, S3)
		{"id": "light", "label": "L", "rect": Rect2(364, 200, 30, 28), "dx": 0, "dy": 0, "mask": VirtualInputFrame.BTN_LIGHT, "cost": 0, "color": Color(0.25, 0.88, 0.78, 0.90)},
		{"id": "heavy", "label": "H", "rect": Rect2(400, 194, 30, 28), "dx": 0, "dy": 0, "mask": VirtualInputFrame.BTN_HEAVY, "cost": 0, "color": Color(1.0, 0.64, 0.25, 0.90)},
		{"id": "s1", "label": "S1", "rect": Rect2(364, 166, 30, 26), "dx": 0, "dy": 0, "mask": VirtualInputFrame.BTN_S1, "cost": 1, "color": Color(0.36, 0.80, 1.0, 0.90)},
		{"id": "s2", "label": "S2", "rect": Rect2(400, 160, 30, 26), "dx": 0, "dy": 0, "mask": VirtualInputFrame.BTN_S2, "cost": 2, "color": Color(0.72, 0.56, 1.0, 0.90)},
		{"id": "s3", "label": "S3", "rect": Rect2(436, 168, 30, 30), "dx": 0, "dy": 0, "mask": VirtualInputFrame.BTN_S3, "cost": 3, "color": Color(1.0, 0.36, 0.62, 0.92)},
		# Independent Jump & Block buttons for ergonomic touch play
		{"id": "block", "label": "防", "rect": Rect2(328, 198, 28, 28), "dx": 0, "dy": 0, "mask": VirtualInputFrame.BTN_BLOCK, "cost": 0, "color": Color(0.45, 0.78, 1.0, 0.85)},
		{"id": "jump", "label": "跳", "rect": Rect2(436, 204, 30, 28), "dx": 0, "dy": 0, "mask": VirtualInputFrame.BTN_JUMP, "cost": 0, "color": Color(0.95, 0.90, 0.52, 0.88)},
	]


func set_energy_points(pts: int) -> void:
	if _energy_points != pts:
		_energy_points = pts
		queue_redraw()


func sample_frame() -> VirtualInputFrame:
	if not visible:
		return null
	return VirtualInputFrame.new(_move_x, _move_y, _buttons)


func _reset_state() -> void:
	_active_pointers.clear()
	_move_x = 0
	_move_y = 0
	_buttons = 0
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_assign_pointer(st.index, st.position)
		else:
			_active_pointers.erase(st.index)
		_recompute_flags()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_assign_pointer(sd.index, sd.position)
		_recompute_flags()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			_assign_pointer(-1, mb.position)
		else:
			_active_pointers.erase(-1)
		_recompute_flags()
	elif event is InputEventMouseMotion and _active_pointers.has(-1):
		_assign_pointer(-1, (event as InputEventMouseMotion).position)
		_recompute_flags()


func _assign_pointer(ptr_id: int, pos: Vector2) -> void:
	var hit := ""
	for z in _zones:
		var r: Rect2 = z["rect"]
		if r.grow(4.0).has_point(pos):
			hit = str(z["id"])
			break
	if hit.is_empty():
		_active_pointers.erase(ptr_id)
	else:
		_active_pointers[ptr_id] = hit


func _recompute_flags() -> void:
	_move_x = 0
	_move_y = 0
	_buttons = 0
	var active_ids := _active_pointers.values()
	for z in _zones:
		if active_ids.has(str(z["id"])):
			var dx := int(z["dx"])
			var dy := int(z["dy"])
			if dx != 0:
				_move_x = dx
			if dy > 0:
				_move_y = 1
			_buttons |= int(z["mask"])
	queue_redraw()


func _draw() -> void:
	if not visible:
		return
	var font := UiTheme.get_font()
	var active_ids := _active_pointers.values()
	for z in _zones:
		var r: Rect2 = z["rect"]
		var col: Color = z["color"]
		var cost := int(z.get("cost", 0))
		var affordable := _energy_points >= cost
		var pressed := active_ids.has(str(z["id"]))
		var draw_col := col if affordable else Color(col.r * 0.45, col.g * 0.45, col.b * 0.45, 0.45)
		var fill := Color(draw_col.r, draw_col.g, draw_col.b, 0.48) if pressed else Color(0.08, 0.08, 0.18, 0.56 if affordable else 0.34)
		draw_rect(r, fill, true)
		draw_rect(r, Color.WHITE if pressed else draw_col, false, 1.0)
		var txt := str(z["label"])
		var fsize := 10
		var baseline := r.position.y + (r.size.y + font.get_ascent(fsize) - font.get_descent(fsize)) * 0.5
		var text_col := Color.WHITE if affordable else Color(0.65, 0.65, 0.72, 0.70)
		draw_string(font, Vector2(r.position.x, baseline), txt, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fsize, text_col)
