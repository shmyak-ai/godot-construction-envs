extends SceneTree
## Tests of the grid rules. Exits with code 1 if a check fails.
##
## godot --headless --path . --script res://games/bridge/tests/test_board.gd

const Board := preload("res://games/bridge/board.gd")
const PLATE := preload("res://games/bridge/blocks/plate.tres")
const SUPPORT := preload("res://games/bridge/blocks/support.tres")

var _checks := 0
var _failures := 0

func _initialize() -> void:
	_test_landing()
	_test_any_order()
	_test_link()
	_test_link_above_the_cubes()
	_test_link_below_the_cubes()
	_test_only_uppermost_plates_link()
	_test_link_needs_adjacent_plates()
	_test_link_must_touch_both_cubes()
	_test_gap()
	_test_route()
	_test_clear_blocks()
	_test_blocks_left()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

## A 10 x 10 board of terrain height 2, except one hollow of height 1 at (5, 5).
## The cubes stand on the terrain at the same z, four columns apart. Their
## tops are at 3.1 m, so a plate of a flat bridge stands on level 30.
func _make_board() -> Board:
	var heights := []
	for x in 10:
		var row := []
		row.resize(10)
		row.fill(2)
		heights.append(row)
	heights[5][5] = 1
	var board := Board.new()
	board.set_world(heights, Vector3i(1, 3, 1), Vector3i(5, 3, 1))
	return board

## Stack blocks on a column, from the bottom up: s = support, p = plate.
func _stack(b: Board, x: int, z: int, types: String) -> void:
	for type in types:
		b.add_block(Vector3i(x, 0, z), PLATE if type == "p" else SUPPORT)

func _test_landing() -> void:
	var b := _make_board()
	_check(b.landing_spot(Vector3i(7, 6, 7)), Vector3i(7, 20, 7), "on the terrain")
	_check(b.landing_spot(Vector3i(5, 0, 5)), Vector3i(5, 10, 5), "in the hollow")
	_check(b.landing_spot(Vector3i(1, 3, 1)), Vector3i(1, 31, 1), "on the blue cube")
	_check(b.landing_spot(Vector3i(5, 3, 1)), Vector3i(5, 31, 1), "on the red cube")
	_check(b.has_column(Vector3i(9, 3, 0)), true, "the edge belongs to the terrain")
	_check(b.has_column(Vector3i(10, 3, 0)), false, "the next column does not")

func _test_any_order() -> void:
	var b := _make_board()
	var level := 20
	for type in "spsppssp":
		var spec := PLATE if type == "p" else SUPPORT
		_check(b.add_block(Vector3i(7, 0, 7), spec), Vector3i(7, level, 7), "directly on the block below")
		level += 1 if type == "p" else 10
	_check(b.blocks.size(), 8, "every block is kept")
	_check(b.add_block(Vector3i(1, 0, 1), SUPPORT), Vector3i(1, 31, 1), "a support on a cube")

func _test_link() -> void:
	var b := _make_board()
	_check(b.is_linked(), false, "no plates")
	_stack(b, 2, 1, "sp")
	_stack(b, 4, 1, "sp")
	_check(b.is_linked(), false, "middle plate missing")
	_stack(b, 3, 1, "ss")
	_check(b.is_linked(), false, "a support does not link")
	b.clear_blocks()
	_stack(b, 2, 1, "sp")
	_stack(b, 3, 2, "sp")
	_stack(b, 4, 1, "sp")
	_check(b.is_linked(), false, "plates that touch at corners do not link")
	_stack(b, 3, 1, "p")
	_check(b.is_linked(), false, "a plate one meter lower does not link")
	b.clear_blocks()
	for x in [2, 3, 4]:
		_stack(b, x, 1, "sp")
	_check(b.is_linked(), true, "plates side by side link")

func _test_link_above_the_cubes() -> void:
	var b := _make_board()
	for x in [2, 3, 4]:
		_stack(b, x, 1, "psp")
	_check(b.is_linked(), true, "a bridge one plate higher")
	_check(b.compute_gap(), 0, "no gap in a higher bridge")
	b.clear_blocks()
	_stack(b, 2, 1, "psp")
	_stack(b, 3, 1, "pppsp")
	_stack(b, 4, 1, "psp")
	_check(b.is_linked(), true, "two plates up and down again")
	b.clear_blocks()
	_stack(b, 2, 1, "sp")
	_stack(b, 3, 1, "pppsp")
	_stack(b, 4, 1, "sp")
	_check(b.is_linked(), false, "a step of three plates")
	_check(b.compute_gap(), 2, "the plate three higher does not count")
	b.clear_blocks()
	for x in [2, 3, 4]:
		_stack(b, x, 1, "pppsp")
	_check(b.is_linked(), false, "a bridge three plates higher than the cubes")
	_check(b.compute_gap(), 4, "it touches neither cube")
	b.clear_blocks()
	for x in [2, 3]:
		_stack(b, x, 1, "psp")
	_stack(b, 5, 1, "p")
	_check(b.is_linked(), false, "a plate on the red cube does not replace the one beside it")
	b.clear_blocks()
	for x in [2, 3, 4]:
		_stack(b, x, 1, "spp")
	_check(b.is_linked(), true, "more plates on top of a flat bridge")

