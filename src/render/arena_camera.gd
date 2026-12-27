extends RefCounted
## Maps the battle plane into the 480x270 logical viewport. Never writes to simulation.
const VIEW_WIDTH := 480.0
const GRID := 4.0 / 3.0
var world_width := VIEW_WIDTH
var zoom_start := 0.0
var max_width := VIEW_WIDTH
var max_gap := 0.0
var floor_y := 0.0
var center := VIEW_WIDTH * 0.5
var width := VIEW_WIDTH
var offset := 0.0
var active := false
var _initialized := false


func setup(stage: Dictionary) -> void:
	active = stage.has("camera")
	_initialized = false
	width = VIEW_WIDTH
	offset = 0.0
	if not active:
		return
	var config: Dictionary = stage.camera
	world_width = float(config.world_width)
	max_width = VIEW_WIDTH / float(config.min_zoom)
	zoom_start = float(config.zoom_start)
	max_gap = float(stage.bounds.right) - float(stage.bounds.left)
	center = world_width * 0.5
	floor_y = float(stage.bounds.floor_y)


func follow(x1: float, x2: float, dt: float) -> Transform2D:
	if not active:
		return Transform2D.IDENTITY
	var gap := absf(x1 - x2)
	var t := clampf((gap - zoom_start) / (max_gap - zoom_start), 0.0, 1.0)
	var target := lerpf(VIEW_WIDTH, max_width, t)
	var ease := 1.0 - exp(-maxf(dt, 0.0) * 10.0) if _initialized else 1.0
	_initialized = true
	# Expand immediately during a launch. Ease back in to avoid pumping on reversals.
	width = maxf(target, lerpf(width, target, ease))
	if absf(width - target) < 0.05:
		width = target
	var half := width * 0.5
	var safe := minf((world_width - max_gap) * 0.5, half - gap * 0.5)
	var desired := clampf((x1 + x2) * 0.5, half, world_width - half)
	var lo := maxf(half, maxf(x1, x2) - half + safe)
	var hi := minf(world_width - half, minf(x1, x2) + half - safe)
	center = clampf(lerpf(center, desired, ease), lo, maxf(lo, hi))
	offset = center - world_width * 0.5
	var zoom := VIEW_WIDTH / width
	var origin := Vector2((half - center) * zoom, floor_y * (1.0 - zoom))
	return Transform2D(0.0, Vector2.ONE * zoom, 0.0, (origin * GRID).round() / GRID)
