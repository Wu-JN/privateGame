class_name InputProvider
extends RefCounted
## Base interface for all battle input sources (Player, Touch, Bot AI).


func sample_input(_state: RefCounted, _player_index: int) -> VirtualInputFrame:
	return VirtualInputFrame.new()


func reset() -> void:
	pass