func _test_link_below_the_cubes() -> void:
	var b := _make_board()
	for x in [2, 3, 4]:
		_stack(b, x, 1, "ppppppppp")
	_check(b.is_linked(), true, "a bridge two plates lower than the cubes")
	_check(b.compute_gap(), 0, "no gap in a lower bridge")
	b.clear_blocks()
	for x in [2, 3, 4]:
		_stack(b, x, 1, "pppppppp")
	_check(b.is_linked(), false, "a bridge three plates lower than the cubes")
	b.clear_blocks()
	_stack(b, 2, 1, "ppppppppp")
	_stack(b, 3, 1, "ppppppp")
	_stack(b, 4, 1, "ppppppppp")
	_check(b.is_linked(), true, "down in small steps and up again")
	b.clear_blocks()
	_stack(b, 2, 1, "ppppppppppp")
	_stack(b, 3, 1, "p")
	_stack(b, 4, 1, "ppppppppppp")
	_check(b.is_linked(), false, "a plate on the ground is too far below its neighbors")
	_check(b.compute_gap(), 2, "the plate on the ground does not count")
	_stack(b, 3, 1, "pppppppppp")
	_check(b.is_linked(), true, "piles of plates up to the cube tops")

func _test_only_uppermost_plates_link() -> void:
	var b := _make_board()
	for x in [2, 3, 4]:
		_stack(b, x, 1, "sp")
	_stack(b, 3, 1, "pp")
	_check(b.is_linked(), true, "the uppermost plate is two plates higher")
	_stack(b, 3, 1, "p")
	_check(b.is_linked(), false, "a plate below the uppermost one does not link")
	_check(b.compute_gap(), 2, "nor does it close the gap")
	b.clear_blocks()
	for x in [2, 3, 4]:
		_stack(b, x, 1, "sp")
	_stack(b, 3, 1, "s")
	_check(b.is_linked(), true, "a support on the uppermost plate changes nothing")
	_stack(b, 3, 1, "p")
	_check(b.is_linked(), false, "a plate on that support is the uppermost one")

func _test_link_needs_adjacent_plates() -> void:
	var b := _make_board()
	b.set_world(b.heights, Vector3i(1, 3, 1), Vector3i(2, 3, 2))
	_check(b.is_linked(), false, "cubes at a corner need a plate")
	_stack(b, 8, 8, "sp")
	_check(b.is_linked(), false, "a plate far from the cubes does not link")
	_stack(b, 1, 2, "sp")
	_check(b.is_linked(), true, "one plate next to both cubes links")

func _test_link_must_touch_both_cubes() -> void:
	var b := _make_board()
	_stack(b, 2, 1, "sp")
	_stack(b, 3, 1, "sp")
	_check(b.is_linked(), false, "chain stops one cell before the red cube")
	b.clear_blocks()
	_stack(b, 3, 1, "sp")
	_stack(b, 4, 1, "sp")
	_check(b.is_linked(), false, "chain starts one cell after the blue cube")

func _test_gap() -> void:
	var b := _make_board()
	_check(b.compute_gap(), 4, "distance between the cubes")
	_stack(b, 3, 1, "sp")
	_check(b.compute_gap(), 4, "a plate touching neither cube does not count")
	_stack(b, 2, 1, "sp")
	_check(b.compute_gap(), 2, "joins the loose plate to the blue side")
	_stack(b, 4, 1, "sp")
	_check(b.compute_gap(), 0, "both sides share the same plates")

func _test_route() -> void:
	var b := _make_board()    # every column needs one support, the hollow two
	_check(b.has_route(1), true, "one support per column is enough")
	_check(b.has_route(0), false, "no route without supports")
	for z in 10:
		b.heights[3][z] = 0
	_check(b.has_route(2), false, "a valley of depth 3 is in the way")
	_check(b.has_route(3), true, "stacks of 3 cross it")
	for z in 10:
		b.heights[3][z] = 4
	_check(b.has_route(9), false, "a hill above the cubes blocks the way")

func _test_clear_blocks() -> void:
	var b := _make_board()
	_stack(b, 2, 1, "sp")
	b.clear_blocks()
	_check(b.compute_gap(), 4, "gap after clearing")
	_check(b.landing_spot(Vector3i(2, 0, 1)), Vector3i(2, 20, 1), "the column is free after clearing")

func _test_blocks_left() -> void:
	var b := _make_board()
	var all := b.blocks_left()
	_stack(b, 2, 1, "sp")
	_check(b.blocks_left(), all - 2, "every type counts")
	b.clear_blocks()
	_check(b.blocks_left(), all, "all blocks are back after clearing")

func _check(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAILED: %s: expected %s, got %s" % [what, expected, actual])
