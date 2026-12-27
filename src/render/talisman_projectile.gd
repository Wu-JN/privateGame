class_name TalismanProjectile
extends Node2D
## Flying talisman VFX scene controller:
##   - Additive Nearest Sprite2D with pixel_dissolve.gdshader (black_cut)
##   - High-frequency subtle vertical flutter
##   - top_level = true Line2D tapering trail
##   - Trailing pixel sparks GPUParticles2D
##   - Dissolve burn-out on hit/clash/expire before queue_free()

@onready var _sprite: Sprite2D = $Sprite2D
@onready var _trail: Line2D = $Trail
@onready var _sparks: GPUParticles2D = $Sparks

var _material: ShaderMaterial
var _base_pos: Vector2 = Vector2.ZERO
var _time: float = 0.0
var _dissolving: bool = false
var _dissolve_t: float = 0.0
var _dissolve_dur: float = 0.24
var _trail_points: PackedVector2Array = PackedVector2Array()
const MAX_TRAIL := 12


func _ready() -> void:
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var shader: Shader = load("res://src/render/pixel_dissolve.gdshader")
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter("dissolve_amount", 0.0)
	_material.set_shader_parameter("black_cut", 0.08)
	_material.set_shader_parameter("pixel_size", 2.0)
	_material.set_shader_parameter("burn_color", Color(1.0, 0.48, 0.12, 1.0))
	_sprite.material = _material

	_trail.top_level = true
	_trail.z_index = -1
	var w_curve := Curve.new()
	w_curve.add_point(Vector2(0.0, 0.15))
	w_curve.add_point(Vector2(1.0, 1.0))
	_trail.width_curve = w_curve
	_trail.width = 7.0
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.30, 0.10, 0.0))
	grad.set_color(1, Color(1.0, 0.85, 0.30, 0.90))
	_trail.gradient = grad
	var t_mat := CanvasItemMaterial.new()
	t_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_trail.material = t_mat

	# Build crisp 2x2 pixel spark texture & particle material
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	_sparks.texture = ImageTexture.create_from_image(img)
	_sparks.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(-1, 0, 0)
	pm.spread = 35.0
	pm.initial_velocity_min = 12.0
	pm.initial_velocity_max = 38.0
	pm.gravity = Vector3(0, 48, 0)
	pm.color = Color(1.0, 0.78, 0.25, 1.0)
	_sparks.process_material = pm
	_sparks.emitting = true


func setup(tex_path: String, facing_dir: float, visual_scale: float, start_pos: Vector2) -> bool:
	if tex_path.is_empty() or not ResourceLoader.exists(tex_path):
		var msg := "[TalismanProjectile] Missing texture: '%s'" % tex_path
		push_error(msg)
		printerr(msg)
		return false
	var tex: Texture2D = load(tex_path)
	if tex == null:
		var msg := "[TalismanProjectile] Failed to load texture: '%s'" % tex_path
		push_error(msg)
		printerr(msg)
		return false
	_sprite.texture = tex
	_sprite.flip_h = (facing_dir < 0.0)
	_sprite.scale = Vector2(visual_scale, visual_scale)
	_base_pos = start_pos
	global_position = start_pos
	if _sparks.process_material is ParticleProcessMaterial:
		(_sparks.process_material as ParticleProcessMaterial).direction = Vector3(-signf(facing_dir), 0, 0)
	_trail_points.clear()
	_trail_points.append(start_pos)
	_trail.points = _trail_points
	return true


func sync_world_pos(pos: Vector2) -> void:
	if _dissolving:
		return
	_base_pos = pos


func trigger_dissolve() -> void:
	if _dissolving:
		return
	_dissolving = true
	_dissolve_t = 0.0
	_sparks.emitting = false


func _process(delta: float) -> void:
	_time += delta
	if _dissolving:
		_dissolve_t += delta
		var frac := clampf(_dissolve_t / _dissolve_dur, 0.0, 1.0)
		_material.set_shader_parameter("dissolve_amount", frac)
		_trail.modulate.a = 1.0 - frac
		if _dissolve_t >= _dissolve_dur:
			queue_free()
		return

	# High-frequency slight vertical flutter
	var flutter := sin(_time * 42.0) * 1.8
	global_position = _base_pos + Vector2(0.0, flutter)
	_trail_points.append(global_position)
	while _trail_points.size() > MAX_TRAIL:
		_trail_points.remove_at(0)
	_trail.points = _trail_points
