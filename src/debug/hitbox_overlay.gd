class_name HitboxOverlay
extends Node2D
## Debug overlay toggled via F1.
## Draws Hurtboxes (green), Hitboxes (red), Pushboxes (blue), Foot Anchors (yellow),
## Projectiles (orange), Stage Hazards/Pickups (magenta/cyan), and frame telemetry.

var enabled: bool = false
var _state: BattleState = null
var _fighter_data: Array[Dictionary] = []
var _bot_info: String = ""
var _rng_seed: int = 0


func set_data(state: BattleState, fighter_data: Array[Dictionary], rng_seed: int, bot_info: String = "") -> void:
	_state = state
	_fighter_data = fighter_data
	_rng_seed = rng_seed
	_bot_info = bot_info
	queue_redraw()


func _draw() -> void:
	if not enabled or _state == null or _fighter_data.size() < 2:
		return

	var font := UiTheme.get_font()
	var fsize := 8

	# Stage bounds
	draw_line(Vector2(_state.stage_left, _state.ceiling_y), Vector2(_state.stage_left, _state.floor_y), Color(0.4, 0.85, 1.0, 0.7), 1.0)
	draw_line(Vector2(_state.stage_right, _state.ceiling_y), Vector2(_state.stage_right, _state.floor_y), Color(0.4, 0.85, 1.0, 0.7), 1.0)
	draw_line(Vector2(0, _state.floor_y), Vector2(_state.stage_left + _state.stage_right, _state.floor_y), Color(1.0, 1.0, 0.2, 0.45), 1.0)

	# Fighters
	for i in range(2):
		var f := _state.fighters[i]
		var fd := _fighter_data[i]
		var push_r := f.get_pushbox_rect(fd)
		var hurt_r := f.get_hurtbox_rect(fd)
		draw_rect(push_r, Color(0.2, 0.55, 1.0, 0.22), true)
		draw_rect(push_r, Color(0.3, 0.7, 1.0, 0.9), false, 1.0)
		draw_rect(hurt_r, Color(0.15, 1.0, 0.35, 0.16), true)
		draw_rect(hurt_r, Color(0.2, 1.0, 0.4, 0.95), false, 1.0)

		# Active hitboxes
		if f.action == BattleState.FighterAction.ATTACK:
			var moves: Dictionary = fd.get("moves", {})
			var mv: Dictionary = moves.get(f.active_move_id, {})
			for hb in ActionBlocks.get_active_hitboxes(mv, f.move_frame):
				var rd: Dictionary = hb["rect"]
				var rx := float(rd["x"])
				var ry := float(rd["y"])
				var rw := float(rd["w"])
				var rh := float(rd["h"])
				var wr := Rect2(f.x + rx, f.y + ry, rw, rh) if f.facing >= 0 else Rect2(f.x - rx - rw, f.y + ry, rw, rh)
				draw_rect(wr, Color(1.0, 0.18, 0.18, 0.28), true)
				draw_rect(wr, Color(1.0, 0.25, 0.25, 1.0), false, 1.0)

		# Foot anchor crosshair
		draw_line(Vector2(f.x - 4, f.y), Vector2(f.x + 4, f.y), Color.YELLOW, 1.0)
		draw_line(Vector2(f.x, f.y - 4), Vector2(f.x, f.y + 4), Color.YELLOW, 1.0)

	# Projectiles
	for pr in _state.projectiles:
		var r := Rect2(pr.x - pr.radius, pr.y - pr.radius, pr.radius * 2.0, pr.radius * 2.0)
		draw_rect(r, Color(1.0, 0.55, 0.1, 0.3), true)
		draw_rect(r, Color(1.0, 0.65, 0.1, 0.95), false, 1.0)

	# Hazards & Pickups
	for hz in _state.hazards:
		var hr := Rect2(hz.x - hz.width * 0.5, _state.ceiling_y, hz.width, _state.floor_y - _state.ceiling_y)
		draw_rect(hr, Color(1.0, 0.25, 0.7, 0.14), true)
		draw_rect(hr, Color(1.0, 0.35, 0.75, 0.85), false, 1.0)
	for pk in _state.pickups:
		var pr := Rect2(pk.x - pk.radius, pk.y - pk.radius, pk.radius * 2.0, pk.radius * 2.0)
		draw_rect(pr, Color(0.2, 1.0, 0.9, 0.2), true)
		draw_rect(pr, Color(0.3, 1.0, 0.95, 0.95), false, 1.0)

	draw_set_transform_matrix((get_parent() as Node2D).transform.affine_inverse())
	# Telemetry panel (top-left under HP bar)
	var f0 := _state.fighters[0]
	var f1 := _state.fighters[1]
	draw_rect(Rect2(6, 40, 264, 52), Color(0.0, 0.0, 0.0, 0.62), true)
	draw_string(font, Vector2(10, 50), "F1 DEBUG | Tick:%d Seed:%d HS:%d SF:%d" % [_state.tick, _rng_seed, _state.hitstop_frames, _state.super_freeze_frames], HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color.YELLOW)
	draw_string(font, Vector2(10, 61), "P1 x:%.0f y:%.0f HP:%d E:%d/%d(+%d%%) Act:%d Mv:%s(%d) St:%d" % [f0.x, f0.y, f0.hp, f0.energy_points, f0.max_energy_points, f0.energy_charge, f0.action, f0.active_move_id, f0.move_frame, f0.stun_frames], HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(0.55, 1.0, 0.75))
	draw_string(font, Vector2(10, 72), "P2 x:%.0f y:%.0f HP:%d E:%d/%d(+%d%%) Act:%d Mv:%s(%d) St:%d" % [f1.x, f1.y, f1.hp, f1.energy_points, f1.max_energy_points, f1.energy_charge, f1.action, f1.active_move_id, f1.move_frame, f1.stun_frames], HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(1.0, 0.72, 0.5))
	draw_string(font, Vector2(10, 83), "Rim:%s | %s" % [_state.stage_rim_color_hex, _bot_info], HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(0.8, 0.85, 1.0))
