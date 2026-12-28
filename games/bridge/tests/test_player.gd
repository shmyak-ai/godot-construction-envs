extends SceneTree
## Tests of what a human player uses: the keyboard and the HUD. Exits with code 1
## if a check fails.
##
## godot --headless --path . --script res://games/bridge/tests/test_player.gd

const EnvScript := preload("res://games/bridge/environment.gd")
const Board := preload("res://games/bridge/board.gd")
const BuildSystem := preload("res://games/bridge/build_system.gd")

var _checks := 0
var _failures := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame    # nodes added before the first frame are not ready yet
	var env := _make_env(0)
	var bs: Node = env.get_node("BuildSystem")
	var hud: Node = env.get_node("HUD")
	_check(hud._seed.text.contains(str(env.map_seed)), true, "the HUD shows the seed of the map")
	bs.get_node("RLAgent").reset()
	_check(hud._seed.text.contains(str(env.map_seed)), true, "and of the next map")
	_flatten_terrain(bs)
	var start: Vector3i = bs.board.blue_cell
	_check(bs.cursor_cell(), start, "the cursor starts at the blue cube")
	var building_text: String = hud._status.text

	for step in [
		[KEY_LEFT, Vector3i(-1, 0, 0)], [KEY_RIGHT, Vector3i(1, 0, 0)],
		[KEY_UP, Vector3i(0, 0, -1)], [KEY_DOWN, Vector3i(0, 0, 1)],
	]:
		var before: Vector3i = bs.cursor_cell()
		_press(step[0])
		_check(bs.cursor_cell() - before, step[1], "arrow key moves the cursor")
	var cursor_text: String = hud._cursor.text
	_press(KEY_RIGHT)
	var c: Vector3i = bs.cursor_cell()
	_check(hud._cursor.text != cursor_text, true, "the HUD follows the cursor")

	for i in BuildSystem.BLOCKS.size():
		_check(bs.current_block_type(), i, "Tab goes through the block types in order")
		_check(hud._type.text.contains(BuildSystem.BLOCKS[i].display_name), true,
			"the HUD names the selected block type")
		_press(KEY_TAB)
	_check(bs.current_block_type(), 0, "after the last block type comes the first")

	cursor_text = hud._cursor.text
	_press(KEY_ENTER)
	_check_wait_for_stable_blocks(bs)
	_press(KEY_KP_ENTER)
	_check(bs.board.blocks.size(), 2, "both Enter keys place a block")
	_check(hud._cursor.text != cursor_text, true, "the HUD shows the new landing height")

	bs._set_state(BuildSystem.GameState.WON)
	var won_text: String = hud._status.text
	_check(won_text != building_text, true, "the HUD shows a win")
	_press(KEY_ENTER)
	_press(KEY_LEFT)
	_check(bs.board.blocks.size(), 2, "no placing after the end")
	_check(bs.cursor_cell(), c, "no moving after the end")
	bs._set_state(BuildSystem.GameState.COLLAPSED)
	_check(hud._status.text not in [building_text, won_text], true, "the HUD shows a collapse")

	bs._set_state(BuildSystem.GameState.BUILDING)
	for i in c.x + 1:
		bs.move_cursor(Vector3i(-1, 0, 0))
	_check(bs.cursor_cell(), Vector3i(EnvScript.GRID - 1, c.y, c.z), "past the edge the cursor goes on at the opposite one")
	bs.move_cursor(Vector3i(1, 0, 0))
	_check(bs.cursor_cell(), Vector3i(0, c.y, c.z), "and back")

	_check_linked_color(bs)

	_check(_make_env(1).has_node("HUD"), false, "only the first environment has a HUD")
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

## Call after the first block is placed. Leaves the game ready for the next block.
func _check_wait_for_stable_blocks(bs: Node) -> void:
	_check(bs.can_place(), false, "a new block has to settle first")
	_press(KEY_ENTER)
	_check(bs.board.blocks.size(), 1, "no placing before that")
	var cursor: Vector3i = bs.cursor_cell()
	_press(KEY_LEFT)
	_check(bs.cursor_cell() != cursor, true, "but the cursor moves")
	_press(KEY_RIGHT)
	_press(KEY_TAB)
	_check(bs.current_block_type(), 1, "and the block type changes")
	bs.toggle_type()
	bs._physics_process(BuildSystem.SETTLE_TIME)
	_check(bs.can_place(), true, "blocks that were still long enough are stable")
	var body: RigidBody3D = bs._blocks[0]["node"]
	body.linear_velocity = Vector3(2.0 * BuildSystem.V_STILL, 0, 0)
	bs._physics_process(BuildSystem.SETTLE_TIME)
	_check(bs.can_place(), false, "a moving block forbids placing again")
	body.linear_velocity = Vector3.ZERO
	bs._physics_process(BuildSystem.SETTLE_TIME)

## Builds a row of plates level with the cubes, from the blue cube on.
func _check_linked_color(bs: Node) -> void:
	bs.rl_reset()
	var first: Vector3i = bs.board.blue_cell + Vector3i(1, 0, 0)
	var second := first + Vector3i(1, 0, 0)
	var plate_color: Color = BuildSystem.BLOCKS[0].color
	_place_level_with_cubes(bs, second)
	_check(_color_of_uppermost(bs, second), plate_color, "a plate without a link keeps its color")
	_place_level_with_cubes(bs, first)
	_check(_color_of_uppermost(bs, first), BuildSystem.LINKED_COLOR, "a plate linked to a cube changes color")
	_check(_color_of_uppermost(bs, second), BuildSystem.LINKED_COLOR, "and so does the plate it links")
	for i in Board.MAX_RISE + 1:
		_place(bs, first, 0)
	_check(_color_of_uppermost(bs, second), plate_color, "a plate that is cut off gets its color back")

## Stacks supports up to the deck and puts a plate on them.
func _place_level_with_cubes(bs: Node, cell: Vector3i) -> void:
	while bs.board.landing_spot(cell).y < cell.y * Board.LEVELS_PER_METER:
		_place(bs, cell, 1)
	_place(bs, cell, 0)

func _place(bs: Node, cell: Vector3i, type: int) -> void:
	bs.move_cursor(cell - bs.cursor_cell())
	while bs.current_block_type() != type:
		bs.toggle_type()
	bs._physics_process(BuildSystem.SETTLE_TIME)
	bs.place()

func _color_of_uppermost(bs: Node, cell: Vector3i) -> Color:
	var color := Color.BLACK
	var top := -1
	for b in bs._blocks:
		var spot: Vector3i = b["cell"]
		if spot.x == cell.x and spot.z == cell.z and spot.y > top:
			top = spot.y
			color = b["node"].get_child(0).material_override.albedo_color
	return color

## Make the terrain flat, with the deck two levels above it and the cubes away from
## the edge, so that the checks don't depend on the random map.
func _flatten_terrain(bs: Node) -> void:
	for column in bs.board.heights:
		column.fill(2)
	bs.board.set_world(bs.board.heights, Vector3i(12, 4, 12), Vector3i(20, 4, 12))
	bs.rl_reset()

func _make_env(index: int) -> Node:
	var env := EnvScript.new()
	env.env_index = index
	root.add_child(env)
	env.setup()
	return env

func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	root.push_input(event)

func _check(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAILED: %s: expected %s, got %s" % [what, expected, actual])
