extends RefCounted
## The state of one environment's grid and the rules that need no physics: which
## cells are filled, where a new block lands, and how close the two cubes are to
## being linked. Holds no nodes, so tests can use it without running the game.
##
## Cells are integer Vector3i (x, y, z), y being the height in voxels.

const BlockSpec := preload("res://src/building/block_spec.gd")

var heights: Array = []          # heights[x][z] = terrain column height
var blue_cell := Vector3i.ZERO   # cell occupied by the blue cube
var red_cell := Vector3i.ZERO    # cell occupied by the red cube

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

func is_occupied(cell: Vector3i) -> bool:
	if _in_anchor_stack(cell, blue_cell) or _in_anchor_stack(cell, red_cell):
		return true
	if blocks.has(cell):
		return true
	if cell.x >= 0 and cell.x < heights.size() and cell.z >= 0 and cell.z < heights.size():
		var h: int = heights[cell.x][cell.z]
		if cell.y >= 0 and cell.y < h:
			return true
	return false

## The anchor cube and the filler cubes beneath it fill the column from the
## terrain top up to (and including) the anchor row.
func _in_anchor_stack(cell: Vector3i, anchor: Vector3i) -> bool:
	return cell.x == anchor.x and cell.z == anchor.z \
		and cell.y >= heights[anchor.x][anchor.z] and cell.y <= anchor.y

# --- Connectivity ----------------------------------------------------------

## In this section a "plate" is any block whose spec has `connects` set.

## True when an unbroken chain of plates links the two cubes.
func is_linked() -> bool:
	for cell in _plates_reachable_from(blue_cell):
		if _chebyshev(cell, red_cell) <= 1:
			return true
	return false

## Symmetric Chebyshev distance between the two slab fronts growing from the
## cubes: min distance between {blue + its connected plates} and {red + its
## connected plates}. Chebyshev includes the y axis, so a decrease only counts
## when the fronts approach at a connectable ("same") level. <= 1 means linked.
func compute_gap() -> int:
	var blue_pts := _plates_reachable_from(blue_cell).keys()
	blue_pts.append(blue_cell)
	var red_pts := _plates_reachable_from(red_cell).keys()
	red_pts.append(red_cell)
	var best := 1 << 30
	for a in blue_pts:
		for b in red_pts:
			best = mini(best, _chebyshev(a, b))
	return best

## Plate cells reachable from a cube via Chebyshev-adjacent plate steps.
func _plates_reachable_from(cube_cell: Vector3i) -> Dictionary:
	var found := {}
	var queue := []
	for cell in blocks:
		if _is_plate(cell) and _chebyshev(cell, cube_cell) <= 1:
			found[cell] = true
			queue.append(cell)
	while not queue.is_empty():
		var c: Vector3i = queue.pop_back()
		for nb in _neighbors(c):
			if _is_plate(nb) and not found.has(nb):
				found[nb] = true
				queue.append(nb)
	return found

func _is_plate(cell: Vector3i) -> bool:
	return blocks.has(cell) and blocks[cell].connects

func _neighbors(c: Vector3i) -> Array:
	var result := []
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				if dx == 0 and dy == 0 and dz == 0:
					continue
				result.append(c + Vector3i(dx, dy, dz))
	return result

func _chebyshev(a: Vector3i, b: Vector3i) -> int:
	return maxi(absi(a.x - b.x), maxi(absi(a.y - b.y), absi(a.z - b.z)))
