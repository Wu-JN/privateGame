class_name DeterministicRng
extends RefCounted
## Seeded XorShift32 integer PRNG for deterministic 60Hz combat simulation.

var _state: int = 1


func _init(seed_value: int = 123456789) -> void:
	seed_rng(seed_value)


func seed_rng(seed_value: int) -> void:
	var s := seed_value & 0x7FFFFFFF
	if s == 0:
		s = 2463534242 & 0x7FFFFFFF
	_state = s


func next_int() -> int:
	var x := _state
	x = (x ^ ((x << 13) & 0xFFFFFFFF)) & 0xFFFFFFFF
	x = (x ^ (x >> 17)) & 0xFFFFFFFF
	x = (x ^ ((x << 5) & 0xFFFFFFFF)) & 0xFFFFFFFF
	_state = x & 0xFFFFFFFF
	return _state & 0x7FFFFFFF


func next_range(min_inclusive: int, max_inclusive: int) -> int:
	if max_inclusive <= min_inclusive:
		return min_inclusive
	var span := max_inclusive - min_inclusive + 1
	return min_inclusive + (next_int() % span)


func next_float() -> float:
	return float(next_int() % 1000000) / 1000000.0


func next_float_range(min_val: float, max_val: float) -> float:
	return min_val + next_float() * (max_val - min_val)


func get_state() -> int:
	return _state


func set_state(state_value: int) -> void:
	_state = state_value & 0xFFFFFFFF
	if _state == 0:
		_state = 1
