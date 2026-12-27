class_name CinnabarSealVfx
extends Node2D
## Giant vermilion seal sky-slam VFX:
##   1. Fast downward plunge (0.13s)
##   2. Squash & elastic rebound on impact + shockwave_ring.gdshader ground ring
##   3. Dual pixel particles: dark vermilion ink dots + fiery golden sparks
##   4. Burns away cleanly via pixel_dissolve.gdshader (black_cut)

var _seal: Sprite2D
var _seal_mat: ShaderMaterial
var _ring: ColorRect
var _ring_mat: ShaderMaterial
var _ink_particles: GPUParticles2D
var _fire_particles: GPUParticles2D

var _time: float = 0.0
var _duration: float = 0.92
var _base_scale: float = 1.05
var _impact_triggered: bool = false
var _ground_y_local: float = 0.0
const DROP_TIME := 0.13
const HOLD_END := 0.56


func setup(tex_path: String, p_duration: float, p_scale: float, ground_offset_y: float = 24.0) -> bool:
	if tex_path.is_empty() or not ResourceLoader.exists(tex_path):
		var msg := "[CinnabarSealVfx] Missing texture: '%s'" % tex_path
		push_error(msg)
		printerr(msg)
		return false
	var tex: Texture2D = load(tex_path)
	if tex == null:
		return false
	_duration = maxf(0.65, p_duration)
	_base_scale = p_scale
	_ground_y_local = ground_offset_y

	# Expanding ground shockwave ring using shockwave_ring.gdshader
	_ring = ColorRect.new()
	_ring.size = Vector2(150, 56)
	_ring.position = Vector2(-75, _ground_y_local - 28)
	_ring.visible = false
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = load("res://src/render/shockwave_ring.gdshader")
	_ring_mat.set_shader_parameter("progress", 0.0)
	_ring_mat.set_shader_parameter("ring_color", Color(1.0, 0.36, 0.18, 1.0))
	_ring.material = _ring_mat
	add_child(_ring)

	# Giant seal sprite
	_seal = Sprite2D.new()
	_seal.texture = tex
	_seal.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_seal.position = Vector2(0, -140)
	_seal.scale = Vector2(_base_scale * 0.85, _base_scale * 1.15)
	_seal_mat = ShaderMaterial.new()
	_seal_mat.shader = load("res://src/render/pixel_dissolve.gdshader")
	_seal_mat.set_shader_parameter("black_cut", 0.08)
	_seal_mat.set_shader_parameter("dissolve_amount", 0.0)
	_seal_mat.set_shader_parameter("burn_color", Color(1.0, 0.42, 0.12, 1.0))
	_seal.material = _seal_mat
	add_child(_seal)

	# Dual pixel particle bursts (ink dots + fire sparks)
	var px_img := Image.create(3, 3, false, Image.FORMAT_RGBA8)
	px_img.fill(Color.WHITE)
	var px_tex := ImageTexture.create_from_image(px_img)

	_ink_particles = GPUParticles2D.new()
	_ink_particles.one_shot = true
	_ink_particles.explosiveness = 0.92
	_ink_particles.emitting = false
	_ink_particles.amount = 22
	_ink_particles.lifetime = 0.55
	_ink_particles.texture = px_tex
	_ink_particles.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_ink_particles.position = Vector2(0, _ground_y_local - 4)
	var ink_pm := ParticleProcessMaterial.new()
	ink_pm.direction = Vector3(0, -1, 0)
	ink_pm.spread = 78.0
	ink_pm.initial_velocity_min = 65.0
	ink_pm.initial_velocity_max = 155.0
	ink_pm.gravity = Vector3(0, 320, 0)
	ink_pm.color = Color(0.55, 0.06, 0.06, 0.95)
	_ink_particles.process_material = ink_pm
	add_child(_ink_particles)

	_fire_particles = GPUParticles2D.new()
	_fire_particles.one_shot = true
	_fire_particles.explosiveness = 0.95
	_fire_particles.emitting = false
	_fire_particles.amount = 28
	_fire_particles.lifetime = 0.45
	_fire_particles.texture = px_tex
	_fire_particles.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_fire_particles.position = Vector2(0, _ground_y_local - 4)
	var fire_pm := ParticleProcessMaterial.new()
	fire_pm.direction = Vector3(0, -1, 0)
	fire_pm.spread = 85.0
	fire_pm.initial_velocity_min = 85.0
	fire_pm.initial_velocity_max = 190.0
	fire_pm.gravity = Vector3(0, 180, 0)
	fire_pm.color = Color(1.0, 0.72, 0.22, 1.0)
	_fire_particles.process_material = fire_pm
	add_child(_fire_particles)
	return true


func _process(delta: float) -> void:
	_time += delta
	if _time < DROP_TIME:
		var t := _time / DROP_TIME
		var ease_t := t * t
		_seal.position.y = lerpf(-140.0, 0.0, ease_t)
		_seal.scale = Vector2(_base_scale * 0.85, _base_scale * 1.18)
	else:
		if not _impact_triggered:
			_impact_triggered = true
			_seal.position.y = 0.0
			_ring.visible = true
			_ink_particles.emitting = true
			_fire_particles.emitting = true

		var post_t := _time - DROP_TIME
		# Squash & elastic rebound
		if post_t < 0.22:
			var f := post_t / 0.22
			var bounce := sin(f * PI * 2.5) * exp(-f * 4.5)
			_seal.scale = Vector2(_base_scale * (1.0 + 0.36 * (1.0 - f) - bounce * 0.18), _base_scale * (1.0 - 0.34 * (1.0 - f) + bounce * 0.20))
		else:
			_seal.scale = Vector2(_base_scale, _base_scale)

		# Shockwave ring expansion
		var ring_prog := clampf(post_t / 0.42, 0.0, 1.0)
		_ring_mat.set_shader_parameter("progress", ring_prog)
		if ring_prog >= 1.0:
			_ring.visible = false

		# Burn-out dissolve
		if _time > HOLD_END:
			var d_frac := clampf((_time - HOLD_END) / maxf(0.05, _duration - HOLD_END), 0.0, 1.0)
			_seal_mat.set_shader_parameter("dissolve_amount", d_frac)

	if _time >= _duration:
		queue_free()
