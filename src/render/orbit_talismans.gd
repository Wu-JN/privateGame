class_name OrbitTalismans
extends Node2D
## Pure presentation component rendering N talismans orbiting a fighter in an ellipse.
## Front/back z_index, scale, and alpha differentiate depth cleanly.
## When consume_front_talisman() is called, the front-most visible talisman hides
## and re-manifests after respawn_delay using pixel_dissolve.gdshader.

var _sprites: Array[Sprite2D] = []
var _materials: Array[ShaderMaterial] = []
var _states: Array[Dictionary] = [] # { state: "visible"|"hidden"|"dissolve_in", timer: float }
var _count: int = 6
var _rx: float = 26.0
var _ry: float = 8.5
var _center_y: float = -32.0
var _speed: float = 1.85
var _respawn_delay: float = 0.6
var _dissolve_dur: float = 0.35
var _scale_front: float = 0.34
var _scale_back: float = 0.22
var _phase: float = 0.0
var _configured: bool = false


func setup(cfg: Dictionary) -> bool:
	_clear_children()
	_configured = false
	if not bool(cfg.get("enabled", false)):
		visible = false
		return true

	var tex_path := str(cfg.get("texture", ""))
	if tex_path.is_empty() or not ResourceLoader.exists(tex_path):
		var msg := "[OrbitTalismans] Missing talisman texture: '%s' (presentation.orbit_talismans.texture)" % tex_path
		push_error(msg)
		printerr(msg)
		visible = false
		return false

	var tex: Texture2D = load(tex_path)
	if tex == null:
		var msg := "[OrbitTalismans] Failed to load texture resource: %s" % tex_path
		push_error(msg)
		printerr(msg)
		visible = false
		return false

	_count = maxi(1, int(cfg.get("count", 6)))
	_rx = float(cfg.get("radius_x", 26.0))
	_ry = float(cfg.get("radius_y", 8.5))
	_center_y = float(cfg.get("center_offset_y", -32.0))
	_speed = float(cfg.get("angular_speed", 1.85))
	_respawn_delay = float(cfg.get("respawn_delay", 0.6))
	_dissolve_dur = maxf(0.05, float(cfg.get("dissolve_duration", 0.35)))
	_scale_front = float(cfg.get("scale_front", 0.34))
	_scale_back = float(cfg.get("scale_back", 0.22))

	var shader: Shader = load("res://src/render/pixel_dissolve.gdshader")
	for _i in range(_count):
		var sp := Sprite2D.new()
		sp.texture = tex
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("dissolve_amount", 0.0)
		mat.set_shader_parameter("black_cut", 0.08)
		mat.set_shader_parameter("pixel_size", 2.0)
		mat.set_shader_parameter("burn_color", Color(1.0, 0.72, 0.18, 1.0))
		sp.material = mat
		add_child(sp)
		_sprites.append(sp)
		_materials.append(mat)
		_states.append({"state": "visible", "timer": 0.0})

	_configured = true
	visible = true
	_update_orbit(0.0)
	return true


func consume_front_talisman() -> void:
	if not _configured or _sprites.is_empty():
		return
	var best_idx := -1
	var best_depth := -999.0
	for i in range(_count):
		if str(_states[i]["state"]) != "visible":
			continue
		var angle := _phase + float(i) * TAU / float(_count)
		var depth := sin(angle) # +1 is closest to camera
		if depth > best_depth:
			best_depth = depth
			best_idx = i
	if best_idx >= 0:
		_states[best_idx]["state"] = "hidden"
		_states[best_idx]["timer"] = _respawn_delay
		_sprites[best_idx].visible = false


func tick(dt: float) -> void:
	if not _configured:
		return
	_phase += _speed * dt
	_update_orbit(dt)


func _update_orbit(dt: float) -> void:
	for i in range(_count):
		var st := _states[i]
		var sp := _sprites[i]
		var mat := _materials[i]

		var angle := _phase + float(i) * TAU / float(_count)
		var depth := (sin(angle) + 1.0) * 0.5 # 0 = back, 1 = front
		sp.position = Vector2(cos(angle) * _rx, _center_y + sin(angle) * _ry)
		sp.z_index = 2 if sin(angle) >= 0.0 else -2
		var sc := lerpf(_scale_back, _scale_front, depth)
		sp.scale = Vector2(sc, sc)
		var alpha := lerpf(0.48, 0.96, depth)
		mat.set_shader_parameter("tint_alpha", alpha)
		# Gentle tilt following orbit direction
		sp.rotation = cos(angle) * 0.14

		var mode := str(st["state"])
		if mode == "hidden":
			st["timer"] = float(st["timer"]) - dt
			if float(st["timer"]) <= 0.0:
				st["state"] = "dissolve_in"
				st["timer"] = _dissolve_dur
				sp.visible = true
				mat.set_shader_parameter("dissolve_amount", 1.0)
		elif mode == "dissolve_in":
			st["timer"] = float(st["timer"]) - dt
			var frac := clampf(float(st["timer"]) / _dissolve_dur, 0.0, 1.0)
			mat.set_shader_parameter("dissolve_amount", frac)
			if float(st["timer"]) <= 0.0:
				st["state"] = "visible"
				mat.set_shader_parameter("dissolve_amount", 0.0)


func _clear_children() -> void:
	for sp in _sprites:
		if is_instance_valid(sp):
			sp.queue_free()
	_sprites.clear()
	_materials.clear()
	_states.clear()
