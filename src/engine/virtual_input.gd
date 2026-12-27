class_name VirtualInputFrame
extends RefCounted
## Unified virtual input snapshot shared by Keyboard/Gamepad, Touch UI, and Bot AI.
## Directions are normalized relative to the fighter's facing via helper methods.

enum RelDir {
	NEUTRAL,
	FORWARD,
	BACK,
	DOWN,
}

const BTN_LIGHT := 1 << 0
const BTN_HEAVY := 1 << 1
const BTN_S1 := 1 << 2
const BTN_S2 := 1 << 3
const BTN_S3 := 1 << 4
const BTN_JUMP := 1 << 5
const BTN_BLOCK := 1 << 6
const BTN_DASH := 1 << 7

var move_x: int = 0
var move_y: int = 0 # 0 = neutral, 1 = down (jump uses dedicated BTN_JUMP)
var buttons: int = 0


func _init(p_move_x: int = 0, p_move_y: int = 0, p_buttons: int = 0) -> void:
	move_x = clampi(p_move_x, -1, 1)
	move_y = clampi(p_move_y, 0, 1)
	buttons = p_buttons


func clone() -> VirtualInputFrame:
	return VirtualInputFrame.new(move_x, move_y, buttons)


func is_pressed(mask: int) -> bool:
	return (buttons & mask) != 0


func just_pressed(prev: VirtualInputFrame, mask: int) -> bool:
	if prev == null:
		return is_pressed(mask)
	return is_pressed(mask) and not prev.is_pressed(mask)


func get_rel_x(facing: int) -> int:
	return move_x * (1 if facing >= 0 else -1)


func is_down() -> bool:
	return move_y > 0


func get_rel_dir(facing: int) -> int:
	if move_y > 0:
		return RelDir.DOWN
	var rx := get_rel_x(facing)
	if rx > 0:
		return RelDir.FORWARD
	if rx < 0:
		return RelDir.BACK
	return RelDir.NEUTRAL


func equals(other: VirtualInputFrame) -> bool:
	if other == null:
		return false
	return move_x == other.move_x and move_y == other.move_y and buttons == other.buttons


func to_debug_string() -> String:
	var parts: Array[String] = []
	if move_x < 0:
		parts.append("←")
	elif move_x > 0:
		parts.append("→")
	if move_y > 0:
		parts.append("↓")
	if is_pressed(BTN_LIGHT):
		parts.append("L")
	if is_pressed(BTN_HEAVY):
		parts.append("H")
	if is_pressed(BTN_S1):
		parts.append("S1")
	if is_pressed(BTN_S2):
		parts.append("S2")
	if is_pressed(BTN_S3):
		parts.append("S3")
	if is_pressed(BTN_JUMP):
		parts.append("JMP")
	if is_pressed(BTN_BLOCK):
		parts.append("BLK")
	if is_pressed(BTN_DASH):
		parts.append("DSH")
	return " ".join(parts) if parts.size() > 0 else "-"
