class_name HookRunner
extends RefCounted
## Loads and invokes optional content-pack lifecycle hooks (`hook.gd`).


static func load_hook(hook_path: String) -> RefCounted:
	if hook_path.is_empty():
		return null
	if not ResourceLoader.exists(hook_path):
		var msg := "[HookRunner] Missing hook script: %s" % hook_path
		push_error(msg)
		printerr(msg)
		return null
	var script_res = load(hook_path)
	if script_res == null or not (script_res is GDScript):
		var msg := "[HookRunner] Failed to load GDScript hook: %s" % hook_path
		push_error(msg)
		printerr(msg)
		return null
	var instance = script_res.new()
	if instance == null or not (instance is RefCounted):
		var msg := "[HookRunner] Hook must extend RefCounted: %s" % hook_path
		push_error(msg)
		printerr(msg)
		return null
	return instance


static func call_hook(hook: RefCounted, method_name: String, ctx: Dictionary) -> void:
	if hook == null:
		return
	if hook.has_method(method_name):
		hook.call(method_name, ctx)


static func call_damage_modifier(hook: RefCounted, ctx: Dictionary) -> float:
	if hook == null:
		return 1.0
	if hook.has_method("modify_outgoing_damage"):
		return float(hook.call("modify_outgoing_damage", ctx))
	return 1.0
