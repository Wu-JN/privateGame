extends RefCounted
## Passive Hook: Sword Intent (剑意)
## Landing 3+ consecutive hits or heavy_forward thrust builds Sword Intent,
## granting +10% internal energy charge and jade spirit aura.


func on_round_start(ctx: Dictionary) -> void:
	var f = ctx.get("self_fighter")
	if f != null:
		f.hook_data["sword_intent"] = 0
		f.hook_data["badge_text"] = ""


func on_tick(ctx: Dictionary) -> void:
	var f = ctx.get("self_fighter")
	var opp = ctx.get("opponent")
	if f == null or opp == null:
		return
	if opp.combo_count == 0 and int(f.hook_data.get("sword_intent", 0)) > 0:
		f.hook_data["sword_intent"] = 0
		f.hook_data["badge_text"] = ""


func on_hit(ctx: Dictionary) -> void:
	var f = ctx.get("self_fighter")
	var opp = ctx.get("opponent")
	if f == null or opp == null:
		return
	var move_id: String = str(ctx.get("move_id", ""))
	if opp.combo_count >= 3 or move_id == "heavy_forward":
		var stacks := mini(3, int(f.hook_data.get("sword_intent", 0)) + 1)
		f.hook_data["sword_intent"] = stacks
		f.hook_data["badge_text"] = "剑意 x%d" % stacks
		f.add_energy_charge(10)
		f.aura_color_hex = "#4ef2d2"
		f.aura_frames = 20
		var events: Array = ctx.get("events", [])
		events.append({
			"type": "vfx",
			"kind": "burst",
			"x": f.x,
			"y": f.y - 26.0,
			"color": "#4ef2d2",
		})
