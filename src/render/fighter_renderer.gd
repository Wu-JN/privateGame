class_name FighterRenderer
extends Node2D
## Renders a fighter's pixel spritesheet using meta.json & unified_character.gdshader.
## Timeline clips use authored poses. Legacy sheets retain their phase-based playback.
const Track = preload("res://src/render/pose_track.gd")
var _timeline := false

var _sprite: Sprite2D
var _shadow: Polygon2D
var _material: ShaderMaterial
var _ghosts_layer: Node2D
var _ghost_pool: Array[Sprite2D] = []
var _ghost_data: Array[Dictionary] = []
var _ghost_spawn_timer: float = 0.0
var _meta: Dictionary = {}
var _moves: Dictionary = {}
var _cast_points: Dictionary = {}
var _primary_color: Color = Color.WHITE
var _frame_w: int = 64
var _frame_h: int = 64
var _anchor: Vector2 = Vector2(32, 60)
var _cols: int = 8
var _animations: Dictionary = {}
var _last_y: float = 236.0
var _was_grounded: bool = true
var _squash_timer: float = 0.0
var _jitter_toggle: int = 0
var _facing: int = 1

var cast_point: Marker2D
var _orbit_talismans: OrbitTalismans
var _charge_sprite: Sprite2D
var _charge_mat: ShaderMaterial
var _charge_timer: float = 0.0
var _charge_time: float = 0.0
var _flash_sprite: Sprite2D
var _flash_mat: ShaderMaterial
var _flash_timer: float = 0.0
var _flash_dur: float = 0.16
var _cast_sparks: GPUParticles2D


func _ready() -> void:
	_shadow = Polygon2D.new()
	var pts := PackedVector2Array()
	for i in range(12):
		var a := float(i) * TAU / 12.0
		pts.append(Vector2(cos(a) * 14.0, sin(a) * 3.5))
	_shadow.polygon = pts
	_shadow.color = Color(0.03, 0.02, 0.07, 0.52)
	add_child(_shadow)

	_ghosts_layer = Node2D.new()
	_ghosts_layer.z_as_relative = false
	_ghosts_layer.z_index = 5
	add_child(_ghosts_layer)

	for _i in range(4):
		var g := Sprite2D.new()
		g.centered = false
		g.region_enabled = true
		g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		g.visible = false
		_ghosts_layer.add_child(g)
		_ghost_pool.append(g)
		_ghost_data.append({"life": 0.0, "max_life": 0.14})

	_sprite = Sprite2D.new()
	_sprite.centered = false
	_sprite.region_enabled = true
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var shader: Shader = load("res://src/render/unified_character.gdshader")
	_material = ShaderMaterial.new()
	_material.shader = shader
	_sprite.material = _material
	add_child(_sprite)

	_orbit_talismans = OrbitTalismans.new()
	add_child(_orbit_talismans)

	cast_point = Marker2D.new()
	cast_point.name = "CastPoint"
	cast_point.z_index = 4
	add_child(cast_point)

	var dissolve_shader: Shader = load("res://src/render/pixel_dissolve.gdshader")
	_charge_sprite = Sprite2D.new()
	_charge_sprite.visible = false
	_charge_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_charge_mat = ShaderMaterial.new()
	_charge_mat.shader = dissolve_shader
	_charge_mat.set_shader_parameter("black_cut", 0.08)
	_charge_mat.set_shader_parameter("dissolve_amount", 0.0)
	_charge_sprite.material = _charge_mat
	cast_point.add_child(_charge_sprite)

	_flash_sprite = Sprite2D.new()
	_flash_sprite.visible = false
	_flash_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_flash_mat = ShaderMaterial.new()
	_flash_mat.shader = dissolve_shader
	_flash_mat.set_shader_parameter("black_cut", 0.08)
	_flash_mat.set_shader_parameter("dissolve_amount", 0.0)
	_flash_sprite.material = _flash_mat
	cast_point.add_child(_flash_sprite)

	var px_img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	px_img.fill(Color.WHITE)
	_cast_sparks = GPUParticles2D.new()
	_cast_sparks.one_shot = true
	_cast_sparks.explosiveness = 0.9
	_cast_sparks.emitting = false
	_cast_sparks.amount = 10
	_cast_sparks.lifetime = 0.28
	_cast_sparks.texture = ImageTexture.create_from_image(px_img)
	_cast_sparks.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var sp_pm := ParticleProcessMaterial.new()
	sp_pm.spread = 180.0
	sp_pm.initial_velocity_min = 24.0
	sp_pm.initial_velocity_max = 68.0
	sp_pm.gravity = Vector3(0, 80, 0)
	sp_pm.color = Color(1.0, 0.84, 0.30, 1.0)
	_cast_sparks.process_material = sp_pm
	cast_point.add_child(_cast_sparks)


