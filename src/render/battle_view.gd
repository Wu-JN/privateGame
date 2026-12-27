class_name BattleView
extends Node2D
## Orchestrates visual presentation of a battle: stage parallax, fighter renderers,
## VFX, damped screen shake, and dramatic super-freeze dim overlay.

var stage_renderer: StageRenderer
var fighter_renderers: Array[FighterRenderer] = []
var vfx_manager: VfxManager
var _dim_overlay: ColorRect
var _shake_amp: float = 0.0
var _shake_frames: int = 0
var _fx_profile: Dictionary = {}
var _rim_dir: Vector2 = Vector2(0.0, -1.0)
var _cam_offset_x: float = 0.0
var camera := preload("res://src/render/arena_camera.gd").new()


func _ready() -> void:
	stage_renderer = StageRenderer.new()
	add_child(stage_renderer)

	_dim_overlay = ColorRect.new()
	_dim_overlay.color = Color(0.03, 0.02, 0.08, 0.0)
	_dim_overlay.size = Vector2(480, 270)
	_dim_overlay.z_index = 4
	_dim_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim_overlay)

	for i in range(2):
		var fr := FighterRenderer.new()
		fr.z_index = 6 + i
		add_child(fr)
		fighter_renderers.append(fr)

	vfx_manager = VfxManager.new()
	vfx_manager.z_index = 10
	add_child(vfx_manager)


func setup(p1_data: Dictionary, p2_data: Dictionary, stage_data: Dictionary, fx_profile: Dictionary) -> void:
	_fx_profile = fx_profile
	var rim: Dictionary = stage_data.get("rim_light", {})
	_rim_dir = Vector2(float(rim.get("dir_x", 0.0)), float(rim.get("dir_y", -1.0)))
	var floor_y := float(stage_data["bounds"]["floor_y"])
	camera.setup(stage_data)
	_cam_offset_x = 0.0
	transform = Transform2D.IDENTITY
	stage_renderer.setup(stage_data)
	fighter_renderers[0].setup(p1_data, floor_y)
	fighter_renderers[1].setup(p2_data, floor_y, p1_data.id == p2_data.id)
	vfx_manager.setup(fx_profile)
	vfx_manager.clear_all()
	_shake_amp = 0.0
	_shake_frames = 0
	position = Vector2.ZERO


func process_events(events: Array[Dictionary]) -> void:
	vfx_manager.process_events(events)
	var hit_profiles: Dictionary = _fx_profile.get("hit_profiles", {})
	for ev in events:
		var etype := str(ev.get("type", ""))
		if etype == "hit":
			var strength := str(ev.get("strength", "light"))
			var prof: Dictionary = hit_profiles.get(strength, {})
			_trigger_shake(float(prof.get("shake_amp", 2.0)), int(prof.get("shake_frames", 6)))
		elif etype == "projectile_spawn":
			if bool(ev.get("consume_orbit", false)):
				var oidx := int(ev.get("owner_index", 0))
				if oidx >= 0 and oidx < fighter_renderers.size():
					fighter_renderers[oidx].consume_orbit_talisman()
		elif etype == "vfx":
			var kind := str(ev.get("kind", ""))
			var oidx := int(ev.get("owner_index", -1))
			if oidx >= 0 and oidx < fighter_renderers.size():
				if kind == "charge_talisman":
					fighter_renderers[oidx].trigger_charge_talisman(str(ev.get("texture", "")), float(ev.get("duration", 0.16)), float(ev.get("scale", 0.42)))
				elif kind == "sleeve_seal_flash":
					fighter_renderers[oidx].trigger_sleeve_flash(str(ev.get("texture", "")), float(ev.get("duration", 0.18)), float(ev.get("scale", 0.56)))
			if kind == "cinnabar_seal_slam":
				_trigger_shake(7.5, 16)
		elif etype == "wall_bounce":
			_trigger_shake(6.0, 14)
		elif etype == "guard_break":
			_trigger_shake(5.5, 10)
		elif etype == "hazard_blast":
			_trigger_shake(5.5, 12)
		elif etype == "round_over" and str(ev.get("reason", "")) == "KO":
			_trigger_shake(9.0, 22)


func sync_from_state(state: BattleState, dt: float) -> void:
	var x1 := state.fighters[0].x
	var x2 := state.fighters[1].x
	transform = camera.follow(x1, x2, dt)
	if camera.active and not state.cinematic.is_empty():
		var t := float(state.cinematic.frame)
		var remaining := float(state.cinematic.duration) - t
		var weight := smoothstep(0.0, 19.0, minf(t, remaining))
		var zoom := 1.0 + 0.23 * weight
		var half := 240.0 / zoom
		var focus := clampf((x1 + x2) * 0.5, half, camera.world_width - half)
		var tx := lerpf(position.x, 240.0 - focus * zoom, weight)
		var origin := Vector2(tx, state.floor_y * (1.0 - zoom))
		transform = Transform2D(0.0, Vector2.ONE * zoom, 0.0, (origin * camera.GRID).round() / camera.GRID)
	if camera.active:
		_cam_offset_x = camera.offset
	else:
		var target_offset := clampf(((x1 + x2) * 0.5 - 240.0) * 0.45, -40.0, 40.0)
		_cam_offset_x = lerpf(_cam_offset_x, target_offset, minf(1.0, dt * 8.0))

	stage_renderer.sync_from_state(state, _cam_offset_x, dt)
	for i in range(2):
		fighter_renderers[i].sync_from_state(state.fighters[i], state, _rim_dir, dt)
	vfx_manager.update_and_draw(state, dt)

	# Super-freeze dim backdrop behind fighters
	var target_dim := 0.58 if state.super_freeze_frames > 0 or not state.cinematic.is_empty() else 0.0
	_dim_overlay.color.a = lerpf(_dim_overlay.color.a, target_dim, minf(1.0, dt * 16.0))

	# Damped screen shake
	if _shake_frames > 0:
		_shake_frames -= 1
		position += Vector2(
			round(randf_range(-_shake_amp, _shake_amp)),
			round(randf_range(-_shake_amp, _shake_amp))
		)
		_shake_amp *= 0.88
	_dim_overlay.position = -position / scale
	_dim_overlay.size = Vector2(480, 270) / scale


func _trigger_shake(amp: float, frames: int) -> void:
	if amp >= _shake_amp or _shake_frames <= 0:
		_shake_amp = amp
		_shake_frames = frames
