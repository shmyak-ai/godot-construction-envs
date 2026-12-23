extends SceneTree
## Tests of what happens when a game ends, for the trainer and for a human
## player. Exits with code 1 if a check fails.
##
## godot --headless --path . --script res://tests/test_episode_end.gd

const EnvScript := preload("res://environment.gd")
const BuildSystem := preload("res://build_system.gd")

var _checks := 0
var _failures := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame    # nodes added before the first frame are not ready yet
	await _test_trainer_sees_result(BuildSystem.GameState.WON, true)
	await _test_trainer_sees_result(BuildSystem.GameState.COLLAPSED, false)
	await _test_human_keeps_result(BuildSystem.GameState.WON)
	await _test_human_keeps_result(BuildSystem.GameState.COLLAPSED)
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
	_check(agent.get_info()["is_success"], success, "the result is reported with it")
	_check(agent.bs.is_won() or agent.bs.is_collapsed(), false, "the world is already reset")
	agent.set_done_false()
	await physics_frame
	_check(agent.get_info()["is_success"], false, "the next episode starts without success")
	agent.world.free()

func _test_human_keeps_result(state: int) -> void:
	var agent := _make_agent("human")
	await physics_frame
	agent.bs._set_state(state)
	for i in 5:
		await physics_frame
	_check(agent.bs._state, state, "the result stays on screen")
	agent.world.free()

func _check(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAILED: %s: expected %s, got %s" % [what, expected, actual])