func setup(fighter_data: Dictionary, floor_y: float, alternate := false) -> void:
	var assets: Dictionary = fighter_data["assets"]
	_timeline = int(fighter_data.get("format_version", 2)) >= 3
	var sheet := "alt_sheet" if alternate and assets.has("alt_sheet") else "spritesheet"
	var tex: Texture2D = load(str(assets[sheet]))
	_sprite.texture = tex
	for g in _ghost_pool:
		g.texture = tex
		g.visible = false
	for gd in _ghost_data:
		gd["life"] = 0.0
	_meta = fighter_data.get("_meta", {})
	_moves = fighter_data.get("moves", {})
	_cast_points = fighter_data.get("cast_points", {})
	_primary_color = Color.html(str(fighter_data.get("color_primary", "#7be0ff")))
	var fs: Array = _meta.get("frame_size", [64, 64])
	_frame_w = int(fs[0])
	_frame_h = int(fs[1])
	var anc: Array = _meta.get("pivot", _meta.get("anchor", [32, 60]))
	_anchor = Vector2(float(anc[0]), float(anc[1]))
	_cols = int(_meta.get("columns", 8))
	_animations = _meta.get("animations", {})
	var outline_w := float(_meta.get("shader_outline_width", 1.0))
	_material.set_shader_parameter("outline_width", outline_w)
	var pres: Dictionary = fighter_data.get("presentation", {})
	_orbit_talismans.setup(pres.get("orbit_talismans", {}))
	_charge_sprite.visible = false
	_charge_timer = 0.0
	_flash_sprite.visible = false
	_flash_timer = 0.0
	_last_y = floor_y
	_was_grounded = true
	_squash_timer = 0.0
	_ghost_spawn_timer = 0.0
	_update_region(0)


func consume_orbit_talisman() -> void:
	if _orbit_talismans != null:
		_orbit_talismans.consume_front_talisman()


func trigger_charge_talisman(tex_path: String, duration: float, p_scale: float) -> void:
	if tex_path.is_empty() or not ResourceLoader.exists(tex_path):
		var msg := "[FighterRenderer] Missing charge_talisman texture: '%s'" % tex_path
		push_error(msg)
		printerr(msg)
		return
	_charge_sprite.texture = load(tex_path)
	_charge_sprite.scale = Vector2(p_scale, p_scale)
	_charge_sprite.visible = true
	_charge_timer = maxf(0.08, duration)
	_charge_time = 0.0
	_charge_mat.set_shader_parameter("dissolve_amount", 0.0)


func trigger_sleeve_flash(tex_path: String, duration: float, p_scale: float) -> void:
	if tex_path.is_empty() or not ResourceLoader.exists(tex_path):
		var msg := "[FighterRenderer] Missing sleeve_seal_flash texture: '%s'" % tex_path
		push_error(msg)
		printerr(msg)
		return
	_flash_sprite.texture = load(tex_path)
	_flash_sprite.scale = Vector2(p_scale, p_scale)
	_flash_sprite.visible = true
	_flash_dur = maxf(0.08, duration)
	_flash_timer = _flash_dur
	_flash_mat.set_shader_parameter("dissolve_amount", 0.0)
	_cast_sparks.restart()
	_cast_sparks.emitting = true


