extends SceneTree
## Tests of the grid rules. Exits with code 1 if a check fails.
##
## godot --headless --path . --script res://tests/test_board.gd

const Board := preload("res://src/building/board.gd")
const PLATE := preload("res://src/building/blocks/plate.tres")
const SUPPORT := preload("res://src/building/blocks/support.tres")

var _checks := 0
var _failures := 0

func _initialize() -> void:
	_test_landing()
	_test_can_place()
	_test_link()
	_test_link_needs_adjacent_plates()
	_test_link_must_touch_both_cubes()
	_test_gap()
	_test_route()
	_test_clear_blocks()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

## A 10 x 10 board of terrain height 2, except one hollow of height 1 at (5, 5).
## The cubes stand on the terrain at the same z, four columns apart. They fill y = 2
## and reach into y = 3, the level of the deck.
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

func _test_landing() -> void:
	var b := _make_board()
	_check(b.resolve(Vector3i(7, 6, 7)), Vector3i(7, 2, 7), "falls to the terrain")
	_check(b.resolve(Vector3i(5, 6, 5)), Vector3i(5, 1, 5), "falls into the hollow")
	_check(b.resolve(Vector3i(7, 0, 7)), Vector3i(7, 2, 7), "rises out of the terrain")
	_check(b.resolve(Vector3i(1, 2, 1)), Vector3i(1, 4, 1), "rises above the cube stack")
	_check(b.resolve(Vector3i(-1, 3, 0)), Vector3i(-1, 0, 0), "falls to y = 0 outside the terrain")
	b.add_block(Vector3i(7, 2, 7), SUPPORT)
	_check(b.resolve(Vector3i(7, 2, 7)), Vector3i(7, 3, 7), "stacks on a support")
	b.add_block(Vector3i(7, 3, 7), PLATE)
	_check(b.resolve(Vector3i(7, 6, 7)), Vector3i(7, 4, 7), "stacks on a plate")

func _test_can_place() -> void:
	var b := _make_board()    # the tops of the cubes are in level 3
	_check(b.can_place(Vector3i(7, 3, 7), PLATE), true, "a plate level with the tops of the cubes")
	_check(b.can_place(Vector3i(7, 2, 7), PLATE), false, "no plate below it")
	_check(b.can_place(Vector3i(7, 4, 7), PLATE), false, "no plate above it")
	_check(b.can_place(Vector3i(7, 2, 7), SUPPORT), true, "a support below the deck")
	_check(b.can_place(Vector3i(7, 3, 7), SUPPORT), false, "no support in place of the deck")
	_check(b.can_place(Vector3i(-1, 0, 7), SUPPORT), false, "nothing beside the terrain")
	_check(b.has_column(Vector3i(9, 3, 0)), true, "the edge belongs to the terrain")
	_check(b.has_column(Vector3i(10, 3, 0)), false, "the next column does not")

func _test_link() -> void:
	var b := _make_board()
	_check(b.is_linked(), false, "no plates")
	b.add_block(Vector3i(2, 3, 1), PLATE)
	b.add_block(Vector3i(4, 3, 1), PLATE)
	_check(b.is_linked(), false, "middle plate missing")
	b.add_block(Vector3i(3, 3, 1), SUPPORT)
	_check(b.is_linked(), false, "a support does not link")
	b.add_block(Vector3i(3, 4, 1), PLATE)
	_check(b.is_linked(), false, "a plate one level higher does not link")
	b.clear_blocks()
	for cell in [Vector3i(2, 3, 1), Vector3i(3, 3, 2), Vector3i(4, 3, 1)]:
		b.add_block(cell, PLATE)
	_check(b.is_linked(), false, "plates that touch at corners do not link")
	b.add_block(Vector3i(3, 3, 1), PLATE)
	_check(b.is_linked(), true, "plates side by side link")

func _test_link_needs_adjacent_plates() -> void:
	var b := _make_board()
	b.set_world(b.heights, Vector3i(1, 3, 1), Vector3i(2, 3, 2))
	_check(b.is_linked(), false, "cubes at a corner need a plate")
	b.add_block(Vector3i(8, 2, 8), PLATE)
	_check(b.is_linked(), false, "a plate far from the cubes does not link")
	b.add_block(Vector3i(1, 3, 2), PLATE)
	_check(b.is_linked(), true, "one plate next to both cubes links")

func _test_link_must_touch_both_cubes() -> void:
	var b := _make_board()
	b.add_block(Vector3i(2, 3, 1), PLATE)
	b.add_block(Vector3i(3, 3, 1), PLATE)
	_check(b.is_linked(), false, "chain stops one cell before the red cube")
	b.clear_blocks()
	b.add_block(Vector3i(3, 3, 1), PLATE)
	b.add_block(Vector3i(4, 3, 1), PLATE)
	_check(b.is_linked(), false, "chain starts one cell after the blue cube")

func _test_gap() -> void:
	var b := _make_board()
	_check(b.compute_gap(), 4, "distance between the cubes")
	b.add_block(Vector3i(3, 3, 1), PLATE)
	_check(b.compute_gap(), 4, "a plate touching neither cube does not count")
	b.add_block(Vector3i(2, 3, 1), PLATE)
	_check(b.compute_gap(), 2, "joins the loose plate to the blue side")
	b.add_block(Vector3i(4, 3, 1), PLATE)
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
	b.add_block(Vector3i(2, 3, 1), PLATE)
	b.add_block(Vector3i(7, 2, 7), SUPPORT)
	b.clear_blocks()
	_check(b.compute_gap(), 4, "gap after clearing")
	_check(b.is_occupied(Vector3i(7, 2, 7)), false, "cell is free after clearing")

func _check(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAILED: %s: expected %s, got %s" % [what, expected, actual])
