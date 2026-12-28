extends Node3D
## Bridge build system: a 1 m grid cursor, a ghost preview, and placement of
## two physics block types (plate / support). Watches for the win (plates link
## the blue and red cubes and the structure stays standing) and the loss (any
## placed block falls or topples = collapse, or no blocks are left before the cubes are
## linked). A new block can be placed only while the others are stable.

## The cursor, the selected type, the placed blocks or the state has changed.
signal changed

const Board := preload("res://games/bridge/board.gd")
const BlockSpec := preload("res://games/bridge/block_spec.gd")
const BoxBody := preload("res://shared/building/box_body.gd")

## The block types a player can choose, in the order that toggle_type() cycles.
const BLOCKS: Array[BlockSpec] = [
	preload("res://games/bridge/blocks/plate.tres"),
	preload("res://games/bridge/blocks/support.tres"),
]

# --- Set by environment.gd before this node enters the tree ---
var board := Board.new()         # grid state and rules (terrain, cubes, blocks)

enum GameState { BUILDING, WON, COLLAPSED, OUT_OF_BLOCKS }

const FAIL_Y := -3.0          # below this = block fell off the world
const COLLAPSE_DIST := 0.2    # moved this far from where placed = collapse
const V_STILL := 0.15         # speed under this counts as "at rest"
const STABLE_TIME := 10.0     # must stay connected + still this long to win
## All blocks must be still this long before the next one can be placed. A new block starts
## at speed 0, so a check of the speed alone would pass at once.
const SETTLE_TIME := 0.25

## Color of the plates that a chain links to a cube: the same plates that the observation
## marks as LINKED. All other blocks have the color of their BlockSpec.
const LINKED_COLOR := Color(0.1, 0.85, 0.95)

var _cursor := Vector3i.ZERO
var _current := 0          # see current_block_type()
var _state: int = GameState.BUILDING
var _stable_timer := 0.0
var _settle_timer := 0.0   # how long all blocks have been still since the last placement

var _blocks := []          # [{node: RigidBody3D, spawn: Vector3, cell: Vector3i}], cell = spot in Board

var _ghost: MeshInstance3D

func _ready() -> void:
	_cursor = board.blue_cell
	_make_ghost()

# --- Placement -------------------------------------------------------------

## Put a block of the selected type on top of the column under the cursor. Does nothing
## while can_place() is false.
func place() -> void:
	if not can_place():
		return
	var spec := BLOCKS[_current]

	var body := BoxBody.make(spec.size, spec.color)
	var phys := PhysicsMaterial.new()
	phys.friction = 1.0
	body.physics_material_override = phys

	var spot := board.add_block(_cursor, spec)
	var pos := _world_pos(spot, spec)
	body.position = pos
	add_child(body)

	_blocks.append({"node": body, "spawn": pos, "cell": spot})
	_color_blocks()
	_settle_timer = 0.0
	changed.emit()

## True when a block is left and all placed blocks have been still for SETTLE_TIME.
func can_place() -> bool:
	return board.blocks_left() > 0 and (_blocks.is_empty() or _settle_timer >= SETTLE_TIME)

## Goes through all blocks, because a new plate can link or cut off many others.
func _color_blocks() -> void:
	var linked := board.linked_plates()
	for b in _blocks:
		var mesh: MeshInstance3D = b["node"].get_child(0)
		(mesh.material_override as StandardMaterial3D).albedo_color = \
			LINKED_COLOR if linked.has(b["cell"]) else board.blocks[b["cell"]].color

## Center of a block that stands at a spot of the board.
func _world_pos(spot: Vector3i, spec: BlockSpec) -> Vector3:
	var bottom := float(spot.y) / Board.LEVELS_PER_METER
	return Vector3(spot.x + 0.5, bottom + spec.size.y / 2.0, spot.z + 0.5)

# --- Win / lose ------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_ghost.visible = _state == GameState.BUILDING
	if _state != GameState.BUILDING:
		return
	# Positions are kept local to this BuildSystem so they stay correct when the
	# environment is placed at an X/Z offset (one of many in the same scene).
	_ghost.position = _world_pos(board.landing_spot(_cursor), BLOCKS[_current])

	for b in _blocks:
		var node: RigidBody3D = b["node"]
		if node.position.y < FAIL_Y or node.position.distance_to(b["spawn"]) > COLLAPSE_DIST:
			_set_state(GameState.COLLAPSED)
			return

	var still := _all_still()
	_settle_timer = _settle_timer + delta if still else 0.0
	if board.is_linked() and still:
		_stable_timer += delta
		if _stable_timer >= STABLE_TIME:
			_set_state(GameState.WON)
	else:
		_stable_timer = 0.0
		if board.blocks_left() == 0 and not board.is_linked() and _settle_timer >= SETTLE_TIME:
			_set_state(GameState.OUT_OF_BLOCKS)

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

## Move the cursor by `d`. Past the edge of the terrain it goes on at the opposite edge.
func move_cursor(d: Vector3i) -> void:
	_cursor += d
	_cursor.x = posmod(_cursor.x, board.heights.size())
	_cursor.z = posmod(_cursor.z, board.heights.size())
	changed.emit()

func toggle_type() -> void:
	_current = (_current + 1) % BLOCKS.size()
	(_ghost.mesh as BoxMesh).size = BLOCKS[_current].size
	changed.emit()

func cursor_cell() -> Vector3i:
	return _cursor

## How the placed blocks move, one entry per block: its spot on the board (`cell`),
## its distance from there in meters and its speed in m/s.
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

## How long the finished bridge has stood still, as a fraction of the time it has to.
func rest_fraction() -> float:
	return _stable_timer / STABLE_TIME

## Index in BLOCKS of the selected type.
func current_block_type() -> int:
	return _current

func is_won() -> bool:
	return _state == GameState.WON

func is_collapsed() -> bool:
	return _state == GameState.COLLAPSED

func is_out_of_blocks() -> bool:
	return _state == GameState.OUT_OF_BLOCKS

## True when the game is won or lost.
func is_over() -> bool:
	return _state != GameState.BUILDING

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
	_settle_timer = 0.0
	changed.emit()
