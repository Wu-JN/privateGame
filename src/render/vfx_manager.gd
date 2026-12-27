class_name VfxManager
extends Node2D
## Crisp pixel-style VFX sparks, slash arcs, shockwave rings, dust puffs,
## and projectile visuals driven by default_fx.json & BattleEvents.

var _fx_profile: Dictionary = {}
var _particles: Array[Dictionary] = []
var _rings: Array[Dictionary] = []
var _arcs: Array[Dictionary] = []
var _diamonds: Array[Dictionary] = []
var _proj_nodes: Dictionary = {} # uid -> TalismanProjectile
var _state_ref: BattleState = null
var _time: float = 0.0
const TALISMAN_PROJ_SCENE := preload("res://scenes/vfx/TalismanProjectile.tscn")


func setup(fx_profile: Dictionary) -> void:
	_fx_profile = fx_profile


func clear_all() -> void:
	_particles.clear()
	_rings.clear()
	_arcs.clear()
	_diamonds.clear()
	for uid in _proj_nodes.keys():
		var n = _proj_nodes[uid]
		if is_instance_valid(n):
			n.queue_free()
	_proj_nodes.clear()
	for child in get_children():
		if is_instance_valid(child):
			child.queue_free()


func process_events(events: Array[Dictionary]) -> void:
	var hit_profiles: Dictionary = _fx_profile.get("hit_profiles", {})
	for ev in events:
		var etype := str(ev.get("type", ""))
		match etype:
			"hit":
				var strength := str(ev.get("strength", "light"))
				var prof: Dictionary = hit_profiles.get(strength, hit_profiles.get("light", {}))
				var col := Color.html(str(prof.get("spark_color", "#fff2a6")))
				var wv := str(ev.get("worldview", ""))
				var wv_tints: Dictionary = _fx_profile.get("worldview_tints", {})
				if strength != "block" and wv_tints.has(wv):
					col = col.lerp(Color.html(str(wv_tints[wv])), 0.35)
				var count := int(prof.get("spark_count", 8))
				var pos := Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 0.0)))
				_spawn_sparks(pos, col, count, 180.0 if strength == "super" else 120.0)
				_rings.append({
					"pos": pos,
					"radius": 4.0,
					"max_radius": float(prof.get("ring_radius", 14.0)),
					"life": 0.20,
					"max_life": 0.20,
					"color": col,
				})
			"wall_bounce":
				var pos := Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 0.0)))
				var col := Color.html(str(ev.get("color", "#5be7ff")))
				_spawn_sparks(pos, col, 16, 150.0)
				_rings.append({
					"pos": pos,
					"radius": 6.0,
					"max_radius": 38.0,
					"life": 0.26,
					"max_life": 0.26,
					"color": col,
				})
			"guard_break":
				var pos := Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 0.0)))
				var col := Color.html(str(ev.get("color", "#ff4466")))
				_spawn_sparks(pos, col, 18, 170.0)
				_spawn_sparks(pos, Color("#ffe27a"), 10, 130.0)
				_rings.append({
					"pos": pos,
					"radius": 5.0,
					"max_radius": 34.0,
					"life": 0.26,
					"max_life": 0.26,
					"color": col,
				})
			"hazard_blast":
				var pos := Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 228.0)))
				var col := Color.html(str(ev.get("color", "#ff55a3")))
				_spawn_sparks(pos, col, 18, 175.0)
			"pickup":
				var pos := Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 0.0)))
				var col := Color.html(str(ev.get("color", "#4ef2d2")))
				_spawn_sparks(pos, col, 14, 110.0)
				_rings.append({
					"pos": pos,
					"radius": 4.0,
					"max_radius": 28.0,
					"life": 0.28,
					"max_life": 0.28,
					"color": col,
				})
			"projectile_spawn":
				if str(ev.get("visual_style", "")) == "talisman":
					var uid := int(ev.get("uid", -1))
					var tex_path := str(ev.get("texture", ""))
					var tp := TALISMAN_PROJ_SCENE.instantiate() as TalismanProjectile
					add_child(tp)
					if tp.setup(tex_path, float(ev.get("vx", 1.0)), float(ev.get("visual_scale", 0.72)), Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 0.0)))):
						_proj_nodes[uid] = tp
					else:
						tp.queue_free()
			"projectile_ended":
				var uid := int(ev.get("uid", -1))
				if _proj_nodes.has(uid):
					var tp = _proj_nodes[uid]
					_proj_nodes.erase(uid)
					if is_instance_valid(tp):
						tp.trigger_dissolve()
			"vfx":
				var kind := str(ev.get("kind", "burst"))
				var pos := Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 0.0)))
				var col := Color.html(str(ev.get("color", "#ffffff")))
				if kind == "sleeve_seal_flash" or kind == "charge_talisman":
					pass # Handled directly on FighterRenderer.cast_point by BattleView
				elif kind == "bagua_disc":
					var bd := BaguaDiscVfx.new()
					bd.position = pos
					add_child(bd)
					if not bd.setup(str(ev.get("texture", "")), float(ev.get("duration", 0.5)), float(ev.get("scale", 0.72))):
						bd.queue_free()
				elif kind == "cinnabar_seal_slam":
					var cs := CinnabarSealVfx.new()
					cs.position = pos
					add_child(cs)
					var g_off := float(ev.get("floor_y", 236.0)) - pos.y
					if not cs.setup(str(ev.get("texture", "")), float(ev.get("duration", 0.92)), float(ev.get("scale", 1.05)), g_off):
						cs.queue_free()
				elif kind == "spirit_bell":
					var sp := Sprite2D.new()
					var tpath := str(ev.get("texture", ""))
					if tpath.is_empty() or not ResourceLoader.exists(tpath):
						push_error("[VfxManager] Missing spirit_bell texture: '%s'" % tpath)
						printerr("[VfxManager] Missing spirit_bell texture: '%s'" % tpath)
						sp.queue_free()
					else:
						sp.texture = load(tpath)
						sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
						sp.position = pos
						sp.scale = Vector2.ONE * float(ev.get("scale", 0.72))
						var smat := ShaderMaterial.new()
						smat.shader = load("res://src/render/pixel_dissolve.gdshader")
						smat.set_shader_parameter("black_cut", 0.08)
						smat.set_shader_parameter("dissolve_amount", 0.0)
						sp.material = smat
						add_child(sp)
						var tw := create_tween()
						tw.tween_property(sp, "position:y", pos.y - 16.0, float(ev.get("duration", 0.36)))
						tw.parallel().tween_method(func(v: float) -> void: smat.set_shader_parameter("dissolve_amount", v), 0.0, 1.0, float(ev.get("duration", 0.36)))
						tw.tween_callback(sp.queue_free)
				elif kind == "dust":
					_spawn_sparks(pos, col, 5, 52.0, -35.0)
				elif kind == "slash_arc":
					_arcs.append({
						"pos": pos,
						"facing": int(ev.get("facing", 1)),
						"life": 0.16,
						"max_life": 0.16,
						"color": col,
						"radius": 24.0,
					})
				elif kind == "dash_trail":
					var dir_x := -1.0 if int(ev.get("facing", 1)) >= 0 else 1.0
					for sy in [-8.0, 0.0, 8.0]:
						_particles.append({
							"pos": pos + Vector2(0.0, sy),
							"vel": Vector2(dir_x * randf_range(120.0, 210.0), randf_range(-12.0, 12.0)),
							"life": 0.18,
							"max_life": 0.18,
							"size": 3,
							"color": col,
						})
				elif kind == "super_burst":
					_spawn_sparks(pos, col, 22, 210.0)
					_rings.append({
						"pos": pos,
						"radius": 6.0,
						"max_radius": 46.0,
						"life": 0.30,
						"max_life": 0.30,
						"color": col,
					})
				elif kind == "guard_break_warn":
					_diamonds.append({
						"pos": pos,
						"size": 16.0,
						"life": 0.16,
						"max_life": 0.16,
						"color": Color("#ff4466"),
					})
					_spawn_sparks(pos, Color("#ffe27a"), 6, 75.0)
				elif kind == "ground_wave":
					var dir_f := 1.0 if int(ev.get("facing", 1)) >= 0 else -1.0
					for k in range(5):
						_particles.append({
							"pos": pos + Vector2(dir_f * float(k * 7), 0.0),
							"vel": Vector2(dir_f * randf_range(90.0, 155.0), randf_range(-55.0, -18.0)),
							"life": 0.24,
							"max_life": 0.24,
							"size": 4,
							"color": col,
						})
					_rings.append({
						"pos": pos,
						"radius": 4.0,
						"max_radius": 28.0,
						"life": 0.20,
						"max_life": 0.20,
						"color": col,
					})
				else:
					_spawn_sparks(pos, col, 9, 95.0)


