extends AIController3D
## Reinforcement-learning agent for the bridge builder (godot_rl_agents).
## It drives the same BuildSystem a human does: move the grid cursor, switch
## block type, and place plates/supports to link the blue and red cubes.
##
## Observation: an 8 x 25 x 25 uint8 "image" (terrain, cubes, supports, plates,
## cursor, a constant block-type plane: 0 = PLATE, 255 = SUPPORT, and how far and
## how fast the blocks of each column have moved).
## Action: one discrete head of size 6 (move +/-x, +/-z, toggle, place).
## Reward: +1 whenever the blue<->red connecting distance reaches a new minimum
## else 0 (see Board.compute_gap).

const ObservationEncoder := preload("res://src/agent/observation_encoder.gd")

var bs: Node      # BuildSystem
var world: Node   # BridgeEnvironment (owns this env's world generation / reset)

var _best_gap := 1 << 30
var _last_episode_won := false
var _last_episode_timed_out := false

func get_action_space() -> Dictionary:
	return {"act": {"size": 6, "action_type": "discrete"}}

func set_action(action) -> void:
	match int(action["act"]):
		0: bs.move_cursor(Vector3i(-1, 0, 0))
		1: bs.move_cursor(Vector3i(1, 0, 0))
		2: bs.move_cursor(Vector3i(0, 0, -1))
		3: bs.move_cursor(Vector3i(0, 0, 1))
		4: bs.toggle_type()
		5: bs.place()

func get_obs() -> Dictionary:
	var image := ObservationEncoder.encode(
		bs.board, bs.cursor_cell(), bs.current_block_type(), bs.BLOCKS.size(),
		bs.block_motions())
	return {"map_2d": image.hex_encode()}

func get_obs_space() -> Dictionary:
	return {"map_2d": {"size": ObservationEncoder.shape(), "space": "box"}}

func get_reward() -> float:
	return reward

## The world is already reset when Sync calls this, so the result is the stored
## one. It is valid only together with `done`, which Sync clears afterwards.
func get_info() -> Dictionary:
	return {
		"is_success": done and _last_episode_won,
		"timeout": done and _last_episode_timed_out,
	}

func _physics_process(delta):
	super(delta)  # increments n_steps, sets needs_reset after reset_after

	# Reward: +1 only when the connecting distance hits a new minimum.
	var gap: int = bs.board.compute_gap()
	if gap < _best_gap:
		reward += 1.0
		_best_gap = gap

	if heuristic == "human":
		# A human player (HUMAN mode, or no trainer connected) has no step limit,
		# and the result stays on screen until they restart with R.
		needs_reset = false
	elif bs.is_won() or bs.is_collapsed() or n_steps > reset_after:
		# Episode boundary: end (and self-reset) on win, collapse or step limit.
		# needs_reset alone is no boundary: Sync also sets it when the trainer
		# requests a reset.
		_last_episode_won = bs.is_won()
		_last_episode_timed_out = not (bs.is_won() or bs.is_collapsed())
		done = true
		needs_reset = true

	if needs_reset:
		reset()

func reset():
	super()  # n_steps = 0, needs_reset = false
	world.generate_world()  # fresh terrain + cube positions
	bs.rl_reset()           # clear placed blocks / state, cursor -> blue
	_best_gap = bs.board.compute_gap()  # baseline = distance between the cubes
