extends SceneTree
## Tests of the observation image. Exits with code 1 if a check fails.
##
## godot --headless --path . --script res://tests/test_observation_encoder.gd

const Board := preload("res://src/building/board.gd")
const ObservationEncoder := preload("res://src/agent/observation_encoder.gd")
const BridgeEnv := preload("res://src/world/environment.gd")
const PLATE := preload("res://src/building/blocks/plate.tres")
const SUPPORT := preload("res://src/building/blocks/support.tres")

const SIZE := ObservationEncoder.SIZE

var _checks := 0
var _failures := 0

func _initialize() -> void:
	_check(SIZE, BridgeEnv.GRID, "one pixel per terrain column")
	_test_channels()
	_test_cursor()
	_test_block_type_plane()
	_test_motion()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

## Terrain of height 2, with a column of height 5 at x = 3, z = 7.
func _make_board() -> Board:
	var heights := []
	for x in SIZE:
		var row := []
		row.resize(SIZE)
		row.fill(2)
		heights.append(row)
	heights[3][7] = 5
	var board := Board.new()
	board.set_world(heights, Vector3i(1, 2, 4), Vector3i(20, 2, 9))
	return board

func _pixel(image: PackedByteArray, channel: int, x: int, z: int) -> int:
	return image[(channel * SIZE + z) * SIZE + x]

func _test_channels() -> void:
	var b := _make_board()
	b.add_block(Vector3i(10, 2, 11), SUPPORT)
	b.add_block(Vector3i(10, 4, 11), SUPPORT)
	b.add_block(Vector3i(10, 3, 11), SUPPORT)
	b.add_block(Vector3i(10, 5, 11), PLATE)
	b.add_block(Vector3i(-1, 0, 11), PLATE)
	var image := ObservationEncoder.encode(b, Vector3i(0, 2, 0), 0, 2, [])
	_check(image.size(), 8 * SIZE * SIZE, "image size")
	_check(_pixel(image, 0, 3, 7), 50, "terrain height, with x and z in order")
	_check(_pixel(image, 0, 7, 3), 20, "terrain height elsewhere")
	_check(_pixel(image, 1, 1, 4), 30, "top of the blue cube")
	_check(_pixel(image, 1, 20, 9), 30, "top of the red cube")
	_check(_pixel(image, 2, 10, 11), 50, "top of the highest support")
	_check(_pixel(image, 3, 10, 11), 51, "top of the plate")
	_check(image.slice(3 * SIZE * SIZE, 4 * SIZE * SIZE).count(0), SIZE * SIZE - 1,
		"a plate outside the terrain is not shown")

func _test_cursor() -> void:
	var b := _make_board()
	var image := ObservationEncoder.encode(b, Vector3i(3, 9, 7), 0, 2, [])
	_check(_pixel(image, 4, 3, 7), 50, "cursor shows the landing height")
	b.heights[3][7] = 0
	image = ObservationEncoder.encode(b, Vector3i(3, 9, 7), 0, 2, [])
	_check(_pixel(image, 4, 3, 7), 1, "cursor stays visible at height 0")

func _test_block_type_plane() -> void:
	var b := _make_board()
	for expected in [[0, 2, 0], [1, 2, 255], [1, 3, 127], [2, 3, 255]]:
		var image := ObservationEncoder.encode(b, Vector3i.ZERO, expected[0], expected[1], [])
		var plane := image.slice(5 * SIZE * SIZE, 6 * SIZE * SIZE)
		_check(plane.count(expected[2]), SIZE * SIZE, "type %d of %d" % [expected[0], expected[1]])

func _test_motion() -> void:
	var image := ObservationEncoder.encode(_make_board(), Vector3i.ZERO, 0, 2, [
		{"cell": Vector3i(10, 2, 11), "shift": 0.25, "speed": 0.0},
		{"cell": Vector3i(10, 3, 11), "shift": 0.12, "speed": 0.075},
		{"cell": Vector3i(4, 2, 5), "shift": 9.0, "speed": 0.0},
	])
	_check(_pixel(image, 6, 10, 11), 25, "largest shift in the column")
	_check(_pixel(image, 7, 10, 11), 8, "highest speed in the column, rounded up")
	_check(_pixel(image, 6, 4, 5), 255, "a large shift is clamped")
	_check(_pixel(image, 7, 4, 5), 0, "speed 0 at rest")

func _check(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAILED: %s: expected %s, got %s" % [what, expected, actual])
