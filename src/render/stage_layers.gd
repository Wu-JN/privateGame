extends Node2D
## Data-driven stage player. All artwork and positions within this node are native pixels.
## The simulation supplies interaction results. No progress is awarded by this renderer.

const UNIT := 4.0 / 3.0
const WIDTH := 800
const FRAMES := 12
const VIEW := Rect2(-24, -98, 848, 484)

var _stage: Dictionary
var _textures: Dictionary = {}
var _clock := 0.0
var _camera := 0.0
var _state: BattleState


func setup(data: Dictionary) -> void:
	_stage = data
	_state = null
	_clock = 0.0
	_camera = 0.0
	_textures.clear()
	for layer: Dictionary in data["layers"]:
		var key: String = layer["key"]
		if _textures.has(key):
			continue
		var path := str(data["assets"][key])
		var texture := load(path) as Texture2D
		if texture == null:
			push_error("[StageRenderer] %s assets.%s cannot load %s" % [data["id"], key, path])
			visible = false
			return
		_textures[key] = texture
	queue_redraw()


func sync_from_state(state: BattleState, camera: float, dt: float) -> void:
	_clock += dt
	_camera = camera * UNIT
	_state = state
	queue_redraw()


func _draw() -> void:
	if _stage.is_empty():
		return
	for layer: Dictionary in _stage["layers"]:
		var tex: Texture2D = _textures[layer["key"]]
		var xy := Vector2(
			roundf(float(layer.get("x", 0)) + _camera * (1.0 - float(layer.get("parallax", 1)))),
			float(layer.get("y", 0))
		)
		var speed := float(layer.get("speed", 0))
		match layer["mode"]:
			"still":
				draw_texture(tex, xy)
			"scroll":
				var width := tex.get_width()
				xy.x = floorf(fposmod(xy.x - speed * _clock + 16, width)) - 16 - width
				while xy.x < WIDTH + 16:
					draw_texture(tex, xy)
					xy.x += width
			"spin", "steam", "pour":
				var mode: String = layer["mode"]
				var size := Vector2(tex.get_width() / float(FRAMES), tex.get_height())
				var frame := posmod(floori(_clock * speed + float(layer.get("x", 0)) * 0.03), FRAMES)
				if mode == "spin":
					xy -= size * 0.5
				elif mode == "steam":
					xy -= Vector2(size.x * 0.5, size.y)
				draw_texture_rect_region(tex, Rect2(xy.round(), size), Rect2(Vector2(frame * size.x, 0), size))
			"swing":
				_draw_hoist(tex, xy, speed)
			"pulse":
				draw_texture(tex, xy, Color(1, 1, 1, 0.65 + sin(_clock * speed) * 0.35))
			"bumper":
				_draw_bumper(tex, true)
				_draw_bumper(tex, false)
	if _stage.has("tunnel_period"):
		_draw_tunnel(float(_stage["tunnel_period"]))
	if _stage.has("control_zone") and (_state == null or _state.stage_mechanics):
		_draw_zone()


func _draw_hoist(tex: Texture2D, anchor: Vector2, speed: float) -> void:
	# Two suspension cables trace a slow pendulum as the crane winch lifts the load.
	var t := _clock * speed
	var angle := 0.08 * sin(t * 2.0)
	var sling := (Vector2.DOWN.rotated(angle) * (65.0 + 14.0 * sin(t))).round()
	for side in [-1, 1]:
		var p := anchor + Vector2(side * 3, 0)
		draw_line(p, p + sling, Color("120f23"), 1)
	draw_texture(tex, (anchor + sling - Vector2(tex.get_width() * 0.5, 0)).round())


func _draw_bumper(tex: Texture2D, left: bool) -> void:
	var bounds: Dictionary = _stage["bounds"]
	var wall_x := roundf(float(bounds["left" if left else "right"]) * UNIT)
	var y := roundf(float(bounds["floor_y"]) * UNIT)
	var flash := 0.0
	var enabled := _state == null or _state.stage_mechanics
	if _state != null and enabled:
		flash = float(_state.wall_flash_left if left else _state.wall_flash_right) / 18.0
	var dir := 1.0 if left else -1.0
	var dent := roundf(8.0 * flash * flash)
	var edge := Vector2(wall_x - dir * (10.0 + dent), y)
	draw_set_transform(edge, 0, Vector2(dir, 1.0))
	draw_texture(tex, Vector2(-tex.get_width(), -tex.get_height()))
	if enabled:
		var lamp := Color("a3ffec").lerp(Color.WHITE, flash)
		for k in range(3):
			var bar := Rect2(-8, -52 + k * 6, 5, 3)
			draw_rect(bar.grow(2), Color(0.27, 1, 0.84, 0.18 + 0.24 * flash))
			draw_rect(bar, lamp)
		if flash > 0:
			# Short steel spall, never more than a few pixels across the fighter.
			for k in range(13):
				var travel := 1.0 - flash
				var vx := float((k * 19) % 38 - 10)
				var vy := float((k * 37) % 65 + 12)
				var p := Vector2(vx * travel, -45.0 - vy * travel + 21.0 * travel * travel)
				var tip := Vector2(0.0, -45) + (p - Vector2(0, -45)) * 0.83
				draw_line(tip.round(), p.round(), Color(1, 0.87, 0.56, flash), 2)
			draw_rect(Rect2(-4, -64, 5, 56), Color(1, 1, 1, flash))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)


