extends Node
## Keyboard control of one environment. Calls the same BuildSystem methods as the
## RL agent, so both play by the same rules.

var bs: Node      # BuildSystem, set before this node enters the tree

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if bs.is_won() or bs.is_collapsed():
		if event.keycode == KEY_R:
			get_tree().reload_current_scene()
		return
	match event.keycode:
		KEY_LEFT: bs.move_cursor(Vector3i(-1, 0, 0))
		KEY_RIGHT: bs.move_cursor(Vector3i(1, 0, 0))
		KEY_UP: bs.move_cursor(Vector3i(0, 0, -1))
		KEY_DOWN: bs.move_cursor(Vector3i(0, 0, 1))
		KEY_TAB: bs.toggle_type()
		KEY_ENTER, KEY_KP_ENTER: bs.place()
