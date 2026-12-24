extends RefCounted
## Passive Hook: Thermal Overdrive (热能过载)
## Blocking attacks or landing heavy/special hits builds thermal stacks (max 3).
## Next skill_* (S1/S2/S3) consumes all stacks, adding +20% damage per stack.

const MAX_STACKS := 3


func on_round_start(ctx: Dictionary) -> void:
	var f = ctx.get("self_fighter")
	if f != null:
		f.hook_data["thermal_stacks"] = 0
		f.hook_data["overdrive_active_mult"] = 1.0
		f.hook_data["badge_text"] = ""


func on_block(ctx: Dictionary) -> void:
	var f = ctx.get("self_fighter")
	if f == null:
		return
	var is_defender: bool = ctx.get("is_defender", false)
	if is_defender:
		_add_stack(f)


func on_hit(ctx: Dictionary) -> void:
	var f = ctx.get("self_fighter")
	if f == null:
		return
	var hit_strength: String = str(ctx.get("strength", ""))
	if hit_strength == "heavy" or hit_strength == "special":
		_add_stack(f)


func on_move_start(ctx: Dictionary) -> void:
	var f = ctx.get("self_fighter")
	var move_id: String = str(ctx.get("move_id", ""))
	if f == null:
		return
	if move_id.begins_with("skill_"):
		var stacks := int(f.hook_data.get("thermal_stacks", 0))
		if stacks > 0:
			f.hook_data["overdrive_active_mult"] = 1.0 + 0.20 * float(stacks)
			f.hook_data["thermal_stacks"] = 0
			f.hook_data["badge_text"] = "过载!"
			f.aura_color_hex = "#ff8f32"
			f.aura_frames = 24
		else:
			f.hook_data["overdrive_active_mult"] = 1.0
	else:
		f.hook_data["overdrive_active_mult"] = 1.0
		var rem_stacks := int(f.hook_data.get("thermal_stacks", 0))
		f.hook_data["badge_text"] = ("热能 x%d" % rem_stacks) if rem_stacks > 0 else ""


func modify_outgoing_damage(ctx: Dictionary) -> float:
	var f = ctx.get("self_fighter")
	if f == null:
		return 1.0
	var move_id: String = str(ctx.get("move_id", ""))
	if move_id.begins_with("skill_"):
		return float(f.hook_data.get("overdrive_active_mult", 1.0))
	return 1.0


func _add_stack(f) -> void:
	var stacks := mini(MAX_STACKS, int(f.hook_data.get("thermal_stacks", 0)) + 1)
	f.hook_data["thermal_stacks"] = stacks
	f.hook_data["badge_text"] = "热能 x%d" % stacks
	var colors := ["#ff8f32", "#ffb838", "#fff0a8"]
	f.aura_color_hex = colors[clampi(stacks - 1, 0, 2)]
	f.aura_frames = 14 + stacks * 6
