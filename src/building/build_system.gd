extends Node3D
## Bridge build system: a 1 m grid cursor, a ghost preview, and placement of
## two physics block types (plate / support). Watches for the win (plates link
## the blue and red cubes and the structure stays standing) and the loss (any
## placed block falls or topples = collapse).

const Board := preload("res://src/building/board.gd")
const BlockSpec := preload("res://src/building/block_spec.gd")

## The block types a player can choose, in the order that toggle_type() cycles.
const BLOCKS: Array[BlockSpec] = [
	preload("res://src/building/blocks/plate.tres"),
	preload("res://src/building/blocks/support.tres"),
]

# --- Set by environment.gd before this node enters the tree ---
var board := Board.new()         # grid state and rules (terrain, cubes, blocks)
var show_hud := true             # only one env draws the on-screen HUD overlay

enum GameState { BUILDING, WON, COLLAPSED }

const FAIL_Y := -3.0          # below this = block fell off the world
const COLLAPSE_DIST := 1.0    # moved this far from where placed = toppled
const V_STILL := 0.15         # speed under this counts as "at rest"
const STABLE_TIME := 1.0      # must stay connected + still this long to win

# --- RL observation image (godot_rl_agents) --------------------------------
# A top-down, multi-channel uint8 "image" of the board, one pixel per grid
# cell (native GRID x GRID, no padding). Each pixel stores a top-surface height
# in 0.1 m units (0 = empty), matching the smallest object (0.1 m plates) while
# terrain steps are 1 m.
const IMG_SIZE := 25
const IMG_CHANNELS := 6        # terrain, cubes, supports, slabs, cursor, block type
const HEIGHT_UNIT := 0.1       # discretization: 1 byte = 0.1 m (max 25.5 m)

var _cursor := Vector3i.ZERO
var _current := 0          # index in BLOCKS of the selected type
var _state: int = GameState.BUILDING
var _stable_timer := 0.0

var _blocks := []          # [{node: RigidBody3D, spawn: Vector3}]

var _ghost: MeshInstance3D
var _hud_type: Label
var _hud_cursor: Label
var _hud_status: Label

func _ready() -> void:
	_cursor = board.blue_cell
	_make_ghost()
	if show_hud:
		_make_hud()
	_update_hud()

# --- Input -----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_R:
		if _state != GameState.BUILDING:
			get_tree().reload_current_scene()
		return
	if _state != GameState.BUILDING:
		return
	match event.keycode:
		KEY_LEFT: _cursor.x -= 1
		KEY_RIGHT: _cursor.x += 1
		KEY_UP: _cursor.z -= 1
		KEY_DOWN: _cursor.z += 1
		KEY_TAB:
			toggle_type()
		KEY_ENTER, KEY_KP_ENTER:
			_place()
	_update_hud()

# --- Placement -------------------------------------------------------------

func _place() -> void:
	var cell := board.resolve(_cursor)
	var spec := BLOCKS[_current]

	var body := RigidBody3D.new()
	var phys := PhysicsMaterial.new()
	phys.friction = 1.0
	body.physics_material_override = phys

	var mesh := BoxMesh.new()
	mesh.size = spec.size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = spec.color
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	body.add_child(mi)

	var shape := BoxShape3D.new()
	shape.size = spec.size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)

	var pos := _world_pos(cell, spec)
	body.position = pos
	add_child(body)

	_blocks.append({"node": body, "spawn": pos})
	board.add_block(cell, spec)

## Center of a block that stands on the floor of its cell.
func _world_pos(cell: Vector3i, spec: BlockSpec) -> Vector3:
	return Vector3(cell.x + 0.5, cell.y + spec.size.y / 2.0, cell.z + 0.5)

# --- Win / lose ------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_ghost.visible = _state == GameState.BUILDING
	if _state != GameState.BUILDING:
		return
	# Positions are kept local to this BuildSystem so they stay correct when the
	# environment is placed at an X/Z offset (one of many in the same scene).
	_ghost.position = _world_pos(board.resolve(_cursor), BLOCKS[_current])

	for b in _blocks:
		var node: RigidBody3D = b["node"]
		if node.position.y < FAIL_Y or node.position.distance_to(b["spawn"]) > COLLAPSE_DIST:
			_set_state(GameState.COLLAPSED)
			return

	if board.is_linked() and _all_still():
		_stable_timer += delta
		if _stable_timer >= STABLE_TIME:
			_set_state(GameState.WON)
	else:
		_stable_timer = 0.0

func _all_still() -> bool:
	for b in _blocks:
		if (b["node"] as RigidBody3D).linear_velocity.length() > V_STILL:
			return false
	return true

func _set_state(state: int) -> void:
	_state = state
	_update_hud()

# --- Ghost + HUD -----------------------------------------------------------

func _make_ghost() -> void:
	_ghost = MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = BLOCKS[_current].size
	_ghost.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 1.0, 1.0, 0.4)
	_ghost.material_override = mat
	add_child(_ghost)

