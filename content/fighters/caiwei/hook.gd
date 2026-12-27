extends RefCounted
## Passive Hook: Spirit Talisman Resonance (灵符共鸣)
## Each skill move (skill_1 / skill_2 / skill_3) builds 1 talisman charge (max 3).
## At 3 charges, the next unblocked hit consumes charges for +18% energy charge and golden aura.

const MAX_CHARGES := 3


func on_round_start(ctx: Dictionary) -> void:
	var f = ctx.get("self_fighter")
	if f != null:
		f.hook_data["talisman_charges"] = 0
		f.hook_data["badge_text"] = ""


func on_move_start(ctx: Dictionary) -> void:
	var f = ctx.get("self_fighter")
	var move_id: String = str(ctx.get("move_id", ""))
	if f == null:
		return
	if move_id.begins_with("skill_"):
		var c := mini(MAX_CHARGES, int(f.hook_data.get("talisman_charges", 0)) + 1)
		f.hook_data["talisman_charges"] = c
		f.hook_data["badge_text"] = "符印 x%d" % c


func on_hit(ctx: Dictionary) -> void:
	var f = ctx.get("self_fighter")
	if f == null:
		return
	var c := int(f.hook_data.get("talisman_charges", 0))
	if c >= MAX_CHARGES:
		f.hook_data["talisman_charges"] = 0
		f.hook_data["badge_text"] = "符鸣!"
		f.add_energy_charge(18)
		f.aura_color_hex = "#ffd54f"
		f.aura_frames = 24
		var events: Array = ctx.get("events", [])
		events.append({
			"type": "vfx",
			"kind": "burst",
			"x": f.x,
			"y": f.y - 30.0,
			"color": "#ffd54f",
		})
