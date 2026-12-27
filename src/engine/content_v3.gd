extends RefCounted
## Checks for data consumed by the v3 camera and exact-frame animation sampler.
const CORE_CLIPS := ["idle", "walk", "walk_back", "dash", "dash_back", "jump", "fall",
	"land", "crouch", "guard", "hitstun", "knockdown", "wakeup", "victory"]
const MODES := ["still","scroll","spin","steam","pour","swing","pulse","bumper"]


static func _whole(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value) and value == floor(value)


static func stage_errors(stage: Dictionary) -> Array[String]:
	var issues: Array[String] = []
	var bounds: Dictionary = stage.bounds
	var cam: Variant = stage.get("camera")
	if not cam is Dictionary:
		issues.append("camera must be an object")
		return issues
	for key in ["world_width", "min_zoom", "zoom_start"]:
		if not (cam.get(key) is float or cam.get(key) is int):
			issues.append("camera.%s must be numeric" % key)
	for key in ["left", "right", "floor_y", "ceiling_y"]:
		if not (bounds.get(key) is float or bounds.get(key) is int):
			issues.append("bounds.%s must be numeric" % key)
	if not issues.is_empty():
		return issues
	if bounds.left < 0 or bounds.right <= bounds.left or bounds.right > cam.world_width:
		issues.append("bounds.left/right outside camera.world_width")
	if cam.zoom_start < 0 or cam.zoom_start >= bounds.right - bounds.left:
		issues.append("camera.zoom_start outside wall span")
	if cam.min_zoom <= 0 or cam.min_zoom > 1 or not is_equal_approx(float(cam.min_zoom)*float(cam.world_width),480.0):
		issues.append("camera.min_zoom must fit camera.world_width at maximum distance")
	if not stage.get("layers") is Array or stage.layers.is_empty():
		issues.append("layers must be a nonempty array")
	else:
		for i in stage.layers.size():
			var layer: Variant = stage.layers[i]
			if not layer is Dictionary or not MODES.has(layer.get("mode")):
				issues.append("layers[%d].mode missing or invalid" % i)
				continue
			if not stage.assets.has(layer.get("key")):
				issues.append("layers[%d].key references missing asset '%s'" % [i, layer.get("key")])
	if stage.has("control_zone"):
		var zone: Variant = stage.control_zone
		if not zone is Dictionary:
			issues.append("control_zone must be an object")
			return issues
		for key in ["x", "width", "interval_frames", "warning_frames", "active_frames", "capture_frames", "energy_charge_gain"]:
			if not _whole(zone.get(key)) or int(zone[key]) <= 0:
				issues.append("control_zone.%s must be a positive integer" % key)
		if issues.is_empty():
			if zone.x - zone.width * 0.5 < bounds.left or zone.x + zone.width * 0.5 > bounds.right:
				issues.append("control_zone.x or width outside playable bounds")
			if zone.capture_frames > zone.active_frames or zone.active_frames + zone.warning_frames > zone.interval_frames:
				issues.append("control_zone timing exceeds active_frames or interval_frames")
		for key in ["hazard_warn","buff_pickup"]:
			if not stage.audio.has(key):
				issues.append("audio.%s required by control_zone" % key)
	return issues


static func clip_error(clip: Variant, size: Array, capacity: int) -> String:
	if not clip is Dictionary or not clip.get("frames") is Array or clip.frames.is_empty():
		return "frames must be a nonempty array"
	if not clip.get("loop") is bool or not clip.get("events") is Array:
		return "loop or events missing or invalid"
	for key in ["durations", "anchors", "sockets"]:
		if not clip.get(key) is Array or clip[key].size() != clip.frames.size():
			return "%s count must match frames" % key
	var length := 0
	for i in clip.frames.size():
		if not _whole(clip.frames[i]) or clip.frames[i] < 0 or clip.frames[i] >= capacity:
			return "frames[%d] outside sheet" % i
		if not _whole(clip.durations[i]) or clip.durations[i] <= 0:
			return "durations[%d] must be positive" % i
		length += int(clip.durations[i])
		for key in ["anchors", "sockets"]:
			var pt: Variant = clip[key][i]
			if not pt is Array or pt.size() != 2:
				return "%s[%d] must be [x,y]" % [key,i]
			for axis in 2:
				if not _whole(pt[axis]) or pt[axis] < 0 or pt[axis] > size[axis]:
					return "%s[%d] outside frame" % [key,i]
	for tick in clip.events:
		if not _whole(tick) or tick < 0 or tick >= length:
			return "events outside track"
	return ""


static func cinematic_error(move: Dictionary) -> String:
	var spec: Variant = move.get("cinematic")
	if not spec is Dictionary or not _whole(spec.get("duration")) or spec.duration < 120 or spec.duration > 240:
		return "duration must be 120..240"
	var ids := []
	for block in move.blocks:
		if block.type == "hitbox":
			if not block.get("id") is String or ids.has(block.id):
				return "hitbox IDs missing or repeated"
			ids.append(block.id)
	if not spec.get("hits") is Array or spec.hits.is_empty() or spec.hits.size() != ids.size()-1:
		return "hits must schedule all follow-up hitboxes"
	var last := 0
	for i in spec.hits.size():
		var entry: Variant = spec.hits[i]
		if not entry is Dictionary or entry.get("id") != ids[i+1] or not _whole(entry.get("frame")) or entry.frame <= last or entry.frame >= spec.duration:
			return "hits[%d] invalid frame or hitbox id" % i
		last = int(entry.frame)
	return ""


static func animation_errors(data: Dictionary, meta: Dictionary) -> Array[String]:
	var issues: Array[String] = []
	var tex := load(data.assets.spritesheet) as Texture2D
	var alt := load(data.assets.alt_sheet) as Texture2D
	if tex == null or alt == null or tex.get_size() != alt.get_size():
		issues.append("assets.spritesheet and assets.alt_sheet must have the same dimensions")
		return issues
	var size: Array = meta.frame_size
	if tex.get_width() != int(size[0]) * int(meta.columns) or tex.get_height() % int(size[1]) != 0:
		issues.append("frame_size or columns inconsistent with spritesheet")
		return issues
	var capacity := int(meta.columns) * floori(float(tex.get_height()) / size[1])
	var clips: Dictionary = meta.animations
	for key in CORE_CLIPS:
		if not clips.has(key):
			issues.append("animations.%s missing" % key)
	for key in clips:
		var reason := clip_error(clips[key], size, capacity)
		if not reason.is_empty():
			issues.append("animations.%s.%s" % [key,reason])
	if not issues.is_empty():
		return issues
	for id in data.moves:
		var move: Dictionary = data.moves[id]
		var clip: Dictionary = clips[move.anim]
		var total := 0
		for ticks in clip.durations:
			total += int(ticks)
		if total != ActionBlocks.get_move_total_frames(move) or clip.loop:
			issues.append("animations.%s.durations or loop inconsistent with moves.%s" % [move.anim,id])
		var expected := []
		for block in move.blocks:
			if block.type in ["hitbox","projectile"] and not expected.has(block.frame):
				expected.append(block.frame)
		if clip.events != expected:
			issues.append("animations.%s.events must match contact frames %s" % [move.anim,expected])
	return issues
