extends RefCounted

func on_round_start(ctx: Dictionary) -> void:
	ctx.self_fighter.hook_data = {"meter": 0, "travel_mult": 1.0}

func on_move_start(ctx: Dictionary) -> void:
	var data: Dictionary = ctx.self_fighter.hook_data
	data.travel_mult = 1.0
	if ctx.move.energy_cost > 0:
		data.travel_mult += 0.12 * int(data.meter)
		data.meter = 0

func on_hit(ctx: Dictionary) -> void:
	var f: BattleState.FighterState = ctx.self_fighter
	if ctx.opponent.combo_count >= 2 and ctx.strength in ["light","heavy"]:
		f.hook_data.meter = mini(3, int(f.hook_data.meter) + 1)
		f.aura_frames = 10
		f.aura_color_hex = "#67fff9"