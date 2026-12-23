extends SceneTree
## Tests of what a human player uses: the keyboard and the HUD. Exits with code 1
## if a check fails.
##
## godot --headless --path . --script res://tests/test_player.gd

const EnvScript := preload("res://src/world/environment.gd")
const BuildSystem := preload("res://src/building/build_system.gd")

var _checks := 0
var _failures := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame    # nodes added before the first frame are not ready yet
	var env := _make_env(0)
	var bs: Node = env.get_node("BuildSystem")
	var hud: Node = env.get_node("HUD")
	_flatten_terrain(bs)
	var start: Vector3i = bs.board.blue_cell
	_check(bs.cursor_cell(), start, "the cursor starts at the blue cube")
	_check(hud._status.text, "Status: building...", "status at the start")

	for step in [
		[KEY_LEFT, Vector3i(-1, 0, 0)], [KEY_RIGHT, Vector3i(1, 0, 0)],
		[KEY_UP, Vector3i(0, 0, -1)], [KEY_DOWN, Vector3i(0, 0, 1)],
	]:
		var before: Vector3i = bs.cursor_cell()
		_press(step[0])
		_check(bs.cursor_cell() - before, step[1], "arrow key moves the cursor")
	_press(KEY_RIGHT)
	var c: Vector3i = bs.cursor_cell()
	_check(hud._cursor.text.begins_with("Cursor: (%d, %d, %d)  ->  lands at y=%d" % [c.x, c.y, c.z, bs.board.resolve(c).y]),
		true, "the HUD follows the cursor")

	_check(hud._type.text, "Block: PLATE (1 x 0.1 x 1)", "first block type")
	_press(KEY_TAB)
	_check(hud._type.text, "Block: SUPPORT (0.1 x 1 x 0.1)", "Tab selects the next block type")

	_press(KEY_ENTER)
	_press(KEY_KP_ENTER)
	_press(KEY_ENTER)
	_check(hud._cursor.text.ends_with("(this block is not allowed here)"), true, "the HUD tells when placing is not allowed")
	_check(bs.board.blocks.size(), 2, "both Enter keys place a block")
	_check(hud._cursor.text.contains("lands at y=%d" % bs.board.resolve(c).y), true,
		"the HUD shows the new landing height")

	bs._set_state(BuildSystem.GameState.WON)
	_check(hud._status.text, "CONNECTED - YOU WIN!   (R to restart)", "status after a win")
	_press(KEY_ENTER)
	_press(KEY_LEFT)
	_check(bs.board.blocks.size(), 2, "no placing after the end")
	_check(bs.cursor_cell(), c, "no moving after the end")
	bs._set_state(BuildSystem.GameState.COLLAPSED)
	_check(hud._status.text, "COLLAPSED!   (R to restart)", "status after a collapse")

	bs._set_state(BuildSystem.GameState.BUILDING)
	for i in 30:
		bs.move_cursor(Vector3i(-1, 0, 0))
	_check(bs.cursor_cell().x, 0, "the cursor stops at the edge of the terrain")

	_check(_make_env(1).has_node("HUD"), false, "only the first environment has a HUD")
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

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
