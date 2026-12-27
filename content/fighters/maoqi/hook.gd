extends RefCounted

func on_round_start(ctx: Dictionary) -> void:
	ctx.self_fighter.hook_data = {"meter": 0, "power": 1.0}

func on_move_start(ctx: Dictionary) -> void:
	var data: Dictionary = ctx.self_fighter.hook_data
	data.power = 1.0
	if ctx.move.energy_cost > 0:
		data.power += int(data.meter) * 0.12
		data.meter = 0

func modify_outgoing_damage(ctx: Dictionary) -> float:
	return float(ctx.self_fighter.hook_data.power)

func on_hit(ctx: Dictionary) -> void:
	if ctx.strength == "heavy" and not str(ctx.move_id).begins_with("skill_"):
		_charge(ctx.self_fighter)

func on_block(ctx: Dictionary) -> void:
	if ctx.is_defender:
		_charge(ctx.self_fighter)

func _charge(f: BattleState.FighterState) -> void:
	f.hook_data.meter = mini(3, int(f.hook_data.meter) + 1)
	f.aura_color_hex = "#ff983c"
	f.aura_frames = 12