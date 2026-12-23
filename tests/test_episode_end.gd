extends SceneTree
## Tests of what happens when a game ends, for the trainer and for a human
## player. Exits with code 1 if a check fails.
##
## godot --headless --path . --script res://tests/test_episode_end.gd

const EnvScript := preload("res://src/world/environment.gd")
const BuildSystem := preload("res://src/building/build_system.gd")

var _checks := 0
var _failures := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame    # nodes added before the first frame are not ready yet
	await _test_trainer_sees_result(BuildSystem.GameState.WON, true)
	await _test_trainer_sees_result(BuildSystem.GameState.COLLAPSED, false)
	await _test_trainer_sees_timeout()
	await _test_win_on_last_step_is_no_timeout()
	await _test_trainer_reset_is_no_episode_end()
	await _test_human_has_no_step_limit()
	await _test_human_keeps_result(BuildSystem.GameState.WON)
	await _test_human_keeps_result(BuildSystem.GameState.COLLAPSED)
	await _test_blocks_do_not_drop()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

func _make_agent(heuristic: String) -> Node:
	var env := EnvScript.new()
	root.add_child(env)
	env.setup()
	var agent: Node = env.find_child("RLAgent", true, false)
	agent.set_heuristic(heuristic)
	return agent

## Sync reads the info first, then reads and clears the done flag.
func _test_trainer_sees_result(state: int, success: bool) -> void:
	var agent := _make_agent("model")
	await physics_frame
	_check(agent.get_info()["is_success"], false, "no success while building")
	agent.bs._set_state(state)
	await physics_frame
	_check(agent.done, true, "the end is reported")
	_check(agent.get_info(), {"is_success": success, "timeout": false}, "the result is reported with it")
	_check(agent.bs.is_won() or agent.bs.is_collapsed(), false, "the world is already reset")
	agent.set_done_false()
	await physics_frame
	_check(agent.get_info()["is_success"], false, "the next episode starts without success")
	agent.world.free()

func _test_trainer_sees_timeout() -> void:
	var agent := _make_agent("model")
	agent.reset_after = 3
	var heights: Array = agent.bs.board.heights
	while agent.bs.board.heights == heights:
		_check(agent.done, false, "no end before the step limit")
		await physics_frame
	_check(agent.done, true, "the step limit ends the episode")
	_check(agent.get_info(), {"is_success": false, "timeout": true}, "the timeout is reported with it")
	agent.set_done_false()
	await physics_frame
	_check(agent.get_info(), {"is_success": false, "timeout": false}, "the next episode starts without timeout")
	agent.world.free()

func _test_win_on_last_step_is_no_timeout() -> void:
	var agent := _make_agent("model")
	agent.reset_after = 0
	agent.bs._set_state(BuildSystem.GameState.WON)
	while not agent.done:
		await physics_frame
	_check(agent.get_info(), {"is_success": true, "timeout": false}, "a win on the last step is a win")
	agent.world.free()

## Sync sets needs_reset when the trainer asks for a reset of all environments.
func _test_trainer_reset_is_no_episode_end() -> void:
	var agent := _make_agent("model")
	await physics_frame
	var heights: Array = agent.bs.board.heights
	agent.needs_reset = true
	await physics_frame
	_check(agent.bs.board.heights != heights, true, "the world is reset")
	_check(agent.done, false, "a requested reset is not an episode end")
	agent.world.free()

func _test_human_has_no_step_limit() -> void:
	var agent := _make_agent("human")
	agent.reset_after = 3
	var heights: Array = agent.bs.board.heights
	for i in 10:
		await physics_frame
	_check(agent.bs.board.heights == heights, true, "a human keeps the same world")
	_check(agent.done, false, "a human game does not time out")
	agent.world.free()

func _test_human_keeps_result(state: int) -> void:
	var agent := _make_agent("human")
	await physics_frame
	agent.bs._set_state(state)
	for i in 5:
		await physics_frame
	_check(agent.bs._state, state, "the result stays on screen")
	agent.world.free()

## Blocks in any order appear in contact with the one below, on the ground and on a cube.
func _test_blocks_do_not_drop() -> void:
	var agent := _make_agent("human")
	var bs: Node = agent.bs
	for i in 2:
		for type in [1, 0, 0, 1, 0]:
			if bs.current_block_type() != type:
				bs.toggle_type()
			bs.place()
		bs.move_cursor(Vector3i(1, 0, 0))
	for i in 20:
		await physics_frame
	_check(bs.block_motions().size(), 10, "every block is placed")
	for m in bs.block_motions():
		_check(m["shift"] < 0.05, true, "a block stays where it was placed")
	agent.world.free()

func _check(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAILED: %s: expected %s, got %s" % [what, expected, actual])