func update_and_draw(state: BattleState, dt: float) -> void:
	_state_ref = state
	_time += dt
	# Sync live TalismanProjectile nodes to simulation coordinates
	for pr in state.projectiles:
		if _proj_nodes.has(pr.uid):
			var n = _proj_nodes[pr.uid]
			if is_instance_valid(n):
				n.sync_world_pos(Vector2(pr.x, pr.y))
	var next_p: Array[Dictionary] = []
	for p in _particles:
		p["life"] -= dt
		if p["life"] > 0.0:
			p["pos"] += p["vel"] * dt
			p["vel"] *= 0.90
			next_p.append(p)
	_particles = next_p

	var next_r: Array[Dictionary] = []
	for r in _rings:
		r["life"] -= dt
		if r["life"] > 0.0:
			var frac: float = 1.0 - (float(r["life"]) / float(r["max_life"]))
			r["radius"] = lerpf(4.0, float(r["max_radius"]), frac)
			next_r.append(r)
	_rings = next_r

	var next_a: Array[Dictionary] = []
	for a in _arcs:
		a["life"] -= dt
		if a["life"] > 0.0:
			next_a.append(a)
	_arcs = next_a

	var next_d: Array[Dictionary] = []
	for dm in _diamonds:
		dm["life"] -= dt
		if dm["life"] > 0.0:
			next_d.append(dm)
	_diamonds = next_d

	queue_redraw()


