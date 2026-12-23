extends Node3D
## Bridge build system: a 1 m grid cursor, a ghost preview, and placement of
## two physics block types (plate / support). Watches for the win (plates link
## the blue and red cubes and the structure stays standing) and the loss (any
## placed block falls or topples = collapse).

## The cursor, the selected type, the placed blocks or the state has changed.
signal changed

const Board := preload("res://src/building/board.gd")
const BlockSpec := preload("res://src/building/block_spec.gd")

## The block types a player can choose, in the order that toggle_type() cycles.
const BLOCKS: Array[BlockSpec] = [
	preload("res://src/building/blocks/plate.tres"),
	preload("res://src/building/blocks/support.tres"),
]

# --- Set by environment.gd before this node enters the tree ---
var board := Board.new()         # grid state and rules (terrain, cubes, blocks)

enum GameState { BUILDING, WON, COLLAPSED }

const FAIL_Y := -3.0          # below this = block fell off the world
const COLLAPSE_DIST := 1.0    # moved this far from where placed = toppled
const V_STILL := 0.15         # speed under this counts as "at rest"
const STABLE_TIME := 1.0      # must stay connected + still this long to win

var _cursor := Vector3i.ZERO
var _current := 0          # see current_block_type()
var _state: int = GameState.BUILDING
var _stable_timer := 0.0

var _blocks := []          # [{node: RigidBody3D, spawn: Vector3, cell: Vector3i}]

var _ghost: MeshInstance3D

func _ready() -> void:
	_cursor = board.blue_cell
	_make_ghost()

# --- Placement -------------------------------------------------------------

## Drop a block of the selected type at the cursor. Does nothing where the rules
## of the board don't allow it.
func place() -> void:
	if not can_place():
		return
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

	_blocks.append({"node": body, "spawn": pos, "cell": cell})
	board.add_block(cell, spec)
	changed.emit()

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
	changed.emit()

# --- Ghost -----------------------------------------------------------------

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

# --- Player API ------------------------------------------------------------
# The keyboard (human_input.gd) and the RL agent (rl_agent_controller.gd) both
# play through these methods.

## Move the cursor by `d`. It stays where it is at the edge of the terrain.
func move_cursor(d: Vector3i) -> void:
	if not board.has_column(_cursor + d):
		return
	_cursor += d
	changed.emit()

func toggle_type() -> void:
	_current = (_current + 1) % BLOCKS.size()
	(_ghost.mesh as BoxMesh).size = BLOCKS[_current].size
	changed.emit()

func cursor_cell() -> Vector3i:
	return _cursor

## True if place() would add a block now.
func can_place() -> bool:
	return board.can_place(board.resolve(_cursor), BLOCKS[_current])

## How the placed blocks move, one entry per block: the cell it was placed in, its
## distance from there in meters and its speed in m/s.
func block_motions() -> Array[Dictionary]:
	var motions: Array[Dictionary] = []
	for b in _blocks:
		var node: RigidBody3D = b["node"]
		motions.append({
			"cell": b["cell"],
			"shift": node.position.distance_to(b["spawn"]),
			"speed": node.linear_velocity.length(),
		})
	return motions

## Index in BLOCKS of the selected type.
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
	changed.emit()
