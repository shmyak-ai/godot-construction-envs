extends SceneTree
## Tests of the generated terrain and cube positions. Exits with code 1 if a check
## fails.
##
## godot --headless --path . --script res://tests/test_world.gd

const BridgeEnv := preload("res://src/world/environment.gd")
const Board := preload("res://src/building/board.gd")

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
		_check(board.has_route(BridgeEnv.MAX_STACK), true, "a bridge is possible")
		_check(board.has_route(BridgeEnv.MIN_STACK - 1), false, "there is a valley to cross")
	env.free()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

func _check(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAILED: %s: expected %s, got %s" % [what, expected, actual])