func _spawn_sparks(pos: Vector2, color: Color, count: int, speed: float, vy_bias: float = 0.0) -> void:
	for i in range(count):
		var ang := (float(i) / maxf(1.0, float(count))) * TAU + randf_range(-0.25, 0.25)
		var spd := speed * randf_range(0.45, 1.05)
		_particles.append({
			"pos": pos,
			"vel": Vector2(cos(ang) * spd, sin(ang) * spd + vy_bias),
			"life": randf_range(0.14, 0.32),
			"max_life": 0.32,
			"size": randi_range(2, 4),
			"color": color,
		})


func _draw() -> void:
	# Render active projectiles by visual_style ("crescent" | "plasma" | "orb"; "talisman" uses scene node)
	if _state_ref != null:
		for pr in _state_ref.projectiles:
			if pr.visual_style == "talisman" and _proj_nodes.has(pr.uid):
				continue
			var col := Color.html(pr.color_hex)
			var p := Vector2(pr.x, pr.y)
			var dir_x := 1.0 if pr.vx >= 0.0 else -1.0
			if pr.visual_style == "crescent":
				var start_a := -1.15 if dir_x >= 0.0 else (PI - 1.15)
				# Outer energy crescent, mid glow, razor white edge
				draw_arc(p - Vector2(dir_x * 6.0, 0.0), pr.radius + 5.0, start_a, start_a + 2.3, 18, Color(col.r, col.g, col.b, 0.42), 7.0)
				draw_arc(p - Vector2(dir_x * 5.0, 0.0), pr.radius + 4.0, start_a, start_a + 2.3, 18, col, 4.0)
				draw_arc(p - Vector2(dir_x * 3.0, 0.0), pr.radius + 3.0, start_a + 0.15, start_a + 2.15, 14, Color.WHITE, 2.0)
				draw_line(p - Vector2(dir_x * 8.0, 4.0), p - Vector2(dir_x * 24.0, 4.0), Color(col.r, col.g, col.b, 0.45), 2.0)
				draw_line(p - Vector2(dir_x * 8.0, -4.0), p - Vector2(dir_x * 20.0, -4.0), Color(col.r, col.g, col.b, 0.35), 2.0)
			elif pr.visual_style == "plasma":
				var pulse := 1.0 + 0.16 * sin(_time * 28.0)
				var rr := pr.radius * pulse
				draw_circle(p, rr + 5.0, Color(col.r, col.g, col.b, 0.28))
				draw_circle(p, rr, col)
				draw_circle(p, rr * 0.56, Color("#fff5c2"))
				draw_arc(p, rr + 2.5, _time * 10.0, _time * 10.0 + PI * 0.9, 10, Color("#ffe27a"), 2.0)
				draw_arc(p, rr + 2.5, _time * 10.0 + PI, _time * 10.0 + PI * 1.9, 10, Color("#ffffff"), 1.5)
				# Jagged plasma tail
				var t1 := p + Vector2(-dir_x * rr * 1.4, sin(_time * 40.0) * 5.0)
				var t2 := p + Vector2(-dir_x * rr * 2.5, -sin(_time * 36.0) * 4.0)
				draw_line(p, t1, col, 3.0)
				draw_line(t1, t2, Color(col.r, col.g, col.b, 0.55), 2.0)
			else:
				draw_circle(p, pr.radius + 3.0, Color(col.r, col.g, col.b, 0.32))
				draw_circle(p, pr.radius, col)
				draw_circle(p, pr.radius * 0.52, Color.WHITE)
				draw_line(p, p + Vector2(-dir_x * pr.radius * 2.1, 0.0), Color(col.r, col.g, col.b, 0.65), 4.0)

	for dm in _diamonds:
		var c: Color = dm["color"]
		var frac := clampf(float(dm["life"]) / float(dm["max_life"]), 0.0, 1.0)
		c.a = frac
		var s := lerpf(6.0, float(dm["size"]), frac)
		var pos: Vector2 = dm["pos"]
		var pts := PackedVector2Array([pos + Vector2(0, -s), pos + Vector2(s, 0), pos + Vector2(0, s), pos + Vector2(-s, 0)])
		draw_colored_polygon(pts, Color(c.r, c.g, c.b, frac * 0.45))
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(1.0, 0.92, 0.55, frac), 2.0)

	for r in _rings:
		var c: Color = r["color"]
		c.a = clampf(r["life"] / r["max_life"], 0.0, 1.0)
		draw_arc(r["pos"], r["radius"], 0.0, TAU, 20, c, 2.5)

	for a in _arcs:
		var c: Color = a["color"]
		c.a = clampf(a["life"] / a["max_life"], 0.0, 1.0)
		var start_ang := -1.1 if int(a["facing"]) >= 0 else (PI - 1.1)
		draw_arc(a["pos"], a["radius"], start_ang, start_ang + 2.2, 16, c, 4.0)

	for p in _particles:
		var c: Color = p["color"]
		c.a = clampf(p["life"] / p["max_life"], 0.0, 1.0)
		var sz := float(p["size"])
		var pos: Vector2 = p["pos"]
		draw_rect(Rect2(pos.x - sz * 0.5, pos.y - sz * 0.5, sz, sz), c)
