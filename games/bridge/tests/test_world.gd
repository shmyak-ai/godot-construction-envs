extends SceneTree
## Tests of the generated terrain and cube positions. Exits with code 1 if a check
## fails.
##
## godot --headless --path . --script res://games/bridge/tests/test_world.gd

const BridgeEnv := preload("res://games/bridge/environment.gd")
const Board := preload("res://games/bridge/board.gd")
const PLATE := preload("res://games/bridge/blocks/plate.tres")
const SUPPORT := preload("res://games/bridge/blocks/support.tres")

const WORLDS := 100

var _checks := 0
var _failures := 0

func _initialize() -> void:
	seed(1)
	var env := BridgeEnv.new()
	var board := Board.new()
	for i in WORLDS:
		env.generate_world()
		board.set_world(env._heights, env.blue_cell, env.red_cell)
		_check(env.blue_cell.y, env.red_cell.y, "the cubes stand on one level")
		_check_cube(env, "the blue cube", env.blue_cell)
		_check_cube(env, "the red cube", env.red_cell)
		_check(board.has_route(BridgeEnv.VALLEY_STACK), true, "a bridge is possible")
		_check(board.has_route(BridgeEnv.VALLEY_STACK - 1), false, "there is no shallower way across")
		_check_river(env)
	_check_seed(env)
	env.free()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

## A seed gives the same map again, whatever was generated before.
func _check_seed(env: Node) -> void:
	env.generate_world()
	var map := [env._heights, env.blue_cell, env.red_cell]
	var map_seed: int = env.map_seed
	env.generate_world()
	_check([env._heights, env.blue_cell, env.red_cell] != map, true, "a new map each time")
	env.fixed_map_seed = map_seed
	for i in 2:
		env.generate_world()
		_check(env.map_seed, map_seed, "the fixed seed is used")
		_check([env._heights, env.blue_cell, env.red_cell] == map, true, "the same map again")

## Level banks along both sides, nothing higher, and a river of the full depth between
## the cubes.
func _check_river(env: Node) -> void:
	var bank: int = BridgeEnv.BANK_HEIGHT
	var last: int = BridgeEnv.GRID - 1
	var all := []
	for column in env._heights:
		all.append_array(column)
	_check(all.max(), bank, "nothing is higher than the banks")
	_check(bank + 1 - all.min(), BridgeEnv.VALLEY_STACK, "supports needed at the deepest place")
	_check(env._heights[0].min(), bank, "the bank of the blue cube is at the edge of the map")
	_check(env._heights[last].min(), bank, "the bank of the red cube too")
	for z in BridgeEnv.GRID:
		var changes := 0
		for x in last:
			if (env._heights[x][z] == bank) != (env._heights[x + 1][z] == bank):
				changes += 1
		_check(changes, 2, "one river in every row")
	_check(env._heights[env.blue_cell.x + 1][env.blue_cell.z] < bank, true, "the blue cube stands at the river")
	_check(env._heights[env.red_cell.x - 1][env.red_cell.z] < bank, true, "the red cube stands at the river")

## The topmost cube of the column and its collider are as tall as a support with a
## plate on it, and their top is level with the top of a plate in the deck.
func _check_cube(env: Node, cube_name: String, cell: Vector3i) -> void:
	var anchor: Node3D = null
	for cube in env._cubes:
		if floori(cube.position.x) == cell.x and floori(cube.position.z) == cell.z \
				and (anchor == null or cube.position.y > anchor.position.y):
			anchor = cube
	var height: float = anchor.get_child(0).mesh.size.y
	_check(is_equal_approx(height, SUPPORT.size.y + PLATE.size.y), true, "height of " + cube_name)
	_check(anchor.get_child(1).shape.size.y, height, "collider height of " + cube_name)
	_check(is_equal_approx(anchor.position.y + height / 2.0, cell.y + PLATE.size.y), true,
		"top of %s level with the deck" % cube_name)

func _check(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAILED: %s: expected %s, got %s" % [what, expected, actual])
