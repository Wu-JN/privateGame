extends Node
## Global runtime session configuration & loaded content registry (Autoload: GameConfig).

var content_loaded: bool = false
var load_errors: Array[String] = []
var registry: Dictionary = {}

var mode: String = "vs_bot"          # "vs_bot" or "vs_local"
var bot_difficulty: String = "medium" # "easy", "medium", "hard"
var p1_fighter_id: String = ""
var p2_fighter_id: String = ""
var stage_id: String = ""
var match_seed: int = 20261224
var touch_ui_enabled: bool = false
var max_energy_points: int = 3
var starting_energy_points: int = 1
var carry_energy_across_rounds: bool = true


func _ready() -> void:
	if DisplayServer.is_touchscreen_available():
		touch_ui_enabled = true
	reload_content()


func reload_content() -> bool:
	var result := ContentLoader.load_all_from_manifest("res://content/manifest.json")
	content_loaded = result.ok
	load_errors = result.errors.duplicate()
	if not result.ok:
		push_error("[GameConfig] Content load failed with %d error(s)." % load_errors.size())
		return false

	registry = result.data
	var manifest: Dictionary = registry.get("manifest", {})
	var mr: Dictionary = manifest.get("match_rules", {})
	max_energy_points = maxi(3, int(mr.get("max_energy_points", 3)))
	starting_energy_points = clampi(int(mr.get("starting_energy_points", 1)), 0, max_energy_points)
	carry_energy_across_rounds = bool(mr.get("carry_energy_across_rounds", true))
	var fighters: Array = registry.get("fighter_order", [])
	var stages: Array = registry.get("stage_order", [])
	if p1_fighter_id.is_empty() and fighters.size() >= 1:
		p1_fighter_id = str(fighters[0])
	if p2_fighter_id.is_empty():
		p2_fighter_id = str(fighters[1]) if fighters.size() >= 2 else str(fighters[0])
	if stage_id.is_empty() and stages.size() >= 1:
		stage_id = str(stages[0])
	return true


func get_fighter_order() -> Array:
	return registry.get("fighter_order", [])


func get_stage_order() -> Array:
	return registry.get("stage_order", [])


func get_fighter_data(fighter_id: String) -> Dictionary:
	var fighters: Dictionary = registry.get("fighters", {})
	return fighters.get(fighter_id, {})


func get_stage_data(target_stage_id: String) -> Dictionary:
	var stages: Dictionary = registry.get("stages", {})
	return stages.get(target_stage_id, {})


func get_fx_profile() -> Dictionary:
	return registry.get("fx_profile", {})


func get_match_rules() -> Dictionary:
	return {
		"max_energy_points": max_energy_points,
		"starting_energy_points": starting_energy_points,
		"carry_energy_across_rounds": carry_energy_across_rounds,
	}


func next_match_seed() -> int:
	match_seed = (match_seed * 1103515245 + 12345) & 0x7FFFFFFF
	if match_seed == 0:
		match_seed = 424242
	return match_seed
