class_name UiTheme
extends RefCounted
## Shared UI theme using crisp pixel-styled SystemFont with CJK fallback (Windows & Android safe).

const PIXEL_FONT_OVERSAMPLING: float = 1.65

static var _cached_theme: Theme = null
static var _cached_font: SystemFont = null


static func get_font() -> Font:
	if _cached_font == null:
		_cached_font = SystemFont.new()
		_cached_font.font_names = PackedStringArray([
			"Microsoft YaHei UI",
			"Microsoft YaHei",
			"SimHei",
			"Noto Sans CJK SC",
			"PingFang SC",
			"Arial",
		])
		_cached_font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		_cached_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		_cached_font.hinting = TextServer.HINTING_NORMAL
		_cached_font.allow_system_fallback = true
		_cached_font.oversampling = PIXEL_FONT_OVERSAMPLING
	return _cached_font


static func apply_text_outline(
	lbl: Label,
	outline_size: int = 1,
	outline_color: Color = Color(0.04, 0.03, 0.10, 0.92)
) -> void:
	lbl.add_theme_constant_override("outline_size", outline_size)
	lbl.add_theme_color_override("font_outline_color", outline_color)


static func get_theme() -> Theme:
	if _cached_theme != null:
		return _cached_theme
	var t := Theme.new()
	var font := get_font()
	t.default_font = font
	t.default_font_size = 10

	var btn_norm := make_panel_style(Color(0.11, 0.09, 0.22, 0.92), Color(0.38, 0.34, 0.62, 1.0), 1, 2)
	var btn_hover := make_panel_style(Color(0.20, 0.16, 0.38, 0.98), Color(0.31, 0.95, 0.82, 1.0), 1, 2)
	var btn_press := make_panel_style(Color(0.08, 0.28, 0.28, 1.0), Color(0.95, 1.0, 0.98, 1.0), 1, 2)
	var btn_focus := make_panel_style(Color(0.18, 0.15, 0.35, 0.98), Color(1.0, 0.72, 0.32, 1.0), 1, 2)

	t.set_stylebox("normal", "Button", btn_norm)
	t.set_stylebox("hover", "Button", btn_hover)
	t.set_stylebox("pressed", "Button", btn_press)
	t.set_stylebox("focus", "Button", btn_focus)
	t.set_color("font_color", "Button", Color(0.94, 0.96, 1.0))
	t.set_color("font_hover_color", "Button", Color(0.31, 0.95, 0.82))
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color(1.0, 0.85, 0.45))

	t.set_color("font_color", "Label", Color(0.94, 0.95, 1.0))
	_cached_theme = t
	return t


static func make_panel_style(bg: Color, border: Color, border_w: int = 1, radius: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_w
	sb.border_width_right = border_w
	sb.border_width_top = border_w
	sb.border_width_bottom = border_w
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	return sb