func _draw_tunnel(period: float) -> void:
	# A short viaduct shadow sweeps over the carriage. Keep the combat plane readable.
	var phase := fmod(_clock + period * 0.45, period)
	if phase > 2.0:
		return
	var shade := minf(1.0, minf(phase, 2.0 - phase) * 4.0)
	draw_rect(VIEW, Color(0.07, 0.10, 0.22, shade * 0.34))
	for n in range(4):
		var x := roundf(WIDTH + 50.0 - phase * 900.0 + n * 325.0)
		if x < -144 or x > WIDTH + 20:
			continue
		var pts := PackedVector2Array([Vector2(x, -98), Vector2(x + 44, -98),
			Vector2(x + 122, 386), Vector2(x + 78, 386)])
		draw_colored_polygon(pts, Color(0.09, 0.14, 0.26, 0.14 * shade))


func _draw_zone() -> void:
	var cfg: Dictionary = _stage["control_zone"]
	var zone := _state.zone if _state != null else {}
	var phase := str(zone.get("phase", "idle"))
	var owner := int(zone.get("owner", -1))
	var progress := float(zone.get("progress", 0)) / float(cfg["capture_frames"])
	var active := phase == "active"
	var claimed := phase == "claimed"
	var warning := phase == "warning"
	var x := roundf(float(cfg["x"]) * UNIT)
	var y := roundf(float(_stage["bounds"]["floor_y"]) * UNIT)
	var hw := roundf(float(cfg["width"]) * UNIT * 0.5)
	var dark := Color("101324")
	var paint := Color("3e455b")
	var pulse := 0.72 + 0.25 * sin(15.0 * _clock)
	if warning:
		paint = Color("cc4818").lerp(Color("ffde68"), pulse)
	elif active or claimed:
		paint = Color("82fff2") if owner == 0 else Color("ff8d51") if owner == 1 else Color("ffe480")
	if claimed:
		progress = 1.0
	# Recessed lights align with the two edges of the actual capture zone.
	draw_rect(Rect2(x - hw - 2, y + 3, hw * 2 + 4, 7), dark)
	for i in range(16):
		var left := roundf(x - hw + i * hw / 8.0)
		var lit := minf(float(i) + 1.0, 16.0 - float(i)) / 8.0 <= progress
		var color := Color.WHITE if lit else paint
		draw_rect(Rect2(left, y + 5, 5, 3), color)
	if warning or active:
		for sign_x in [-1, 1]:
			var pos := Vector2(x + hw * sign_x, y)
			draw_rect(Rect2(pos - Vector2(1, 15), Vector2(2, 23)), paint)
			draw_rect(Rect2(pos.x - 4, y - 16, 8, 2), paint)
			for j in range(5):
				var rise := fposmod(_clock * 19.0 + 5.0 * j, 23.0)
				var spark := Vector2(pos.x - sign_x * (j * 11 + 3), y - floorf(rise))
				draw_rect(Rect2(spark, Vector2(2, 3)), Color(paint, 0.9 - rise / 27.0))
		draw_rect(Rect2(x - hw, y - 9, hw * 2, 18), Color(paint, pulse * 0.19))
	# Pressure dial in the deck fascia. It always sits below boots and hit effects.
	var center := Vector2(x, y + 34)
	draw_circle(center, 22.0, dark)
	draw_arc(center, 20, PI, TAU, 18, Color("ae7962"), 2)
	for tick in range(13):
		var angle := PI + float(tick) * PI / 12.0
		var d := Vector2.from_angle(angle)
		draw_line((center + d * 14.0).round(), (center + d * 18.0).round(), paint, 2)
	var tip := center + Vector2.from_angle(PI + 0.2 + (PI - 0.4) * progress) * 14.0
	draw_line(center, tip.round(), Color("f9e5bf"), 2.0)
	draw_circle(center, 3, paint)
