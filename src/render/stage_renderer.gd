class_name StageRenderer
extends Node2D
## The combat world and preview controls share the same 480 × 270 coordinates.
## v3 stages compose their artwork in an internal 640 × 360 pixel grid.

const LayerPlayer = preload("res://src/render/stage_layers.gd")
var _layers: LayerPlayer

var _bg_far: Sprite2D
var _bg_mid: Sprite2D
var _floor_sprite: Sprite2D
var _props_tex: Texture2D
var _hazard_fx_tex: Texture2D
var _stage_data: Dictionary = {}
var _overlay_node: Node2D
var _state_ref: BattleState = null
var _time: float = 0.0


func _ready() -> void:
	_layers = LayerPlayer.new()
	_layers.scale = Vector2.ONE * 0.75
	_layers.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_layers)

	_bg_far = Sprite2D.new()
	_bg_far.centered = false
	_bg_far.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_bg_far)

	_bg_mid = Sprite2D.new()
	_bg_mid.centered = false
	_bg_mid.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_bg_mid)

	_floor_sprite = Sprite2D.new()
	_floor_sprite.centered = false
	_floor_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_floor_sprite)

	_overlay_node = _StageEffectsDrawer.new(self)
	_overlay_node.z_index = 2
	add_child(_overlay_node)


func setup(stage_data: Dictionary) -> void:
	_stage_data = stage_data
	_state_ref = null
	_time = 0.0
	var layered := int(stage_data.get("format_version", 2)) >= 3
	_layers.visible = layered
	_bg_far.visible = not layered
	_bg_mid.visible = not layered
	_floor_sprite.visible = not layered
	_overlay_node.visible = not layered
	position = Vector2.ZERO
	if layered:
		_layers.setup(stage_data)
		return
	var assets: Dictionary = stage_data["assets"]
	_bg_far.texture = load(str(assets["bg_far"]))
	_bg_mid.texture = load(str(assets["bg_mid"]))
	_floor_sprite.texture = load(str(assets["floor"]))
	var props_path := str(assets.get("props", ""))
	_props_tex = load(props_path) if not props_path.is_empty() else null
	var hfx_path := str(assets.get("hazard_fx", ""))
	_hazard_fx_tex = load(hfx_path) if not hfx_path.is_empty() else null


func sync_from_state(state: BattleState, cam_offset_x: float, dt: float) -> void:
	if _layers.visible:
		if state == null:
			var world_width := float(_stage_data.get("camera", {}).get("world_width", 480))
			position.x = (480.0 - world_width) * 0.5 - cam_offset_x
		else:
			position.x = 0.0
		_layers.sync_from_state(state, cam_offset_x, dt)
		return
	_state_ref = state
	_time += dt
	if _bg_far.texture != null:
		var far_bleed := maxf(0.0, (float(_bg_far.texture.get_width()) - 480.0) * 0.5)
		_bg_far.position.x = -far_bleed + clampf(-cam_offset_x * 0.08, -far_bleed, far_bleed)
	if _bg_mid.texture != null:
		var mid_bleed := maxf(0.0, (float(_bg_mid.texture.get_width()) - 480.0) * 0.5)
		_bg_mid.position.x = -mid_bleed + clampf(-cam_offset_x * 0.22, -mid_bleed, mid_bleed)
	if _floor_sprite.texture != null:
		var fl_bleed := maxf(0.0, (float(_floor_sprite.texture.get_width()) - 480.0) * 0.5)
		_floor_sprite.position.x = -fl_bleed
	_overlay_node.queue_redraw()


