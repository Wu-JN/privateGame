extends RefCounted
## Sample a validated v3 track without consulting render time or interpolating images.
static func slot_at(clip: Dictionary, tick: int) -> int:
	var lengths: Array = clip.durations
	var elapsed := maxi(0, tick)
	if clip.loop:
		var period := 0
		for length in lengths:
			period += int(length)
		elapsed %= period
	for i in lengths.size():
		if elapsed < int(lengths[i]):
			return i
		elapsed -= int(lengths[i])
	return lengths.size() - 1


static func point(coords: Array) -> Vector2:
	return Vector2(float(coords[0]), float(coords[1]))
