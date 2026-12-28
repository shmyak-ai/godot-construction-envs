extends SceneTree
## Plays seeded episodes through the RL interface and prints one hash of every
## observation, reward and episode end. A refactoring that leaves the game's
## behaviour unchanged leaves the hash unchanged. The hash can differ between
## machines, so compare two runs from the same one.
##
## godot --headless --fixed-fps 60 --path . --script res://games/bridge/tests/trace_episodes.gd

const EnvScript := preload("res://games/bridge/environment.gd")
const EPISODES := 60
const MAX_STEPS := 1000    # per episode, before it is cut off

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

	# The policy has its own generator so it doesn't disturb world generation.
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var total_reward := 0.0

	for episode in EPISODES:
		var plan := _bridge_actions(env.blue_cell, env.red_cell, env._heights)
		# The plan starts with a plate selected, but the last episode can leave another type.
		if agent.bs.current_block_type() != 0:
			plan.push_front(4)
		var planned := 0
		for step in MAX_STEPS:
			# Even episodes build a straight bridge to the red cube, odd ones act randomly.
			var action := rng.randi_range(0, 5)
			if episode % 2 == 0:
				action = plan[planned] if planned < plan.size() else 0
			# The plan waits until it can place, the random actions don't.
			if episode % 2 == 1 or action != 5 or agent.bs.can_place():
				agent.set_action({"act": action})
				planned += 1
			await physics_frame
			var line := "%s|%s|%s" % [JSON.stringify(agent.get_obs()), agent.get_reward(), agent.done]
			ctx.update(line.to_utf8_buffer())
			total_reward += agent.get_reward()
			agent.zero_reward()
			if agent.done:
				agent.set_done_false()
				break
		agent.reset()

	print("episodes=%d reward=%.0f hash=%s" % [EPISODES, total_reward, ctx.finish().hex_encode()])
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
