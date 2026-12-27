extends Node
## Explicit preview only. The release manifest stays unchanged until both v3 sheets pass.
const STAGES := ["sky_rail", "ember_docks"]


static func install(config: Node) -> bool:
	if not config.content_loaded:
		return false
	var arenas := {}
	for id in STAGES:
		var result := ContentLoader.load_stage(id)
		if not result.ok:
			return false
		arenas[id] = result.data
	config.registry.stages = arenas
	config.registry.stage_order = STAGES.duplicate()
	config.stage_id = STAGES[0]
	return true


func _ready() -> void:
	if not install(get_node("/root/GameConfig")):
		push_error("WideArena: failed to load stage assets. Check prior ContentLoader diagnostics.")
		get_tree().quit(1)
		return
	get_window().title = "裂隙格斗 · 宽场地联调（沿用现有角色）"
	add_child(load("res://scenes/Main.tscn").instantiate())