func _make_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var box := VBoxContainer.new()
	box.position = Vector2(16, 16)
	layer.add_child(box)
	_hud_type = _new_label(box)
	_hud_cursor = _new_label(box)
	_hud_status = _new_label(box)
	var controls := _new_label(box)
	controls.text = "Move: WASD  E/Q  (Shift=fast)   Look: hold Right Mouse\nCursor: Arrows   Tab: switch block   Enter: place   R: restart"

func _new_label(parent: Node) -> Label:
	var l := Label.new()
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 4)
	parent.add_child(l)
	return l

func _update_hud() -> void:
	if not show_hud:
		return
	var spec := BLOCKS[_current]
	var dims: Array[String] = []
	for length in [spec.size.x, spec.size.y, spec.size.z]:
		dims.append(String.num(length, 2).trim_suffix(".0"))
	_hud_type.text = "Block: %s (%s)" % [spec.display_name, " x ".join(dims)]
	var rc := board.resolve(_cursor)
	_hud_cursor.text = "Cursor: (%d, %d, %d)  ->  lands at y=%d" % [_cursor.x, _cursor.y, _cursor.z, rc.y]
	match _state:
		GameState.WON: _hud_status.text = "CONNECTED - YOU WIN!   (R to restart)"
		GameState.COLLAPSED: _hud_status.text = "COLLAPSED!   (R to restart)"
		_: _hud_status.text = "Status: building..."

# --- RL agent API (driven by rl_agent_controller.gd) -----------------------
# These mirror the keyboard actions so a training agent and a human use the
# same placement code path.

func move_cursor(d: Vector3i) -> void:
	_cursor += d
	_update_hud()

func toggle_type() -> void:
	_current = (_current + 1) % BLOCKS.size()
	(_ghost.mesh as BoxMesh).size = BLOCKS[_current].size
	_update_hud()

func place() -> void:
	_place()
	_update_hud()

func current_block_type() -> int:
	return _current

func is_won() -> bool:
	return _state == GameState.WON

func is_collapsed() -> bool:
	return _state == GameState.COLLAPSED

## Clear all placed blocks and game state for a fresh episode. Terrain and cube
## cells are refreshed separately by environment.generate_world() before this.
func rl_reset() -> void:
	for b in _blocks:
		(b["node"] as Node).queue_free()
	_blocks.clear()
	board.clear_blocks()
	_cursor = board.blue_cell
	_state = GameState.BUILDING
	_stable_timer = 0.0
	if _ghost:
		_update_hud()

## [channels, height, width] of the observation image, for get_obs_space().
func obs_image_shape() -> Array:
	return [IMG_CHANNELS, IMG_SIZE, IMG_SIZE]

## IMG_CHANNELS x IMG_SIZE x IMG_SIZE uint8 buffer, channel-major, ready to
## hex_encode() and send under a "..._2d" obs key.
func build_obs_image() -> PackedByteArray:
	var buf := PackedByteArray()
	buf.resize(IMG_CHANNELS * IMG_SIZE * IMG_SIZE)  # resize() zero-fills

	# ch0: terrain top height
	for x in board.heights.size():
		for z in board.heights.size():
			_set_px(buf, 0, x, z, _enc(float(board.heights[x][z])))
	# ch1: blue/red cube top surfaces (cube base on its column top, 1 m tall)
	_set_px(buf, 1, board.blue_cell.x, board.blue_cell.z, _enc(float(board.blue_cell.y) + 1.0))
	_set_px(buf, 1, board.red_cell.x, board.red_cell.z, _enc(float(board.red_cell.y) + 1.0))
	# ch2 (supports) and ch3 (plates): highest block top per column
	for cell in board.blocks:
		var spec := board.blocks[cell]
		_max_px(buf, spec.obs_channel, cell.x, cell.z, _enc(cell.y + spec.size.y))
	# ch4: cursor cell, encoded with the height its next block would land at
	# (climbs as that column fills); >=1 so the cursor is always visible.
	_set_px(buf, 4, _cursor.x, _cursor.z, maxi(1, _enc(float(board.resolve(_cursor).y))))
	# ch5: selected block type as a constant plane, spread evenly over 0..255 in
	# the order of BLOCKS (0 = plate, 255 = support)
	var type_val := _current * 255 / (BLOCKS.size() - 1)
	var base := 5 * IMG_SIZE * IMG_SIZE
	for i in IMG_SIZE * IMG_SIZE:
		buf[base + i] = type_val
	return buf

func _enc(height_m: float) -> int:
	return clampi(int(round(height_m / HEIGHT_UNIT)), 0, 255)

func _px_index(c: int, x: int, z: int) -> int:
	return c * IMG_SIZE * IMG_SIZE + z * IMG_SIZE + x

func _set_px(buf: PackedByteArray, c: int, x: int, z: int, v: int) -> void:
	if x < 0 or x >= IMG_SIZE or z < 0 or z >= IMG_SIZE:
		return
	buf[_px_index(c, x, z)] = v

func _max_px(buf: PackedByteArray, c: int, x: int, z: int, v: int) -> void:
	if x < 0 or x >= IMG_SIZE or z < 0 or z >= IMG_SIZE:
		return
	var i := _px_index(c, x, z)
	if v > buf[i]:
		buf[i] = v
