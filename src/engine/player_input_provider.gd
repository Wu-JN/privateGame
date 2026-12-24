class_name PlayerInputProvider
extends InputProvider
## Reads hardware keyboard/gamepad input + optional touch UI virtual overlay
## and produces a unified VirtualInputFrame.

var slot_index: int = 0
var single_player_arrows: bool = false
var touch_overlay: VirtualInputFrame = null


func _init(p_slot: int = 0, p_single_arrows: bool = false) -> void:
	slot_index = p_slot
	single_player_arrows = p_single_arrows


func set_touch_override(frame: VirtualInputFrame) -> void:
	touch_overlay = frame


func sample_input(_state: RefCounted, _player_index: int) -> VirtualInputFrame:
	var mx := 0
	var my := 0
	var btns := 0

	if slot_index == 0:
		if Input.is_physical_key_pressed(KEY_A) or (single_player_arrows and Input.is_physical_key_pressed(KEY_LEFT)):
			mx -= 1
		if Input.is_physical_key_pressed(KEY_D) or (single_player_arrows and Input.is_physical_key_pressed(KEY_RIGHT)):
			mx += 1
		if Input.is_physical_key_pressed(KEY_S) or (single_player_arrows and Input.is_physical_key_pressed(KEY_DOWN)):
			my = 1
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_SPACE) or (single_player_arrows and Input.is_physical_key_pressed(KEY_UP)):
			btns |= VirtualInputFrame.BTN_JUMP
		if Input.is_physical_key_pressed(KEY_J):
			btns |= VirtualInputFrame.BTN_LIGHT
		if Input.is_physical_key_pressed(KEY_K):
			btns |= VirtualInputFrame.BTN_HEAVY
		if Input.is_physical_key_pressed(KEY_L):
			btns |= VirtualInputFrame.BTN_BLOCK
		if Input.is_physical_key_pressed(KEY_U):
			btns |= VirtualInputFrame.BTN_S1
		if Input.is_physical_key_pressed(KEY_I):
			btns |= VirtualInputFrame.BTN_S2
		if Input.is_physical_key_pressed(KEY_O):
			btns |= VirtualInputFrame.BTN_S3
		if Input.is_physical_key_pressed(KEY_SHIFT):
			btns |= VirtualInputFrame.BTN_DASH
	else:
		if Input.is_physical_key_pressed(KEY_LEFT):
			mx -= 1
		if Input.is_physical_key_pressed(KEY_RIGHT):
			mx += 1
		if Input.is_physical_key_pressed(KEY_DOWN):
			my = 1
		if Input.is_physical_key_pressed(KEY_UP):
			btns |= VirtualInputFrame.BTN_JUMP
		if Input.is_physical_key_pressed(KEY_KP_1):
			btns |= VirtualInputFrame.BTN_LIGHT
		if Input.is_physical_key_pressed(KEY_KP_2):
			btns |= VirtualInputFrame.BTN_HEAVY
		if Input.is_physical_key_pressed(KEY_KP_3) or Input.is_physical_key_pressed(KEY_SEMICOLON):
			btns |= VirtualInputFrame.BTN_BLOCK
		if Input.is_physical_key_pressed(KEY_KP_4):
			btns |= VirtualInputFrame.BTN_S1
		if Input.is_physical_key_pressed(KEY_KP_5):
			btns |= VirtualInputFrame.BTN_S2
		if Input.is_physical_key_pressed(KEY_KP_6):
			btns |= VirtualInputFrame.BTN_S3
		if Input.is_physical_key_pressed(KEY_KP_0) or Input.is_physical_key_pressed(KEY_APOSTROPHE):
			btns |= VirtualInputFrame.BTN_DASH

	# Gamepad support mapped onto the same unified VirtualInputFrame
	var pads := Input.get_connected_joypads()
	if slot_index < pads.size():
		var pad := pads[slot_index]
		var ax := Input.get_joy_axis(pad, JOY_AXIS_LEFT_X)
		var ay := Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y)
		if ax < -0.45 or Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_LEFT):
			mx = -1
		elif ax > 0.45 or Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_RIGHT):
			mx = 1
		if ay > 0.45 or Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_DOWN):
			my = 1
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_A):
			btns |= VirtualInputFrame.BTN_JUMP
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_SHOULDER):
			btns |= VirtualInputFrame.BTN_BLOCK
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_X):
			btns |= VirtualInputFrame.BTN_LIGHT
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_Y):
			btns |= VirtualInputFrame.BTN_HEAVY
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_B):
			btns |= VirtualInputFrame.BTN_S1
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER):
			btns |= VirtualInputFrame.BTN_S2
		if Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) > 0.45:
			btns |= VirtualInputFrame.BTN_S3
		if Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT) > 0.45:
			btns |= VirtualInputFrame.BTN_DASH

	# Merge touch UI virtual controls cleanly when active
	if touch_overlay != null:
		if touch_overlay.move_x != 0:
			mx = touch_overlay.move_x
		if touch_overlay.move_y > 0:
			my = 1
		btns |= touch_overlay.buttons

	return VirtualInputFrame.new(mx, my, btns)
