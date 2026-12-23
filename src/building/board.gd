extends RefCounted
## The state of one environment's grid and the rules that need no physics: which
## cells are filled, where a new block lands, and how close the two cubes are to
## being linked. Holds no nodes, so tests can use it without running the game.
##
## Cells are integer Vector3i (x, y, z), y being the height in voxels.

const BlockSpec := preload("res://src/building/block_spec.gd")

## A cube is as tall as a support with a plate on it. So its top reaches this far,
## in meters, into the cell above, level with the top of a plate in that layer.
const CUBE_RISE := 0.1

var heights: Array = []          # heights[x][z] = terrain column height
var blue_cell := Vector3i.ZERO   # cell that the top of the blue cube reaches into
var red_cell := Vector3i.ZERO    # the same for the red cube; its y is the deck level

var blocks: Dictionary[Vector3i, BlockSpec] = {}   # placed blocks by cell

## Set the terrain and cube cells. Placed blocks are kept; see clear_blocks().
func set_world(p_heights: Array, p_blue_cell: Vector3i, p_red_cell: Vector3i) -> void:
	heights = p_heights
	blue_cell = p_blue_cell
	red_cell = p_red_cell

func add_block(cell: Vector3i, spec: BlockSpec) -> void:
	blocks[cell] = spec

func clear_blocks() -> void:
	blocks.clear()

# --- Occupancy -------------------------------------------------------------

## The cell where a block placed at `cell` ends up.
func resolve(cell: Vector3i) -> Vector3i:
	var c := cell
	if is_occupied(c):
		# "If a block is already there, put the new one just above."
		while is_occupied(c):
			c.y += 1
		return c
	# Empty cell: let the block settle onto the first surface below it, so a
	# block carried out over a hollow rests on the ground instead of floating
	# in mid-air and falling (which would end the game).
	while c.y > 0 and not is_occupied(c - Vector3i(0, 1, 0)):
		c.y -= 1
	return c

## True if a block that lands at `cell` is allowed there. The deck of the bridge
## is flat: plates lie only level with the tops of the cubes, supports only below. So
## nothing is ever built on top of a plate.
func can_place(cell: Vector3i, spec: BlockSpec) -> bool:
	if not has_column(cell):
		return false
	return cell.y == blue_cell.y if spec.connects else cell.y < blue_cell.y

## True if the cell is above or inside the terrain, not beside it.
func has_column(cell: Vector3i) -> bool:
	return cell.x >= 0 and cell.x < heights.size() and cell.z >= 0 and cell.z < heights.size()

func is_occupied(cell: Vector3i) -> bool:
	if _in_anchor_stack(cell, blue_cell) or _in_anchor_stack(cell, red_cell):
		return true
	if blocks.has(cell):
		return true
	if has_column(cell):
		var h: int = heights[cell.x][cell.z]
		if cell.y >= 0 and cell.y < h:
			return true
	return false

## The anchor cube and the filler cubes beneath it fill the column from the
## terrain top up to (and including) the cell that the anchor cube reaches into.
func _in_anchor_stack(cell: Vector3i, anchor: Vector3i) -> bool:
	return cell.x == anchor.x and cell.z == anchor.z \
		and cell.y >= heights[anchor.x][anchor.z] and cell.y <= anchor.y

# --- Connectivity ----------------------------------------------------------

## In this section a "plate" is any block whose spec has `connects` set. Plates
## and cubes touch when they share a side on the same level; corners don't count.

const SIDES: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]

## True when an unbroken chain of plates links the two cubes.
func is_linked() -> bool:
	for cell in _plates_reachable_from(blue_cell):
		if _distance(cell, red_cell) == 1:
			return true
	return false

## Steps between the two bridge fronts growing from the cubes: the smallest
## distance between {blue + its connected plates} and {red + its connected
## plates}, counted along the grid. 0 once a chain of plates links the cubes.
func compute_gap() -> int:
	var blue_pts := _plates_reachable_from(blue_cell).keys()
	blue_pts.append(blue_cell)
	var red_pts := _plates_reachable_from(red_cell).keys()
	red_pts.append(red_cell)
	var best := 1 << 30
	for a in blue_pts:
		for b in red_pts:
			best = mini(best, _distance(a, b))
	return best

## True if a bridge between the cubes exists that needs no stack of more than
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

## Plate cells reachable from a cube by steps from side to side.
func _plates_reachable_from(cube_cell: Vector3i) -> Dictionary:
	var found := {}
	var queue: Array[Vector3i] = [cube_cell]
	while not queue.is_empty():
		var c: Vector3i = queue.pop_back()
		for side in SIDES:
			var nb := c + side
			if blocks.has(nb) and blocks[nb].connects and not found.has(nb):
				found[nb] = true
				queue.append(nb)
	return found

func _distance(a: Vector3i, b: Vector3i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y) + absi(a.z - b.z)
