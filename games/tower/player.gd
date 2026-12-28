extends CanvasLayer
## Keyboard control and on-screen text for a human player of the tower game.

const BuildSystem := preload("res://games/tower/build_system.gd")

const STATUS := {
	BuildSystem.GameState.BUILDING: "Status: building...",
	BuildSystem.GameState.WON: "THE TOWER STANDS - YOU WIN!   (R to restart)",
	BuildSystem.GameState.FALLEN: "A BLOCK FELL!   (R to restart)",
	BuildSystem.GameState.OUT_OF_BLOCKS: "OUT OF BLOCKS!   (R to restart)",
}

var bs: BuildSystem    # set before this node enters the tree

var _text := Label.new()

func _ready() -> void:
	_text.position = Vector2(16, 16)
	_text.add_theme_color_override("font_outline_color", Color.BLACK)
	_text.add_theme_constant_override("outline_size", 4)
	add_child(_text)

func _process(_delta: float) -> void:
	_text.text = "\n".join([
		"Block: %s   Next: %s   Blocks left: %d" % [bs.block_name(0), bs.block_name(1), bs.blocks_left()],
		"Height: %.1f m of %.0f m" % [bs.height(), bs.TARGET],
		STATUS[bs.state],
		"Map seed: %d" % bs.map_seed,
		"Move: WASD  E/Q  (Shift=fast)   Look: hold Right Mouse",
		"Cursor: Arrows   Tab: turn block   Enter: place   R: restart after the end",
	])

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if bs.is_over():
		if event.keycode == KEY_R:
			get_tree().reload_current_scene()
		return
	if bs.blocks_left() == 0:
		return
	match event.keycode:
		KEY_LEFT: bs.move_cursor(Vector2i(-1, 0))
		KEY_RIGHT: bs.move_cursor(Vector2i(1, 0))
		KEY_UP: bs.move_cursor(Vector2i(0, -1))
		KEY_DOWN: bs.move_cursor(Vector2i(0, 1))
		KEY_TAB: bs.turn()
		KEY_ENTER, KEY_KP_ENTER: bs.place()
