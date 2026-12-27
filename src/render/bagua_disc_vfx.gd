class_name BaguaDiscVfx
extends Node2D
## Dual-layer counter-rotating Bagua disc VFX (Additive + pixel_dissolve black_cut).

var _outer: Sprite2D
var _inner: Sprite2D
var _mat_outer: ShaderMaterial
var _mat_inner: ShaderMaterial
var _time: float = 0.0
var _duration: float = 0.5


func setup(tex_path: String, p_duration: float, p_scale: float) -> bool:
	if tex_path.is_empty() or not ResourceLoader.exists(tex_path):
		var msg := "[BaguaDiscVfx] Missing texture: '%s'" % tex_path
		push_error(msg)
		printerr(msg)
		return false
	var tex: Texture2D = load(tex_path)
	if tex == null:
		return false
	_duration = maxf(0.15, p_duration)

	var shader: Shader = load("res://src/render/pixel_dissolve.gdshader")
	_outer = Sprite2D.new()
	_outer.texture = tex
	_outer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_outer.scale = Vector2(p_scale, p_scale)
	_mat_outer = ShaderMaterial.new()
	_mat_outer.shader = shader
	_mat_outer.set_shader_parameter("black_cut", 0.08)
	_mat_outer.set_shader_parameter("dissolve_amount", 0.0)
	_mat_outer.set_shader_parameter("burn_color", Color(1.0, 0.85, 0.35, 1.0))
	_outer.material = _mat_outer
	add_child(_outer)

	_inner = Sprite2D.new()
	_inner.texture = tex
	_inner.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_inner.scale = Vector2(p_scale * 0.58, p_scale * 0.58)
	_mat_inner = ShaderMaterial.new()
	_mat_inner.shader = shader
	_mat_inner.set_shader_parameter("black_cut", 0.08)
	_mat_inner.set_shader_parameter("dissolve_amount", 0.0)
	_mat_inner.set_shader_parameter("burn_color", Color(0.35, 0.95, 0.88, 1.0))
	_inner.material = _mat_inner
	add_child(_inner)
	return true


func _process(delta: float) -> void:
	_time += delta
	if _outer != null:
		_outer.rotation += delta * 6.5
	if _inner != null:
		_inner.rotation -= delta * 10.5

	var fade_start := _duration * 0.62
	if _time > fade_start:
		var frac := clampf((_time - fade_start) / maxf(0.05, _duration - fade_start), 0.0, 1.0)
		if _mat_outer != null:
			_mat_outer.set_shader_parameter("dissolve_amount", frac)
		if _mat_inner != null:
			_mat_inner.set_shader_parameter("dissolve_amount", frac)

	if _time >= _duration:
		queue_free()
