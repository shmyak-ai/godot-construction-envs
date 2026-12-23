extends RefCounted
## Turns the board into the RL observation: a top-down, multi-channel uint8
## "image" with one pixel per grid cell. In channels 0 to 4 a pixel stores the
## height of a top surface in 0.1 m units (0 = empty), which matches the thinnest
## block (the 0.1 m plate), while terrain steps are 1 m. docs/trainer_env_wrapper.md
## describes the channels for the trainer; keep both in step.

const Board := preload("res://src/building/board.gd")

const SIZE := 25               # pixels per side, equal to BridgeEnvironment.GRID
const CHANNEL_NAMES: Array[String] = [
	"terrain", "cubes", "supports", "plates", "cursor", "block type", "shift", "speed"]
const CHANNELS := 8            # one per name
const HEIGHT_UNIT := 0.1       # meters per step of a pixel value (max 25.5 m)
const MOTION_UNIT := 0.01      # meters or m/s per step in the shift and speed channels

## [channels, height, width] of the image.
static func shape() -> Array:
	return [CHANNELS, SIZE, SIZE]

## The image as a channel-major buffer. `cursor` is the cursor's cell, before
## landing. `selected` is the index of the selected block type out of `type_count`.
## `motions` comes from build_system.gd::block_motions().
static func encode(board: Board, cursor: Vector3i, selected: int, type_count: int,
		motions: Array[Dictionary]) -> PackedByteArray:
	var buf := PackedByteArray()
	buf.resize(CHANNELS * SIZE * SIZE)  # resize() zero-fills

	# ch0: terrain top height
	for x in board.heights.size():
		for z in board.heights.size():
			_set_px(buf, 0, x, z, _enc(float(board.heights[x][z])))
	# ch1: blue/red cube top surfaces, the same value as a plate of the deck
	_set_px(buf, 1, board.blue_cell.x, board.blue_cell.z, _enc(board.blue_cell.y + Board.CUBE_RISE))
	_set_px(buf, 1, board.red_cell.x, board.red_cell.z, _enc(board.red_cell.y + Board.CUBE_RISE))
	# ch2 (supports) and ch3 (plates): highest block top per column
	for cell in board.blocks:
		var spec := board.blocks[cell]
		_max_px(buf, spec.obs_channel, cell.x, cell.z, _enc(cell.y + spec.size.y))
	# ch4: cursor cell, encoded with the height its next block would land at
	# (climbs as that column fills); >=1 so the cursor is always visible.
	_set_px(buf, 4, cursor.x, cursor.z, maxi(1, _enc(float(board.resolve(cursor).y))))
	# ch5: selected block type as a constant plane, spread evenly over 0..255 in
	# the order of build_system.gd::BLOCKS (0 = plate, 255 = support)
	var type_val := selected * 255 / (type_count - 1)
	var base := 5 * SIZE * SIZE
	for i in SIZE * SIZE:
		buf[base + i] = type_val
	# ch6 (shift) and ch7 (speed): the block of the column that moved farthest
	# from its place, and the fastest one. A leaning stack that never comes to
	# rest is about to fall. Rounded up, so that 0 means at rest.
	for m in motions:
		_max_px(buf, 6, m["cell"].x, m["cell"].z, _enc_motion(m["shift"]))
		_max_px(buf, 7, m["cell"].x, m["cell"].z, _enc_motion(m["speed"]))
	return buf

static func _enc(height_m: float) -> int:
	return clampi(int(round(height_m / HEIGHT_UNIT)), 0, 255)

static func _enc_motion(value: float) -> int:
	return clampi(ceili(value / MOTION_UNIT - 0.1), 0, 255)

static func _px_index(c: int, x: int, z: int) -> int:
	return c * SIZE * SIZE + z * SIZE + x

static func _set_px(buf: PackedByteArray, c: int, x: int, z: int, v: int) -> void:
	if x < 0 or x >= SIZE or z < 0 or z >= SIZE:
		return
	buf[_px_index(c, x, z)] = v

static func _max_px(buf: PackedByteArray, c: int, x: int, z: int, v: int) -> void:
	if x < 0 or x >= SIZE or z < 0 or z >= SIZE:
		return
	var i := _px_index(c, x, z)
	if v > buf[i]:
		buf[i] = v
