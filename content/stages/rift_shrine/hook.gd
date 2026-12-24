extends RefCounted
## Stage Hook: Rift Resonance (裂隙共鸣)
## When either fighter drops below 35% HP, dynamically shifts stage rim light
## toward crimson-gold to heighten climax tension.

const BASE_COLOR := "#7b6dff"
const CRISIS_COLOR := "#ff6b52"


func on_round_start(ctx: Dictionary) -> void:
	var state = ctx.get("battle_state")
	if state != null:
		state.stage_rim_color_hex = BASE_COLOR
		state.stage_rim_strength = 0.42


func on_tick(ctx: Dictionary) -> void:
	var state = ctx.get("battle_state")
	if state == null or state.fighters.size() < 2:
		return
	var f0 = state.fighters[0]
	var f1 = state.fighters[1]
	var min_ratio := minf(
		float(f0.hp) / maxf(1.0, float(f0.max_hp)),
		float(f1.hp) / maxf(1.0, float(f1.max_hp))
	)
	if min_ratio < 0.35:
		state.stage_rim_color_hex = CRISIS_COLOR
		state.stage_rim_strength = 0.56
	else:
		state.stage_rim_color_hex = BASE_COLOR
		state.stage_rim_strength = 0.42
