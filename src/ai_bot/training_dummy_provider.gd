class_name TrainingDummyProvider
extends InputProvider
## Unified InputProvider for Training Mode dummy opponent.
## Shares the exact same VirtualInputFrame interface as Player & Bot AI.

enum DummyMode {
	STAND,
	BLOCK,
	CROUCH_BACK,
	JUMP,
}

const MODE_LABELS := {
	DummyMode.STAND: "站立",
	DummyMode.BLOCK: "全防",
	DummyMode.CROUCH_BACK: "蹲拉防",
	DummyMode.JUMP: "跳跃",
}

var mode: int = DummyMode.STAND
var _jump_timer: int = 0


func cycle_mode() -> int:
	mode = (mode + 1) % 4
	_jump_timer = 15
	return mode


func get_mode_label() -> String:
	return str(MODE_LABELS.get(mode, "站立"))


func sample_input(state_obj: RefCounted, player_index: int) -> VirtualInputFrame:
	var state := state_obj as BattleState
	if state == null or state.phase != BattleState.MatchPhase.FIGHTING:
		return VirtualInputFrame.new()
	var me := state.fighters[player_index]
	match mode:
		DummyMode.BLOCK:
			return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_BLOCK)
		DummyMode.CROUCH_BACK:
			return VirtualInputFrame.new(-me.facing, 1, 0)
		DummyMode.JUMP:
			if me.grounded:
				_jump_timer -= 1
				if _jump_timer <= 0:
					_jump_timer = 75
					return VirtualInputFrame.new(0, 0, VirtualInputFrame.BTN_JUMP)
			return VirtualInputFrame.new()
		_:
			return VirtualInputFrame.new()
