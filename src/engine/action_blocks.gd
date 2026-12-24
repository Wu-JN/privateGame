class_name ActionBlocks
extends RefCounted
## Generic action-block helpers for data-driven fighter moves.
## Contains zero fighter-specific or stage-specific hardcoding.


static func get_blocks_for_frame(move_data: Dictionary, frame: int) -> Array:
	var result: Array = []
	var blocks: Array = move_data.get("blocks", [])
	for block in blocks:
		if typeof(block) == TYPE_DICTIONARY and int(block.get("frame", -1)) == frame:
			result.append(block)
	return result


static func get_active_hitboxes(move_data: Dictionary, frame: int) -> Array:
	var result: Array = []
	var blocks: Array = move_data.get("blocks", [])
	for block in blocks:
		if typeof(block) != TYPE_DICTIONARY:
			continue
		if str(block.get("type", "")) != "hitbox":
			continue
		var start_f := int(block.get("frame", 0))
		var dur := int(block.get("duration", 1))
		if frame >= start_f and frame < start_f + dur:
			result.append(block)
	return result


static func get_move_total_frames(move_data: Dictionary) -> int:
	return int(move_data.get("startup", 1)) + int(move_data.get("active", 1)) + int(move_data.get("recovery", 1))
