extends SceneTree
## Lets Claude Code play a game that the user watches in a window. Claude plays
## through the RL agent: it gets the agent's observation, printed as text, and its
## moves are the agent's actions. Print nothing else about the game here, so that
## both always know the same. The only exception is the seed of the map, which is
## needed to play the map again.
##
## godot --path . --script res://tools/live/play.gd -- --moves_file=<path>
##
## Put DISPLAY=:79 before it to use the virtual display of scripts/play.sh --watch.
## Every game has a new random map, unless --map_seed=<seed> is given. The game plays the moves that are appended to
## the file while it runs, until the file contains q (quit).
##
## Moves: l r u d = cursor -x +x -z +z, t = switch block type, p = place, as soon as
## the blocks are stable.
## A number repeats the move after it. g6,13 = go to column x 6, row z 13, in single
## cursor moves. Separate it from a number after it by a space.

const MainScene := preload("res://voxel_terrain.tscn")
const ObservationEncoder := preload("res://src/agent/observation_encoder.gd")

const ACTIONS := "lrudtp"      # position = action number of the agent
const CELLS := ".#C+=ps"      # position = value of the cell in the grid
const MOVE_FRAMES := 10        # physics frames after a cursor move or type switch
const PLACE_FRAMES := 30       # after placing, so that the viewer can follow
const REPORT_FRAMES := 70      # after the last move, when the blocks have usually settled

var _agent: Node
var _moves_file := ""
var _chars_read := 0           # how much of the moves file has been played

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame    # nodes added before the first frame are not ready yet
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--moves_file="):
			_moves_file = arg.trim_prefix("--moves_file=")
	if not _moves_file:
		printerr("--moves_file=<path> is missing.")
		quit(1)
		return
	if DisplayServer.get_name() != "headless":
		root.size = DisplayServer.screen_get_size()
		root.position = Vector2i.ZERO    # it was centered for its former size
	var main := MainScene.instantiate()
	main.CONTROL_MODE = Sync.ControlModes.HUMAN    # keeps the result on screen
	root.add_child(main)
	_agent = main.get_node("Env0/BuildSystem/RLAgent")
	# The viewer can move the camera, but not play.
	main.get_node("Env0/HumanInput").free()
	var controls: Label = main.get_node("Env0/HUD").get_child(0).get_child(-1)
	controls.text = controls.text.get_slice("\n", 0)
	await _advance(MOVE_FRAMES)
	print("map_seed=%d" % main.get_node("Env0").map_seed)
	_print_observation(0)

	var played := 0
	var queue: Array[String] = []
	var idle_frames := REPORT_FRAMES
	while not _is_over():
		if queue.is_empty():
			queue = _new_moves()
		if queue.is_empty():
			await _advance(1)
			idle_frames += 1
			if idle_frames == REPORT_FRAMES and not _is_over():
				_print_observation(played)
			continue
		idle_frames = 0
		var move: String = queue.pop_front()
		if move == "q":
			break
		if move.begins_with("g"):
			queue = _steps_to(move) + queue
			continue
		while move == "p" and not _agent.bs.can_place() and not _is_over():
			await _advance(1)
		if _is_over():
			break
		played += 1
		_agent.set_action({"act": ACTIONS.find(move)})
		await _advance(PLACE_FRAMES if move == "p" else MOVE_FRAMES)

	_print_observation(played)
	# Keep the result on screen until the player quits.
	while "q" not in FileAccess.get_file_as_string(_moves_file):
		await physics_frame
	quit()

## The moves appended to the moves file since the last call.
func _new_moves() -> Array[String]:
	var text := FileAccess.get_file_as_string(_moves_file)
	var added := text.substr(_chars_read)
	_chars_read = text.length()
	return _parse_moves(added)

func _parse_moves(text: String) -> Array[String]:
	var moves: Array[String] = []
	for found in RegEx.create_from_string("(?:(\\d+)\\s*)?(g\\d+,\\d+|\\S)").search_all(text):
		var move := found.get_string(2)
		if move.length() == 1 and move not in ACTIONS + "q":
			printerr("Unknown move '%s' is skipped." % move)
			continue
		for i in (int(found.get_string(1)) if found.get_string(1) else 1):
			moves.append(move)
	return moves

## The cursor moves from where the cursor is to the target of a move such as "g6,13".
func _steps_to(move: String) -> Array[String]:
	var steps: Array[String] = []
	var target := Vector2i(int(move.trim_prefix("g").get_slice(",", 0)), int(move.get_slice(",", 1)))
	if maxi(target.x, target.y) >= ObservationEncoder.SIZE:
		printerr("Move '%s' leads off the map and is skipped." % move)
		return steps
	var way := target - _cursor(_agent.get_obs()["vector"])
	for i in absi(way.x):
		steps.append("r" if way.x > 0 else "l")
	for i in absi(way.y):
		steps.append("d" if way.y > 0 else "u")
	return steps

## Column x and row z of the cursor, from the fractions in the observation.
func _cursor(vector: Array) -> Vector2i:
	return Vector2i((Vector2(vector[0], vector[1]) * (ObservationEncoder.SIZE - 1)).round())

func _advance(frames: int) -> void:
	for i in frames:
		await physics_frame

func _is_over() -> bool:
	return _agent.bs.is_over()

# --- Text output -----------------------------------------------------------

## The agent's observation. Equal layers next to each other are printed once, from the top
## down, with x to the right and z down. The first line says how the episode ended, as
## `done` and `info` tell the trainer.
func _print_observation(played: int) -> void:
	var state := "won" if _agent.bs.is_won() else "collapsed" if _agent.bs.is_collapsed() \
		else "out_of_blocks" if _agent.bs.is_out_of_blocks() else "building"
	print("state=%s moves=%d" % [state, played])
	var obs: Dictionary = _agent.get_obs()
	print("cursor: %s" % _cursor(obs["vector"]))
	for i in ObservationEncoder.VECTOR_NAMES.size():
		print("%s: %.3f" % [ObservationEncoder.VECTOR_NAMES[i], obs["vector"][i]])
	print("cells: . empty, # ground, C cube, + next block, = linked plate, p any other plate, s support")
	var grid: PackedByteArray = obs["grid_2d"].hex_decode()
	var size := ObservationEncoder.SIZE
	var top := ObservationEncoder.LAYERS - 1
	while top >= 0:
		var layer := grid.slice(top * size * size, (top + 1) * size * size)
		var bottom := top
		while bottom > 0 and grid.slice((bottom - 1) * size * size, bottom * size * size) == layer:
			bottom -= 1
		print("layers %d to %d (deck = %d)" % [bottom, top, ObservationEncoder.DECK_LAYER])
		if layer.count(layer[0]) == layer.size():
			print("%s everywhere" % CELLS[layer[0]])
		else:
			print("z\\x " + "".join(range(size).map(func(x: int) -> String: return str(x % 10))))
			for z in size:
				print("%3d " % z + "".join(Array(layer.slice(z * size, (z + 1) * size)).map(
					func(v: int) -> String: return CELLS[v])))
		top = bottom - 1