func sync_from_state(
	f: BattleState.FighterState,
	stage_state: BattleState,
	rim_dir: Vector2,
	dt: float
) -> void:
	position = Vector2(f.x, f.y) if _timeline else Vector2(round(f.x), round(f.y))
	# Retain ghost positions in battle coordinates while the parent camera moves.
	_ghosts_layer.position = -position

	# Shadow stays anchored on floor
	var height := maxf(0.0, stage_state.floor_y - f.y)
	_shadow.position = Vector2(0.0, height)
	var sh_scale := clampf(1.0 - height / 220.0, 0.45, 1.0)
	_shadow.scale = Vector2(sh_scale, sh_scale)

	_sprite.flip_h = f.facing < 0
	_facing = f.facing
	if _timeline:
		var clip: Dictionary = _animations[f.anim_name]
		var slot := Track.slot_at(clip, f.anim_frame)
		_update_region(int(clip.frames[slot]))
		_anchor = Track.point(clip.anchors[slot])
		_sprite.scale = Vector2.ONE * 0.75
		_sprite.rotation = 0.0
		var tip := (Track.point(clip.sockets[slot]) - _anchor) * 0.75
		cast_point.position = Vector2(tip.x * f.facing, tip.y)
	else:
		_apply_legacy_pose(f, dt)
	_orbit_talismans.tick(dt)
	if _charge_timer > 0.0:
		_charge_timer -= dt
		_charge_time += dt
		_charge_sprite.position = Vector2(sin(_charge_time * 58.0) * 1.1, cos(_charge_time * 72.0) * 0.9)
		_charge_sprite.flip_h = _sprite.flip_h
		if _charge_timer <= 0.0 or f.action != BattleState.FighterAction.ATTACK:
			_charge_sprite.visible = false
			_charge_timer = 0.0
	if _flash_timer > 0.0:
		_flash_timer -= dt
		var f_frac := 1.0 - clampf(_flash_timer / _flash_dur, 0.0, 1.0)
		_flash_mat.set_shader_parameter("dissolve_amount", f_frac * 0.85)
		var f_sc := _flash_sprite.scale.x * (1.0 + dt * 2.4)
		_flash_sprite.scale = Vector2(minf(f_sc, 1.1), minf(f_sc, 1.1))
		if _flash_timer <= 0.0:
			_flash_sprite.visible = false
	var anchor_x := (float(_frame_w) - _anchor.x) if _sprite.flip_h else _anchor.x
	var jitter_x := 0.0
	if not _timeline and stage_state.hitstop_frames > 0 and (f.action == BattleState.FighterAction.HITSTUN or f.action == BattleState.FighterAction.BLOCKSTUN):
		_jitter_toggle = 1 - _jitter_toggle
		jitter_x = 2.0 if _jitter_toggle == 0 else -2.0
	_sprite.position = Vector2(-anchor_x * _sprite.scale.x + jitter_x, -_anchor.y * _sprite.scale.y)

	# Wakeup invincibility flicker
	if f.action == BattleState.FighterAction.WAKEUP and (f.state_frame % 4) < 2:
		_sprite.modulate.a = 0.55
	else:
		_sprite.modulate.a = 1.0

	# Drive unified shader parameters (flip-aware rim_dir.x)
	var eff_rim_dir := Vector2(-rim_dir.x if _sprite.flip_h else rim_dir.x, rim_dir.y)
	_material.set_shader_parameter("rim_color", Color.html(stage_state.stage_rim_color_hex))
	_material.set_shader_parameter("rim_strength", stage_state.stage_rim_strength)
	_material.set_shader_parameter("rim_dir", eff_rim_dir)

	var flash_amt := 0.85 if f.flash_frames > 0 else 0.0
	_material.set_shader_parameter("flash_amount", flash_amt)
	_material.set_shader_parameter("flash_color", Color.html(f.flash_color_hex))

	var aura_str := 0.0
	var aura_col := Color.WHITE
	if f.aura_frames > 0:
		aura_str = minf(1.0, float(f.aura_frames) / 14.0)
		aura_col = Color.html(f.aura_color_hex)
	elif f.buff_frames > 0:
		aura_str = 0.55
		aura_col = Color.html("#4ef2d2")
	_material.set_shader_parameter("aura_strength", aura_str)
	_material.set_shader_parameter("aura_color", aura_col)

	# Spawn lightweight tinted afterimage ghosts during dash & high-momentum attacks
	var wants_ghost := (
		f.action == BattleState.FighterAction.DASH
		or (f.action == BattleState.FighterAction.ATTACK and f.active_move_id in ["heavy_forward", "skill_2", "skill_3"])
	)
	_ghost_spawn_timer -= dt
	if wants_ghost and _ghost_spawn_timer <= 0.0:
		_ghost_spawn_timer = 0.045
		_spawn_ghost(position + _sprite.position)
	_update_ghosts(dt)


