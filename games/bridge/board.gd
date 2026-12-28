extends RefCounted
## The state of one environment's grid and the rules that need no physics: which
## blocks stand where, where a new block lands, and how close the two cubes are to
## being linked. Holds no nodes, so tests can use it without running the game.
##
## Two kinds of Vector3i (x, y, z) are used here. In a cell, as in `blue_cell`, y is
## in meters. In a spot, y is the bottom of a block in levels of 0.1 m, so that thin
## and tall blocks can stand on each other without a gap.

const BlockSpec := preload("res://games/bridge/block_spec.gd")

## A cube is as tall as a support with a plate on it. So its top reaches this far,
## in meters, into the cell above, level with the top of a plate in that layer.
const CUBE_RISE := 0.1

const LEVELS_PER_METER := 10

## Blocks of all types together that can be placed in one game. Enough for supports with a
## plate on top on every map.
const MAX_BLOCKS := 130

var heights: Array = []          # heights[x][z] = terrain column height
var blue_cell := Vector3i.ZERO   # cell that the top of the blue cube reaches into
var red_cell := Vector3i.ZERO    # the same for the red cube; its y is the deck level

var blocks: Dictionary[Vector3i, BlockSpec] = {}   # placed blocks by spot
var _tops: Dictionary[Vector2i, int] = {}          # top level of each column with blocks
var _top_plates: Dictionary[Vector2i, int] = {}    # level of the uppermost plate of each column

## Set the terrain and cube cells. Placed blocks are kept; see clear_blocks().
func set_world(p_heights: Array, p_blue_cell: Vector3i, p_red_cell: Vector3i) -> void:
	heights = p_heights
	blue_cell = p_blue_cell
	red_cell = p_red_cell

## Put a block on top of the column of `cell`. Returns the spot where it stands.
func add_block(cell: Vector3i, spec: BlockSpec) -> Vector3i:
	var spot := landing_spot(cell)
	blocks[spot] = spec
	var column := Vector2i(cell.x, cell.z)
	_tops[column] = spot.y + levels_of(spec)
	if spec.connects:
		_top_plates[column] = spot.y
	return spot

## Height of a block in levels.
static func levels_of(spec: BlockSpec) -> int:
	return roundi(spec.size.y * LEVELS_PER_METER)

## How many more blocks can be placed in this game.
func blocks_left() -> int:
	return MAX_BLOCKS - blocks.size()

func clear_blocks() -> void:
	blocks.clear()
	_tops.clear()
	_top_plates.clear()

# --- Columns ---------------------------------------------------------------

## The spot of the next block in the column of `cell`: directly on the highest block,
## cube or ground there. The y of `cell` does not matter.
func landing_spot(cell: Vector3i) -> Vector3i:
	var column := Vector2i(cell.x, cell.z)
	var top: int
	if _tops.has(column):
		top = _tops[column]
	elif _is_in_column(blue_cell, column) or _is_in_column(red_cell, column):
		top = roundi((blue_cell.y + CUBE_RISE) * LEVELS_PER_METER)
	else:
		top = heights[cell.x][cell.z] * LEVELS_PER_METER
	return Vector3i(cell.x, top, cell.z)

func _is_in_column(cell: Vector3i, column: Vector2i) -> bool:
	return cell.x == column.x and cell.z == column.y

## True if the cell is above or inside the terrain, not beside it.
func has_column(cell: Vector3i) -> bool:
	return cell.x >= 0 and cell.x < heights.size() and cell.z >= 0 and cell.z < heights.size()

# --- Connectivity ----------------------------------------------------------

## In this section a "plate" is any block whose spec has `connects` set. Only the uppermost
## plate of a column links, also when supports stand on it. Two of them link when their
## columns are side by side and they are at most MAX_RISE levels apart, at any height.
## Corners don't count. A cube counts as a plate level with its top.

const MAX_RISE := 2

const SIDES: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]

## True when an unbroken chain of plates links the two cubes.
func is_linked() -> bool:
	var red_plates := _plates_reachable_from(red_cell)
	for spot in _plates_reachable_from(blue_cell):
		if red_plates.has(spot):
			return true
	return false

## Spots of all plates that a chain links to the blue or the red cube.
func linked_plates() -> Dictionary:
	return _plates_reachable_from(blue_cell).merged(_plates_reachable_from(red_cell))

## Steps between the two bridge fronts growing from the cubes: the smallest
## distance between {blue + its connected plates} and {red + its connected
## plates}, see _distance(). 0 once a chain of plates links the cubes.
func compute_gap() -> int:
	var blue_pts := _plates_reachable_from(blue_cell).keys()
	blue_pts.append(_cube_spot(blue_cell))
	var red_pts := _plates_reachable_from(red_cell).keys()
	red_pts.append(_cube_spot(red_cell))
	var best := 1 << 30
	for a in blue_pts:
		for b in red_pts:
			best = mini(best, _distance(a, b))
	return best

## True if a flat bridge between the cubes exists that needs no stack of more than
## `max_stack` supports. Ignores the blocks already placed.
func has_route(max_stack: int) -> bool:
	var seen := {blue_cell: true}
	var queue: Array[Vector3i] = [blue_cell]
	while not queue.is_empty():
		var c: Vector3i = queue.pop_back()
		for side in SIDES:
			var nb := c + side
			if nb == red_cell:
				# Touching cubes still need a plate, so they are no route.
				if c != blue_cell:
					return true
				continue
			if seen.has(nb) or not has_column(nb):
				continue
			var stack: int = nb.y - heights[nb.x][nb.z]
			if stack >= 0 and stack <= max_stack:
				seen[nb] = true
				queue.append(nb)
	return false

## Spots of the plates that a chain of plates links to a cube.
func _plates_reachable_from(cube_cell: Vector3i) -> Dictionary:
	var found := {}
	var queue: Array[Vector3i] = [_cube_spot(cube_cell)]
	while not queue.is_empty():
		var s: Vector3i = queue.pop_back()
		for side in SIDES:
			var column := Vector2i(s.x + side.x, s.z + side.z)
			if not _top_plates.has(column):
				continue
			var nb := Vector3i(column.x, _top_plates[column], column.y)
			if absi(nb.y - s.y) <= MAX_RISE and not found.has(nb):
				found[nb] = true
				queue.append(nb)
	return found

## The spot of a plate level with the top of the cube.
func _cube_spot(cube_cell: Vector3i) -> Vector3i:
	return Vector3i(cube_cell.x, cube_cell.y * LEVELS_PER_METER, cube_cell.z)

## Fewest steps that a chain could need between two spots: the columns between them, counted
## sideways, or more if the difference in height needs more steps.
func _distance(a: Vector3i, b: Vector3i) -> int:
	return maxi(absi(a.x - b.x) + absi(a.z - b.z), ceili(absf(a.y - b.y) / MAX_RISE))
