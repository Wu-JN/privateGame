class_name UiTheme
extends RefCounted
## Shared palette, typography and graphic shapes. All UI coordinates use 480 × 270.

const INK := Color("#091323")
const PANEL := Color("#13223a")
const PAPER := Color("#fff2d5")
const DIM := Color("#a7bfd1")
const ORANGE := Color("#ff7032")
const YELLOW := Color("#ffcf66")
const CYAN := Color("#5aebea")
const SIDE := [CYAN, ORANGE]
static var _cached_theme: Theme
static var _cached_font: SystemFont
static var _headline: SystemFont
static var _heavy: SystemFont


static func get_font() -> Font:
	if not _cached_font:
		_cached_font = _make_font(["Microsoft YaHei UI", "Microsoft YaHei", "SimHei", "Noto Sans CJK SC", "PingFang SC"], 500)
	return _cached_font


static func headline() -> Font:
	if not _headline:
		_headline = _make_font(["Impact", "Arial Black", "Roboto Condensed", "Arial"], 800)
	return _headline


static func heavy() -> Font:
	if not _heavy:
		_heavy = _make_font(["Microsoft YaHei", "Noto Sans CJK SC", "SimHei", "PingFang SC"], 900)
	return _heavy


static func _make_font(families: PackedStringArray, weight: int) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = families
	font.font_weight = weight
	font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	font.hinting = TextServer.HINTING_NORMAL
	font.allow_system_fallback = true
	font.oversampling = 3.0
	return font


static func apply_text_outline(lbl: Label, outline_size: int = 1, outline_color: Color = INK) -> void:
	lbl.add_theme_constant_override("outline_size", outline_size)
	lbl.add_theme_color_override("font_outline_color", outline_color)


static func get_theme() -> Theme:
	if _cached_theme:
		return _cached_theme
	var t := Theme.new()
	t.default_font = get_font()
	t.default_font_size = 10
	t.set_stylebox("normal", "Button", make_panel_style(PANEL, Color("#37516a"), 1))
	t.set_stylebox("hover", "Button", make_panel_style(ORANGE, YELLOW, 1))
	t.set_stylebox("pressed", "Button", make_panel_style(YELLOW, PAPER, 1))
	t.set_stylebox("focus", "Button", make_panel_style(Color.TRANSPARENT, YELLOW, 1))
	t.set_color("font_color", "Button", PAPER)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", INK)
	t.set_color("font_focus_color", "Button", YELLOW)
	t.set_color("font_color", "Label", PAPER)
	_cached_theme = t
	return t