func _apply_legacy_pose(f: BattleState.FighterState, dt: float) -> void:
	# Detect landing for crisp subtle squash
	if f.grounded and not _was_grounded:
		_squash_timer = 0.13
	_was_grounded = f.grounded
	_last_y = f.y

	# Procedural squash, stretch & lean (pure presentation!)
	var sx := 1.0
	var sy := 1.0
	var rot := 0.0
	var face_f := float(f.facing)
	if _squash_timer > 0.0:
		_squash_timer = maxf(0.0, _squash_timer - dt)
		var t := _squash_timer / 0.13
		sx = 1.0 + 0.16 * t
		sy = 1.0 - 0.15 * t
	elif f.action == BattleState.FighterAction.JUMP:
		if f.vy < -140.0:
			sx = 0.89
			sy = 1.13
		elif f.vy > 140.0:
			sx = 0.94
			sy = 1.06
	elif f.action == BattleState.FighterAction.DASH:
		sx = 1.10
		sy = 0.92
		rot = 0.09 * face_f
	elif f.action == BattleState.FighterAction.HITSTUN or f.action == BattleState.FighterAction.BLOCKSTUN:
		sx = 0.92
		sy = 1.05
		rot = -0.09 * face_f
	elif f.action == BattleState.FighterAction.ATTACK:
		var mv_p: Dictionary = _moves.get(f.active_move_id, {})
		var st_f := int(mv_p.get("startup", 6))
		var act_f := int(mv_p.get("active", 4))
		if f.move_frame >= st_f and f.move_frame < st_f + act_f:
			sx = 1.07
			sy = 0.95
			rot = 0.045 * face_f
		elif f.move_frame < st_f:
			sx = 0.96
			sy = 1.03
			rot = -0.03 * face_f

	_sprite.scale = Vector2(sx, sy)
	_sprite.rotation = rot

	# Select frame from meta.json — phase-synced for ATTACK moves so impact snaps precisely!
	var anim_info: Dictionary = _animations.get(f.anim_name, _animations.get("idle", {"frames": [0], "fps": 6, "loop": true}))
	var frames: Array = anim_info.get("frames", [0])
	var fps := float(anim_info.get("fps", 8))
	var loop := bool(anim_info.get("loop", true))
	var slot := 0
	if frames.size() > 0:
		if f.action == BattleState.FighterAction.ATTACK and frames.size() >= 2:
			var mv: Dictionary = _moves.get(f.active_move_id, {})
			var startup := maxi(1, int(mv.get("startup", 6)))
			var active := maxi(1, int(mv.get("active", 4)))
			if f.move_frame < startup:
				slot = 0
			elif f.move_frame < startup + active:
				if frames.size() >= 4:
					var act_frac := float(f.move_frame - startup) / maxf(1.0, float(active))
					slot = clampi(1 + int(floor(act_frac * float(frames.size() - 2))), 1, frames.size() - 2)
				else:
					slot = 1
			else:
				slot = frames.size() - 1
		else:
			var raw_idx := int(floor(float(f.anim_frame) * fps / 60.0))
			slot = (raw_idx % frames.size()) if loop else mini(frames.size() - 1, maxi(0, raw_idx))
	_update_region(int(frames[slot]))

	# Update CastPoint Marker2D from fighter.json cast_points, auto-mirrored by facing
	var cp_arr: Array = _cast_points.get(f.active_move_id, _cast_points.get("default", [16, -32]))
	cast_point.position = Vector2(float(cp_arr[0]) * float(f.facing), float(cp_arr[1]))


func _spawn_ghost(world_pos: Vector2) -> void:
	for i in range(_ghost_pool.size()):
		if float(_ghost_data[i]["life"]) <= 0.0:
			var g := _ghost_pool[i]
			g.position = world_pos
			g.region_rect = _sprite.region_rect
			g.flip_h = _sprite.flip_h
			g.scale = _sprite.scale
			g.rotation = _sprite.rotation
			g.modulate = Color(_primary_color.r, _primary_color.g, _primary_color.b, 0.45)
			g.visible = true
			_ghost_data[i]["life"] = float(_ghost_data[i]["max_life"])
			return


func _update_ghosts(dt: float) -> void:
	for i in range(_ghost_pool.size()):
		var life := float(_ghost_data[i]["life"])
		if life > 0.0:
			life -= dt
			_ghost_data[i]["life"] = life
			if life <= 0.0:
				_ghost_pool[i].visible = false
			else:
				var frac := life / float(_ghost_data[i]["max_life"])
				_ghost_pool[i].modulate.a = 0.45 * frac


func _update_region(frame_index: int) -> void:
	var col := frame_index % _cols
	var row := frame_index / _cols
	var rx := float(col * _frame_w)
	var ry := float(row * _frame_h)
	_sprite.region_rect = Rect2(rx, ry, float(_frame_w), float(_frame_h))
	if _sprite.texture != null:
		var tw := maxf(1.0, float(_sprite.texture.get_width()))
		var th := maxf(1.0, float(_sprite.texture.get_height()))
		var u0 := rx / tw
		var v0 := ry / th
		var u1 := (rx + float(_frame_w)) / tw
		var v1 := (ry + float(_frame_h)) / th
		_material.set_shader_parameter("region_uv_bounds", Vector4(u0, v0, u1, v1))
