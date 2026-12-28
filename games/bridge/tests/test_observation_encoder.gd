extends SceneTree
## Tests of the observation grid and vector. Exits with code 1 if a check fails.
##
## godot --headless --path . --script res://games/bridge/tests/test_observation_encoder.gd

const Board := preload("res://games/bridge/board.gd")
const ObservationEncoder := preload("res://games/bridge/agent/observation_encoder.gd")
const BridgeEnv := preload("res://games/bridge/environment.gd")
const PLATE := preload("res://games/bridge/blocks/plate.tres")
const SUPPORT := preload("res://games/bridge/blocks/support.tres")

const SIZE := ObservationEncoder.SIZE

var _checks := 0
var _failures := 0

func _initialize() -> void:
	_check(SIZE, BridgeEnv.GRID, "one cell per terrain column")
	_test_grid()
	_test_linked_plates()
	_test_next_block()
	_test_vector()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

## Banks of height 6 at x < 5 and x > 9, and a river between them of height 1, with
## height 4 at x = 7, z = 3. The deck is at level 70, so the lowest layer is level 10.
func _make_board() -> Board:
	var heights := []
	for x in SIZE:
		var row := []
		row.resize(SIZE)
		row.fill(1 if x >= 5 and x <= 9 else 6)
		heights.append(row)
	heights[7][3] = 4
	var board := Board.new()
	board.set_world(heights, Vector3i(4, 7, 12), Vector3i(10, 7, 12))
	return board

func _stack(b: Board, x: int, z: int, types: String) -> void:
	for type in types:
		b.add_block(Vector3i(x, 0, z), PLATE if type == "p" else SUPPORT)

## The column from the lowest layer up as "value x layers", such as "1x50 0x15".
func _column(grid: PackedByteArray, x: int, z: int) -> String:
	var runs := []
	for layer in ObservationEncoder.LAYERS:
		var value := grid[(layer * SIZE + z) * SIZE + x]
		if runs.is_empty() or runs[-1][0] != value:
			runs.append([value, 0])
		runs[-1][1] += 1
	return " ".join(runs.map(func(r: Array) -> String: return "%dx%d" % r))

func _test_grid() -> void:
	var b := _make_board()
	_stack(b, 5, 20, "ssssssp")
	_stack(b, 6, 20, "pssp")
	_stack(b, 7, 20, "spsp")
	_stack(b, 1, 1, "ss")
	var grid := ObservationEncoder.encode_grid(b, Vector3i.ZERO, PLATE)
	_check(grid.size(), 65 * SIZE * SIZE, "grid size")
	_check(_column(grid, 20, 20), "1x50 0x15", "bank")
	_check(_column(grid, 7, 3), "1x30 0x35", "shallow place, with x and z in order")
	_check(_column(grid, 5, 3), "0x65", "deepest place")
	_check(_column(grid, 4, 12), "1x50 2x11 0x4", "blue cube on the bank")
	_check(_column(grid, 10, 12), "1x50 2x11 0x4", "red cube on the bank")
	_check(_column(grid, 5, 20), "6x60 5x1 0x4", "the highest stack is shown from its foot")
	_check(_column(grid, 6, 20), "5x1 6x20 5x1 0x43", "the order of the blocks is shown")
	_check(_column(grid, 7, 20), "6x10 5x1 6x10 5x1 0x43", "also with the same height")
	_check(_column(grid, 1, 1), "1x50 6x15", "blocks above the grid are cut off")

func _test_linked_plates() -> void:
	var b := _make_board()
	_stack(b, 4, 12, "p")
	_stack(b, 9, 12, "ssssssp")
	_stack(b, 7, 12, "ssssssp")
	var grid := ObservationEncoder.encode_grid(b, Vector3i.ZERO, PLATE)
	_check(_column(grid, 4, 12), "1x50 2x11 5x1 0x3", "a plate on the blue cube is not linked")
	_check(_column(grid, 9, 12), "6x60 4x1 0x4", "a plate beside the red cube is linked")
	_check(_column(grid, 7, 12), "6x60 5x1 0x4", "a loose plate is not")
	b.clear_blocks()
	_stack(b, 9, 12, "sssss" + "p".repeat(11))
	grid = ObservationEncoder.encode_grid(b, Vector3i.ZERO, PLATE)
	_check(_column(grid, 9, 12), "6x50 5x10 4x1 0x4", "only the uppermost plate is linked")

func _test_next_block() -> void:
	var b := _make_board()
	_stack(b, 5, 5, "s")
	_check(_column(ObservationEncoder.encode_grid(b, Vector3i(5, 0, 5), SUPPORT), 5, 5),
		"6x10 3x10 0x45", "a support on a support")
	_check(_column(ObservationEncoder.encode_grid(b, Vector3i(5, 0, 5), PLATE), 5, 5),
		"6x10 3x1 0x54", "a plate on a support")
	_check(_column(ObservationEncoder.encode_grid(b, Vector3i(4, 0, 12), PLATE), 4, 12),
		"1x50 2x11 3x1 0x3", "a plate on a cube")

func _test_vector() -> void:
	var b := _make_board()
	var motions: Array[Dictionary] = [
		{"cell": Vector3i.ZERO, "shift": 0.25, "speed": 0.0},
		{"cell": Vector3i.ZERO, "shift": 0.125, "speed": 0.5},
	]
	_check(ObservationEncoder.encode_vector(b, Vector3i(6, 7, 12), 1, 2, motions, 0.5, 0.75, true),
		[0.25, 0.5, -60.0 / 65.0, 1.0, 0.25, 0.5, 0.5, 0.75, 1.0], "all values")
	motions[0]["shift"] = 9.0
	motions[1]["speed"] = 9.0
	var vector := ObservationEncoder.encode_vector(b, Vector3i(24, 7, 0), 0, 2, motions, 2.0, -1.0, false)
	_check(vector.slice(3), [0.0, 1.0, 1.0, 1.0, 0.0, 0.0], "values are limited")
	_check(vector.size(), ObservationEncoder.VECTOR_NAMES.size(), "one name per value")

func _check(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAILED: %s: expected %s, got %s" % [what, expected, actual])
