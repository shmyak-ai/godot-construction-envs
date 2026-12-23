extends SceneTree
## Lets Claude Code play a game that the user watches in a window. Prints the map
## and the state as text, because the player cannot see the screen.
##
## DISPLAY=:79 godot --path . --script res://tools/live/play.gd -- --seed=7 --moves_file=<path>
##
## The seed fixes the terrain and the cubes. The game plays the moves that are
## appended to the file while it runs, until the file contains q (quit).
##
## To try moves without a window, add --headless --fixed-fps 60 and give the moves
## as an argument in place of the file: --moves="3r p t 2d p"
##
## Moves: l r u d = cursor -x +x -z +z, t = switch block type, p = place.
## A number repeats the move after it. Spaces are ignored.

const MainScene := preload("res://voxel_terrain.tscn")

const MOVE_FRAMES := 10        # physics frames after a cursor move or type switch
const PLACE_FRAMES := 30       # after placing, so that the block settles first
const REPORT_FRAMES := 70      # after the last move, when a win (1 s at rest) is known
const END_FRAMES := 240        # after the last move, to see a slow collapse

const DIRECTIONS := {
	"l": Vector3i(-1, 0, 0), "r": Vector3i(1, 0, 0),
	"u": Vector3i(0, 0, -1), "d": Vector3i(0, 0, 1),
}

var _bs: Node
var _moves_file := ""
var _chars_read := 0           # how much of the moves file has been played

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame    # nodes added before the first frame are not ready yet
	_moves_file = _argument("moves_file", "")
	if DisplayServer.get_name() != "headless":
		root.size = DisplayServer.screen_get_size()
		root.position = Vector2i.ZERO    # it was centered for its former size
	seed(int(_argument("seed", "1")))
	var main := MainScene.instantiate()
	main.CONTROL_MODE = Sync.ControlModes.HUMAN
	root.add_child(main)
	_bs = main.get_node("Env0/BuildSystem")
	# The viewer can move the camera, but not play.
	main.get_node("Env0/HumanInput").free()
	var controls: Label = main.get_node("Env0/HUD").get_child(0).get_child(-1)
	controls.text = controls.text.get_slice("\n", 0)
	_print_map()

	var played := 0
	var queue := _parse_moves(_argument("moves", ""))
	var idle_frames := 0
	await _advance(MOVE_FRAMES)
	while not _is_over():
		if queue.is_empty():
			queue = _new_moves()
		if queue.is_empty():
			if not _moves_file and idle_frames == END_FRAMES:
				break
			await _advance(1)
			idle_frames += 1
			if _moves_file and idle_frames == REPORT_FRAMES:
				_print_state("building", played)
			continue
		idle_frames = 0
		var move: String = queue.pop_front()
		if move == "q":
			break
		played += 1
		if move == "p":
			_bs.place()
		elif move == "t":
			_bs.toggle_type()
		else:
			_bs.move_cursor(DIRECTIONS[move])
		await _advance(PLACE_FRAMES if move == "p" else MOVE_FRAMES)

	_print_state("won" if _bs.is_won() else "collapsed" if _bs.is_collapsed() else "unfinished", played)
	for cell in _bs.board.blocks:
		print("  %s at %s" % [_bs.board.blocks[cell].display_name, cell])
	# Keep the result on screen until the player quits.
	while _moves_file and "q" not in FileAccess.get_file_as_string(_moves_file):
		await physics_frame
	quit()

func _argument(key: String, default: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % key):
			return arg.trim_prefix("--%s=" % key)
	return default

## The moves appended to the moves file since the last call.
func _new_moves() -> Array[String]:
	if not _moves_file:
		return []
	var text := FileAccess.get_file_as_string(_moves_file)
	var added := text.substr(_chars_read)
	_chars_read = text.length()
	return _parse_moves(added)

func _parse_moves(text: String) -> Array[String]:
	var moves: Array[String] = []
	var count := ""
	for c in text.replace(" ", "").replace("\n", ""):
		if c.is_valid_int():
			count += c
			continue
		if c not in "lrudtpq":
			printerr("Unknown move '%s' is skipped." % c)
			continue
		for i in (int(count) if count else 1):
			moves.append(c)
		count = ""
	return moves

func _advance(frames: int) -> void:
	for i in frames:
		await physics_frame

func _is_over() -> bool:
	return _bs.is_won() or _bs.is_collapsed()

# --- Text output -----------------------------------------------------------

## Terrain heights seen from above, x to the right and z down. B and R mark the cubes.
func _print_map() -> void:
	var board = _bs.board
	print("blue=%s red=%s" % [board.blue_cell, board.red_cell])
	var size: int = board.heights.size()
	print("z\\x " + "".join(range(size).map(func(x: int) -> String: return "%3d" % x)))
	for z in size:
		var line := "%3d " % z
		for x in size:
			var mark := str(board.heights[x][z])
			if x == board.blue_cell.x and z == board.blue_cell.z:
				mark = "B"
			elif x == board.red_cell.x and z == board.red_cell.z:
				mark = "R"
			line += "%3s" % mark
		print(line)

func _print_state(state: String, played: int) -> void:
	print("state=%s moves=%d gap=%d cursor=%s type=%s" % [
		state, played, _bs.board.compute_gap(), _bs.cursor_cell(),
		_bs.BLOCKS[_bs.current_block_type()].display_name])
