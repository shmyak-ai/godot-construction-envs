extends SceneTree
## Plays seeded episodes through the RL interface and prints one hash of every
## observation, reward and episode end. A refactoring that leaves the game's
## behaviour unchanged leaves the hash unchanged. The hash can differ between
## machines, so compare two runs from the same one.
##
## godot --headless --fixed-fps 60 --path . --script res://tests/trace_episodes.gd

const EnvScript := preload("res://src/world/environment.gd")
const EPISODES := 60
const MAX_STEPS := 400     # per episode, before it is cut off

## Stands in for the agent's world. The agent resets the world in the step that
## ends an episode, so this is the only place where the result is still visible.
class ResetRecorder extends Node:
	var env: Node
	var bs: Node
	var wins := 0
	var collapses := 0

	func generate_world() -> void:
		if bs.is_won():
			wins += 1
		elif bs.is_collapsed():
			collapses += 1
		env.generate_world()

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame    # nodes added before the first frame are not ready yet
	seed(1)
	var env := EnvScript.new()
	root.add_child(env)
	env.setup()
	var agent: Node = env.find_child("RLAgent", true, false)
	agent.set_heuristic("model")
	var recorder := ResetRecorder.new()
	recorder.env = env
	recorder.bs = agent.bs
	agent.world = recorder

	# The policy has its own generator so it doesn't disturb world generation.
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var total_reward := 0.0

	for episode in EPISODES:
		var plan := _bridge_actions(env.blue_cell, env.red_cell, env._heights)
		for step in MAX_STEPS:
			# Even episodes build a straight bridge to the red cube, odd ones act randomly.
			var action := rng.randi_range(0, 5)
			if episode % 2 == 0:
				action = plan[step] if step < plan.size() else 0
			agent.set_action({"act": action})
			await physics_frame
			var line := "%s|%s|%s" % [JSON.stringify(agent.get_obs()), agent.get_reward(), agent.done]
			ctx.update(line.to_utf8_buffer())
			total_reward += agent.get_reward()
			agent.zero_reward()
			if agent.done:
				agent.set_done_false()
				break
		agent.reset()

	print("episodes=%d wins=%d collapses=%d reward=%.0f hash=%s" % [
		EPISODES, recorder.wins, recorder.collapses, total_reward, ctx.finish().hex_encode()])
	recorder.free()
	quit()

## Actions that walk the cursor from one cube to the other, first along x, and
## build supports and a plate on every column between them.
func _bridge_actions(from: Vector3i, to: Vector3i, heights: Array) -> Array[int]:
	var actions: Array[int] = []
	var at := from
	while at != to:
		if at.x != to.x:
			actions.append(1 if to.x > at.x else 0)
			at.x += signi(to.x - at.x)
		else:
			actions.append(3 if to.z > at.z else 2)
			at.z += signi(to.z - at.z)
		if at == to:
			break
		actions.append(4)
		for i in at.y - heights[at.x][at.z]:
			actions.append(5)
		actions.append(4)
		actions.append(5)
	return actions
