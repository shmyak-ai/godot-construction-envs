extends Node3D
## The rules of the tower game. The game gives blocks in a random order, and the player
## chooses where each one goes. The tower must reach TARGET and stand still. The game is lost
## when a block falls or no blocks are left. The origin of this node is a corner of the top of
## the platform.

const BoxBody := preload("res://shared/building/box_body.gd")

const BLOCKS: Array[Dictionary] = [
	{"name": "CUBE", "size": Vector3(1, 1, 1), "color": Color(0.85, 0.30, 0.25)},
	{"name": "BEAM", "size": Vector3(2, 1, 1), "color": Color(0.90, 0.75, 0.25)},
	{"name": "SLAB", "size": Vector3(2, 1, 2), "color": Color(0.30, 0.50, 0.85)},
]

const PLATFORM := 5            # edge length in meters
const TARGET := 13.0           # height above the platform in meters
const GROUPS := 10             # each group has one block of every type, in random order

const FALL_DIST := 0.5         # a block this far below the place where it was put has fallen
const V_STILL := 0.15          # speed under this counts as "at rest"
const STABLE_TIME := 10.0      # a tower of the target height must stay still this long to win
## All blocks must be still this long before the next one can be placed. A new block starts
## at speed 0, so a check of the speed alone would pass at once.
const SETTLE_TIME := 0.25
## Contacts give way by about a millimeter each, so a stack is slightly lower than its blocks.
const HEIGHT_TOLERANCE := 0.05
## A block that reaches less far than this into a column does not count as standing in it.
const OVERLAP_TOLERANCE := 0.1

enum GameState { BUILDING, WON, FALLEN, OUT_OF_BLOCKS }

## Decides the order of the blocks. Set before this node enters the tree.
var map_seed := 0

var state: int = GameState.BUILDING
var _queue: Array[int] = []    # types of the blocks still to place, the current one first
var _cursor := Vector2i(2, 2)  # column (x, z) of the block's corner nearest to the origin
var _turned := false
var _blocks := []              # [{node: RigidBody3D, size: Vector3, spawn_y: float}]
var _settle_timer := 0.0       # how long all blocks have been still since the last placement
var _stable_timer := 0.0       # how long the tower has stood still at the target height

var _ghost: MeshInstance3D

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	for i in GROUPS:
		var group: Array[int] = []
		group.assign(range(BLOCKS.size()))
		while not group.is_empty():
			_queue.append(group.pop_at(rng.randi() % group.size()))
	_ghost = _add_transparent_box(Color(1.0, 1.0, 1.0, 0.4))
	var target := _add_transparent_box(Color(0.2, 1.0, 0.3, 0.2))
	(target.mesh as BoxMesh).size = Vector3(PLATFORM, 0.02, PLATFORM)
	target.position = Vector3(PLATFORM / 2.0, TARGET, PLATFORM / 2.0)

func _add_transparent_box(color: Color) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.material_override = mat
	add_child(box)
	return box

# --- Player API ------------------------------------------------------------

## Move the cursor by `d` columns. Past the edge of the platform it goes on at the opposite edge.
func move_cursor(d: Vector2i) -> void:
	var places := _cursor_places()
	_cursor = Vector2i(posmod(_cursor.x + d.x, places.x), posmod(_cursor.y + d.y, places.y))

## Turn the block by 90 degrees about the vertical axis.
func turn() -> void:
	_turned = not _turned
	_keep_on_platform()

## Set the current block down under the cursor. Does nothing while can_place() is false.
func place() -> void:
	if not can_place():
		return
	var size := current_size()
	var body := BoxBody.make(size, BLOCKS[_queue[0]]["color"])
	body.mass = size.x * size.y * size.z
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.friction = 1.0
	body.position = landing_position()
	add_child(body)
	_blocks.append({"node": body, "size": size, "spawn_y": body.position.y})
	_settle_timer = 0.0
	_queue.pop_front()
	_keep_on_platform()

func can_place() -> bool:
	return state == GameState.BUILDING and not _queue.is_empty() \
		and (_blocks.is_empty() or _settle_timer >= SETTLE_TIME)

func is_over() -> bool:
	return state != GameState.BUILDING

func blocks_left() -> int:
	return _queue.size()

## Name of the block `i` places after the current one, or "-" if there is none.
func block_name(i: int) -> String:
	return BLOCKS[_queue[i]]["name"] if i < _queue.size() else "-"

## Edge lengths of the current block as it is turned now.
func current_size() -> Vector3:
	var size: Vector3 = BLOCKS[_queue[0]]["size"]
	return Vector3(size.z, size.y, size.x) if _turned else size

## Height of the tower above the platform in meters.
func height() -> float:
	var top := 0.0
	for b in _blocks:
		top = maxf(top, _bounds(b).end.y)
	return top

# --- Placement -------------------------------------------------------------

## Center of the current block when it is set down on the highest block below it. Uses where
## the blocks are now, because the tower may have shifted.
func landing_position() -> Vector3:
	var size := current_size()
	var column := Rect2(_cursor, Vector2(size.x, size.z)).grow(-OVERLAP_TOLERANCE)
	var bottom := 0.0
	for b in _blocks:
		var box := _bounds(b)
		if column.intersects(Rect2(box.position.x, box.position.z, box.size.x, box.size.z)):
			bottom = maxf(bottom, box.end.y)
	return Vector3(_cursor.x, bottom, _cursor.y) + size / 2.0

## The smallest upright box around a placed block.
func _bounds(b: Dictionary) -> AABB:
	return (b["node"] as RigidBody3D).transform * AABB(-b["size"] / 2.0, b["size"])

## Number of cursor columns along x and z where the current block fits on the platform.
func _cursor_places() -> Vector2i:
	var size := current_size()
	return Vector2i(PLATFORM + 1 - int(size.x), PLATFORM + 1 - int(size.z))

func _keep_on_platform() -> void:
	if not _queue.is_empty():
		_cursor = _cursor.min(_cursor_places() - Vector2i.ONE)

# --- Win / lose ------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_ghost.visible = state == GameState.BUILDING and not _queue.is_empty()
	if state != GameState.BUILDING:
		return
	if _ghost.visible:
		(_ghost.mesh as BoxMesh).size = current_size()
		_ghost.position = landing_position()

	var still := true
	for b in _blocks:
		var node: RigidBody3D = b["node"]
		if node.position.y <= b["spawn_y"] - FALL_DIST:
			state = GameState.FALLEN
			return
		still = still and node.linear_velocity.length() <= V_STILL

	_settle_timer = _settle_timer + delta if still else 0.0
	var reached := height() >= TARGET - HEIGHT_TOLERANCE
	_stable_timer = _stable_timer + delta if still and reached else 0.0
	if _stable_timer >= STABLE_TIME:
		state = GameState.WON
	elif _queue.is_empty() and not reached and _settle_timer >= SETTLE_TIME:
		state = GameState.OUT_OF_BLOCKS
