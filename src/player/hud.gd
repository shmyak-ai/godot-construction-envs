extends CanvasLayer
## On-screen text for one environment: the selected block, the cursor, the blocks
## left, the state of the game, the seed of the map and the controls. Only reads the game.

const BlockSpec := preload("res://src/building/block_spec.gd")

# Set before this node enters the tree.
var bs: Node      # BuildSystem
var world: Node   # BridgeEnvironment

var _type: Label
var _cursor: Label
var _blocks_left: Label
var _status: Label
var _seed: Label

func _ready() -> void:
	var box := VBoxContainer.new()
	box.position = Vector2(16, 16)
	add_child(box)
	_type = _new_label(box)
	_cursor = _new_label(box)
	_blocks_left = _new_label(box)
	_status = _new_label(box)
	_seed = _new_label(box)
	var controls := _new_label(box)
	controls.text = "Move: WASD  E/Q  (Shift=fast)   Look: hold Right Mouse\nCursor: Arrows   Tab: switch block   Enter: place   R: restart"
	bs.changed.connect(_refresh)
	_refresh()

func _new_label(parent: Node) -> Label:
	var l := Label.new()
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 4)
	parent.add_child(l)
	return l

func _refresh() -> void:
	_seed.text = "Map seed: %d" % world.map_seed
	var spec: BlockSpec = bs.BLOCKS[bs.current_block_type()]
	var dims: Array[String] = []
	for length in [spec.size.x, spec.size.y, spec.size.z]:
		dims.append(String.num(length, 2).trim_suffix(".0"))
	_type.text = "Block: %s (%s)" % [spec.display_name, " x ".join(dims)]
	var c: Vector3i = bs.cursor_cell()
	_cursor.text = "Cursor: (%d, %d)  ->  lands at %.1f m" % [
		c.x, c.z, float(bs.board.landing_spot(c).y) / bs.board.LEVELS_PER_METER]
	_blocks_left.text = "Blocks left: %d" % bs.board.blocks_left()
	if bs.is_won():
		_status.text = "CONNECTED - YOU WIN!   (R to restart)"
	elif bs.is_collapsed():
		_status.text = "COLLAPSED!   (R to restart)"
	elif bs.is_out_of_blocks():
		_status.text = "OUT OF BLOCKS!   (R to restart)"
	else:
		_status.text = "Status: building..."