class _StageEffectsDrawer extends Node2D:
	var owner_ref: StageRenderer

	func _init(p_owner: StageRenderer) -> void:
		owner_ref = p_owner

	func _draw() -> void:
		var st := owner_ref._state_ref
		if st == null:
			return
		var t := owner_ref._time
		var stage_data := owner_ref._stage_data
		var rim_col := Color.html(st.stage_rim_color_hex)
		var crisis := st.stage_rim_strength >= 0.50

		# Ambient floating rift motes (faster & richer during Rift Resonance crisis state)
		var mote_count := 20 if crisis else 14
		var mote_spd := 14.0 if crisis else 6.0
		for i in range(mote_count):
			var mx := fmod(float(i * 39) + t * (mote_spd + float(i % 4) * 3.5), 480.0)
			var my := 45.0 + fmod(float(i * 23) + sin(t * (2.2 if crisis else 1.4) + float(i)) * 18.0, 170.0)
			var col := Color(rim_col.r, rim_col.g, rim_col.b, (0.45 if crisis else 0.35) + 0.25 * sin(t * 3.6 + float(i)))
			var sz := 3.0 if (crisis and i % 3 == 0) else 2.0
			draw_rect(Rect2(mx, my, sz, sz), col)

		# Bounce barrier walls + expanding impact ripple arcs
		var bw: Dictionary = stage_data.get("bounce_walls", {})
		if bool(bw.get("enabled", false)):
			var bw_col := Color.html(str(bw.get("color", "#5be7ff")))
			var l_frac := float(st.wall_flash_left) / 18.0
			var r_frac := float(st.wall_flash_right) / 18.0
			var lc := Color(bw_col.r, bw_col.g, bw_col.b, 0.28 + 0.62 * l_frac)
			var rc := Color(bw_col.r, bw_col.g, bw_col.b, 0.28 + 0.62 * r_frac)
			draw_rect(Rect2(st.stage_left - 4.0, st.ceiling_y + 18.0, 3.0, st.floor_y - st.ceiling_y - 18.0), lc)
			draw_rect(Rect2(st.stage_right + 1.0, st.ceiling_y + 18.0, 3.0, st.floor_y - st.ceiling_y - 18.0), rc)
			if l_frac > 0.0:
				var rad_l := lerpf(10.0, 52.0, 1.0 - l_frac)
				draw_arc(Vector2(st.stage_left, st.floor_y - 36.0), rad_l, -PI * 0.45, PI * 0.45, 16, Color(bw_col.r, bw_col.g, bw_col.b, l_frac * 0.9), 2.0)
			if r_frac > 0.0:
				var rad_r := lerpf(10.0, 52.0, 1.0 - r_frac)
				draw_arc(Vector2(st.stage_right, st.floor_y - 36.0), rad_r, PI * 0.55, PI * 1.45, 16, Color(bw_col.r, bw_col.g, bw_col.b, r_frac * 0.9), 2.0)
			if owner_ref._props_tex != null:
				draw_texture_rect_region(owner_ref._props_tex, Rect2(st.stage_left - 11.0, st.floor_y - 44.0, 16.0, 16.0), Rect2(32, 0, 32, 32), lc)
				draw_texture_rect_region(owner_ref._props_tex, Rect2(st.stage_right - 5.0, st.floor_y - 44.0, 16.0, 16.0), Rect2(32, 0, 32, 32), rc)

		# Telegraphed hazards: tightened warning convergence + 4-frame animated hazard_fx.png pillar!
		for hz in st.hazards:
			var hc := Color.html(hz.color_hex)
			var left_x := hz.x - hz.width * 0.5
			if hz.state == "warning":
				var urgent := hz.timer <= 20
				var freq := 34.0 if urgent else 15.0
				var pulse := 0.38 + 0.52 * absf(sin(t * freq))
				var shrink := clampf(float(hz.timer) / 90.0, 0.12, 1.0)
				# Ground rune band + narrowing focus rails
				draw_rect(Rect2(left_x, st.floor_y - 4.0, hz.width, 8.0), Color(hc.r, hc.g, hc.b, pulse * (1.0 if urgent else 0.78)))
				var inner_hw := hz.width * 0.5 * shrink
				draw_line(Vector2(hz.x - inner_hw, st.ceiling_y), Vector2(hz.x - inner_hw, st.floor_y), Color(hc.r, hc.g, hc.b, pulse * 0.85), 1.5 if urgent else 1.0)
				draw_line(Vector2(hz.x + inner_hw, st.ceiling_y), Vector2(hz.x + inner_hw, st.floor_y), Color(hc.r, hc.g, hc.b, pulse * 0.85), 1.5 if urgent else 1.0)
				if urgent:
					draw_line(Vector2(hz.x, st.ceiling_y), Vector2(hz.x, st.floor_y), Color(1, 0.96, 1, pulse * 0.9), 2.0)
				if owner_ref._props_tex != null:
					var icon_sz := 28.0 if not urgent else (30.0 + sin(t * 42.0) * 3.0)
					draw_texture_rect_region(owner_ref._props_tex, Rect2(hz.x - icon_sz * 0.5, st.floor_y - icon_sz + 2.0, icon_sz, icon_sz * 0.86), Rect2(64, 0, 32, 32), Color(1, 1, 1, 0.65 + pulse * 0.35))
			else:
				# Active hazard blast: play 4-frame hazard_fx.png vertical spritesheet!
				var h_total := st.floor_y - st.ceiling_y + 12.0
				var draw_w := maxf(hz.width * 1.28, 64.0)
				if owner_ref._hazard_fx_tex != null:
					var tw := owner_ref._hazard_fx_tex.get_width()
					var th := owner_ref._hazard_fx_tex.get_height()
					var fw := float(tw) / 4.0
					var elapsed := maxi(0, hz.active_frames - hz.timer)
					var frame_idx := clampi(int(floor(float(elapsed) * 4.0 / maxf(1.0, float(hz.active_frames)))), 0, 3)
					# Flash brighter during initial strike frames
					var dst := Rect2(hz.x - draw_w * 0.5, st.ceiling_y - 4.0, draw_w, h_total)
					var src := Rect2(float(frame_idx) * fw, 0.0, fw, float(th))
					draw_texture_rect_region(owner_ref._hazard_fx_tex, dst, src, Color(1, 1, 1, 0.98))
					if elapsed < 3:
						draw_rect(Rect2(hz.x - 10.0, st.ceiling_y, 20.0, st.floor_y - st.ceiling_y), Color(1, 0.98, 1, 0.55))
				else:
					draw_rect(Rect2(left_x, st.ceiling_y, hz.width, st.floor_y - st.ceiling_y), Color(hc.r, hc.g, hc.b, 0.72))
				# Ground impact ring flash
				draw_arc(Vector2(hz.x, st.floor_y - 2.0), hz.width * 0.55, PI, TAU, 16, Color(1.0, 0.95, 1.0, 0.78), 2.5)

		# Floating Rift Energy Orb pickups with dual breathing halo
		for pk in st.pickups:
			var bob := sin(t * 5.0) * 4.0
			var pc := Color.html(pk.color_hex)
			var cpos := Vector2(pk.x, pk.y + bob)
			draw_circle(cpos, pk.radius + 4.0 + sin(t * 8.0) * 2.0, Color(pc.r, pc.g, pc.b, 0.22))
			draw_arc(cpos, pk.radius + 2.0, t * 2.5, t * 2.5 + PI * 1.2, 12, Color(1.0, 1.0, 1.0, 0.55), 1.5)
			if owner_ref._props_tex != null:
				var sz := pk.radius * 2.0
				draw_texture_rect_region(owner_ref._props_tex, Rect2(pk.x - pk.radius, cpos.y - pk.radius, sz, sz), Rect2(0, 0, 32, 32))
			else:
				draw_circle(cpos, pk.radius * 0.7, pc)
