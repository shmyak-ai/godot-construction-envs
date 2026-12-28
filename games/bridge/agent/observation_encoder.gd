extends RefCounted
## Turns the board into the RL observation: a 3D uint8 grid with the type of what fills
## each cell, and a small vector with what the grid can't hold. A cell is 1 m wide and
## 0.1 m high, as high as a plate. The layers are counted from the deck, the level of the
## cube tops, so the deck is always the same layer. games/bridge/docs/trainer_env_wrapper.md
## describes both parts for the trainer; keep it in step.

const Board := preload("res://games/bridge/board.gd")
const BlockSpec := preload("res://games/bridge/block_spec.gd")

const SIZE := 25               # columns per side, equal to BridgeEnvironment.GRID
const LAYERS := 65
## Reaches down to the foot of the highest stack of supports that the river needs. The
## layers above the deck show plates laid on it and the cursor over a finished column.
const DECK_LAYER := 60

## Values of a cell. The values from 5 on are BlockSpec.obs_code of the block types.
const EMPTY := 0
const GROUND := 1
const CUBE := 2
const NEXT_BLOCK := 3          # empty, but the next block would fill it
const LINKED := 4              # a plate that a chain of plates links to a cube

const VECTOR_NAMES: Array[String] = [
	"cursor x", "cursor z", "landing height", "block type", "shift", "speed",
	"time at rest", "steps left", "can place"]
const MAX_SPEED := 1.0         # m/s, shown as 1 in the vector

## [layers, z, x] of the grid.
static func grid_shape() -> Array:
	return [LAYERS, SIZE, SIZE]

## The grid as a buffer, from the lowest layer up. `cursor` is the cursor's cell and
## `selected` the block type that would be placed there.
static func encode_grid(board: Board, cursor: Vector3i, selected: BlockSpec) -> PackedByteArray:
	var lowest := _lowest_level(board)
	var grid := PackedByteArray()
	var ground := PackedByteArray()
	for level in range(lowest, lowest + LAYERS):
		# The ground is level in steps of 1 m, so the layers of one meter are equal.
		if ground.is_empty() or posmod(level, Board.LEVELS_PER_METER) == 0:
			ground = _ground_layer(board, level)
		grid.append_array(ground)
	for cube in [board.blue_cell, board.red_cell]:
		var foot := Vector3i(cube.x, board.heights[cube.x][cube.z] * Board.LEVELS_PER_METER, cube.z)
		_fill(grid, foot, cube.y * Board.LEVELS_PER_METER + 1 - foot.y, lowest, CUBE)
	var linked := board.linked_plates()
	for spot in board.blocks:
		var spec := board.blocks[spot]
		_fill(grid, spot, Board.levels_of(spec), lowest, LINKED if linked.has(spot) else spec.obs_code)
	_fill(grid, board.landing_spot(cursor), Board.levels_of(selected), lowest, NEXT_BLOCK)
	return grid

## The values named in VECTOR_NAMES, all in -1..1. `selected` is the index of the selected
## block type out of `type_count`. `motions` comes from build_system.gd::block_motions().
## `rest` and `steps_left` are fractions of the time a finished bridge has to stand still
## and of the step limit. `can_place` tells whether a block can be placed now.
static func encode_vector(board: Board, cursor: Vector3i, selected: int, type_count: int,
		motions: Array[Dictionary], rest: float, steps_left: float,
		can_place: bool) -> Array[float]:
	var shift := 0.0
	var speed := 0.0
	for m in motions:
		shift = maxf(shift, m["shift"])
		speed = maxf(speed, m["speed"])
	var deck := _lowest_level(board) + DECK_LAYER
	return [
		float(cursor.x) / (SIZE - 1),
		float(cursor.z) / (SIZE - 1),
		clampf(float(board.landing_spot(cursor).y - deck) / LAYERS, -1.0, 1.0),
		float(selected) / (type_count - 1),
		minf(shift, 1.0),
		minf(speed / MAX_SPEED, 1.0),
		clampf(rest, 0.0, 1.0),
		clampf(steps_left, 0.0, 1.0),
		1.0 if can_place else 0.0,
	]

## Level of the lowest layer of the grid.
static func _lowest_level(board: Board) -> int:
	return board.blue_cell.y * Board.LEVELS_PER_METER - DECK_LAYER

static func _ground_layer(board: Board, level: int) -> PackedByteArray:
	var layer := PackedByteArray()
	layer.resize(SIZE * SIZE)  # resize() zero-fills
	for x in SIZE:
		for z in SIZE:
			if level < board.heights[x][z] * Board.LEVELS_PER_METER:
				layer[z * SIZE + x] = GROUND
	return layer

## Set the cells from `spot` up. Leaves out what is below or above the grid.
static func _fill(grid: PackedByteArray, spot: Vector3i, levels: int, lowest: int, value: int) -> void:
	for layer in range(maxi(0, spot.y - lowest), mini(LAYERS, spot.y - lowest + levels)):
		grid[(layer * SIZE + spot.z) * SIZE + spot.x] = value
