extends AIController3D
## Reinforcement-learning agent for the bridge builder (godot_rl_agents).
## It drives the same BuildSystem a human does: move the grid cursor, switch
## block type, and place plates/supports to link the blue and red cubes.
##
## Observation: a 65 x 25 x 25 uint8 grid with the type of what fills each cell, and a
## vector of 9 numbers (see observation_encoder.gd).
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
	var type: int = bs.current_block_type()
	# A human player has no step limit.
	var steps_left := 1.0 if heuristic == "human" else 1.0 - float(n_steps) / reset_after
	return {
		"grid_2d": ObservationEncoder.encode_grid(
			bs.board, bs.cursor_cell(), bs.BLOCKS[type]).hex_encode(),
		"vector": ObservationEncoder.encode_vector(
			bs.board, bs.cursor_cell(), type, bs.BLOCKS.size(), bs.block_motions(),
			bs.rest_fraction(), steps_left, bs.can_place()),
	}

## godot_rl sends a box as bytes only if its key contains "2d".
func get_obs_space() -> Dictionary:
	return {
		"grid_2d": {"size": ObservationEncoder.grid_shape(), "space": "box"},
		"vector": {"size": [ObservationEncoder.VECTOR_NAMES.size()], "space": "box"},
	}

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