static func make_panel_style(bg: Color, border: Color, border_w: int = 1, radius: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	return sb


## x/y is the upper left of a fixed allocation. Fit text rather than clipping localized names.
static func stamp(c: CanvasItem, value: String, box: Rect2, fsize: int, tint: Color = PAPER,
	align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, face: Font = null, outline: int = 0) -> void:
	if value.is_empty():
		return
	if face == null:
		face = get_font()
	while fsize > 7 and face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > box.size.x:
		fsize -= 1
	var baseline := box.position.y + (box.size.y + face.get_ascent(fsize) - face.get_descent(fsize)) * 0.5
	var pos := Vector2(box.position.x, roundf(baseline))
	if outline:
		c.draw_string_outline(face, pos, value, align, box.size.x, fsize, outline, INK)
	c.draw_string(face, pos, value, align, box.size.x, fsize, tint)


static func slash(c: CanvasItem, r: Rect2, color: Color, offset: float = 5.0) -> void:
	var shift := Vector2(offset, 0)
	c.draw_colored_polygon(PackedVector2Array([
		r.position + shift, Vector2(r.end.x, r.position.y) + shift,
		r.end, Vector2(r.position.x, r.end.y)
	]), color)


## Slanted, focusable control. Native Button provides navigation, controller and touch activation.
class Choice extends Button:
	var accent: Color = UiTheme.ORANGE
	var fixed_selection := false
	var primary := false
	var menu_index := 0
	var sublabel := ""
	var label_size := 10

	func _ready() -> void:
		var empty := StyleBoxEmpty.new()
		for key in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(key, empty)
		for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color", "font_hover_pressed_color"]:
			add_theme_color_override(key, Color.TRANSPARENT)
		clip_text = true
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(_hover)
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func _hover() -> void:
		if not disabled and visible and not has_focus():
			grab_focus()

	func _draw() -> void:
		var selected := has_focus() or fixed_selection or primary
		var action_color := UiTheme.YELLOW if button_pressed else accent
		var box := Rect2(0, 0, size.x - 5, size.y)
		if menu_index:
			if selected:
				UiTheme.slash(self, box.grow(1), UiTheme.PAPER, 7)
				UiTheme.slash(self, box, action_color, 7)
				UiTheme.slash(self, Rect2(-6, 0, 3, size.y), action_color, 7)
				UiTheme.slash(self, Rect2(size.x + 2, 0, 4, size.y), action_color, 7)
			var col := UiTheme.INK if selected else UiTheme.PAPER
			UiTheme.stamp(self, "%02d" % menu_index, Rect2(12, 0, 14, size.y), 9, col if selected else UiTheme.DIM, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.headline())
			UiTheme.stamp(self, text, Rect2(32, 0, 80, size.y), 13 if selected else 11, col, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.heavy())
			UiTheme.stamp(self, sublabel, Rect2(size.x - 62, 0, 49, size.y), 8, col if selected else UiTheme.DIM, HORIZONTAL_ALIGNMENT_RIGHT, UiTheme.headline())
			return
		if has_focus():
			UiTheme.slash(self, box.grow(1), UiTheme.PAPER)
		var bg := action_color if primary or fixed_selection else (Color("#30506a") if selected else UiTheme.PANEL)
		UiTheme.slash(self, box, bg)
		var fg := UiTheme.INK if primary or fixed_selection else UiTheme.PAPER
		UiTheme.stamp(self, text, Rect2(4, 0, size.x - 8, size.y), label_size, fg, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.heavy())


static func choice(parent: Control, box: Rect2, title: String, cb: Callable) -> Choice:
	var b := Choice.new()
	b.text = title
	b.position = box.position
	b.pressed.connect(cb)
	parent.add_child(b)
	b.size = box.size
	return b


## The gameplay view and menu share the same 640 × 360 pixel grid and logical coordinates.
static func add_pixel_world(parent: Node) -> Node2D:
	var viewport := SubViewport.new()
	viewport.name = "PixelWorld"
	viewport.size = Vector2i(640, 360)
	viewport.disable_3d = true
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	parent.add_child(viewport)
	var canvas := Node2D.new()
	canvas.scale = Vector2.ONE * (4.0 / 3.0)
	viewport.add_child(canvas)
	var screen := Sprite2D.new()
	screen.name = "StageImage"
	screen.texture = viewport.get_texture()
	screen.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	screen.centered = false
	screen.scale = Vector2.ONE * 0.75
	parent.add_child(screen)
	return canvas


class IdlePose extends Sprite2D:
	var _clip: Dictionary
	var _meta: Dictionary
	var _time := 0.0
	var _grid_scale := 0.75

	func select(data: Dictionary, alternate: bool) -> void:
		var key := "alt_sheet" if alternate and data["assets"].has("alt_sheet") else "spritesheet"
		texture = load(str(data["assets"][key]))
		texture_filter = TEXTURE_FILTER_NEAREST
		centered = false
		region_enabled = true
		_meta = data["_meta"]
		_clip = _meta["animations"]["idle"]
		_time = 0
		_grid_scale = 0.75 if _clip.has("durations") else 1.0
		scale = Vector2.ONE * _grid_scale
		_process(0.0)

	func _process(dt: float) -> void:
		if _clip.is_empty():
			return
		_time += dt
		var slot := 0
		if _clip.has("durations"):
			slot = preload("res://src/render/pose_track.gd").slot_at(_clip, floori(_time * 60.0))
		else:
			slot = floori(_time * float(_clip["fps"])) % _clip["frames"].size()
		var index := int(_clip["frames"][slot])
		var cols := int(_meta["columns"])
		var w := int(_meta["frame_size"][0])
		var h := int(_meta["frame_size"][1])
		var anchor: Array = _clip["anchors"][slot] if _clip.has("anchors") else _meta["anchor"]
		region_rect = Rect2((index % cols) * w, floori(float(index) / cols) * h, w, h)
		offset = Vector2(float(anchor[0]) - w if flip_h else -float(anchor[0]), -float(anchor[1]))


class ArenaPreview extends Control:
	var stage: StageRenderer
	var actors: Array[IdlePose] = []
	var _canvas: Node2D
	var _clock := 0.0
	var _current_stage := ""

	func _ready() -> void:
		size = Vector2(480, 270)
		mouse_filter = MOUSE_FILTER_IGNORE
		z_index = -1
		_canvas = UiTheme.add_pixel_world(self)
		stage = StageRenderer.new()
		_canvas.add_child(stage)
		for i in 2:
			var actor := IdlePose.new()
			actor.flip_h = i == 1
			actor.z_index = 8
			_canvas.add_child(actor)
			actors.append(actor)

	func set_stage(data: Dictionary) -> void:
		if _current_stage != data["id"]:
			_current_stage = data["id"]
			stage.setup(data)
			for actor in actors:
				actor.position.y = float(data["bounds"]["floor_y"])

	func _process(dt: float) -> void:
		if not _current_stage.is_empty():
			_clock += dt
			stage.sync_from_state(null, sin(_clock * 0.38) * 28.0, dt)
