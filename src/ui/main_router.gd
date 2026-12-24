class_name MainRouter
extends Control
## Root scene router handling MainMenu <-> SelectScreen <-> BattleScene transitions.

var _content_slot: Control
var _fade_rect: ColorRect
var _current_scene: Node = null
var _ui_audio: AudioManager
var _switching: bool = false


func _ready() -> void:
	theme = UiTheme.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)

	_content_slot = Control.new()
	_content_slot.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_content_slot)

	_ui_audio = AudioManager.new()
	add_child(_ui_audio)
	if GameConfig.content_loaded:
		_ui_audio.setup_global(GameConfig.get_fx_profile())

	_fade_rect = ColorRect.new()
	_fade_rect.color = Color(0.04, 0.03, 0.08, 0.0)
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.z_index = 100
	add_child(_fade_rect)

	_load_screen("res://scenes/MainMenu.tscn", false)


func go_to_main_menu() -> void:
	_ui_audio.play_global("ui_back", -6.0)
	_load_screen("res://scenes/MainMenu.tscn", true)


func go_to_select(mode: String) -> void:
	GameConfig.mode = mode
	_ui_audio.play_global("ui_confirm", -5.0)
	_load_screen("res://scenes/SelectScreen.tscn", true)


func go_to_battle() -> void:
	_ui_audio.play_global("ui_confirm", -4.0)
	_load_screen("res://scenes/BattleScene.tscn", true)


func play_ui_sfx(key: String) -> void:
	_ui_audio.play_global(key, -7.0)


func _load_screen(scene_path: String, fade: bool) -> void:
	if _switching:
		return
	_switching = true
	if fade:
		var tw := create_tween()
		tw.tween_property(_fade_rect, "color:a", 1.0, 0.14)
		await tw.finished

	if _current_scene != null:
		_current_scene.queue_free()
		_current_scene = null

	var packed: PackedScene = load(scene_path)
	if packed != null:
		var inst := packed.instantiate()
		if inst.has_method("set_router"):
			inst.call("set_router", self)
		_content_slot.add_child(inst)
		_current_scene = inst

	if fade:
		var tw_in := create_tween()
		tw_in.tween_property(_fade_rect, "color:a", 0.0, 0.16)
		await tw_in.finished
	_switching = false
