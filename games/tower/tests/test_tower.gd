extends SceneTree
## Tests of the rules of the tower game. The placed blocks are frozen and moved by hand, so
## no result depends on the physics. Exits with code 1 if a check fails.
##
## godot --headless --path . --script res://games/tower/tests/test_tower.gd

const BuildSystem := preload("res://games/tower/build_system.gd")
const State := BuildSystem.GameState

const CUBE := 0
const BEAM := 1

var _checks := 0
var _failures := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame    # nodes added before the first frame are not ready yet
	_test_block_order()
	_test_cursor()
	_test_landing()
	_test_win()
	_test_losses()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures else 0)

func _test_block_order() -> void:
	var bs := _make(7)
	var types := BuildSystem.BLOCKS.size()
	_check(bs.blocks_left(), BuildSystem.GROUPS * types, "all blocks are in the queue")
	for i in BuildSystem.GROUPS:
		var group := bs._queue.slice(i * types, (i + 1) * types)
		group.sort()
		_check(group, range(types), "each group has one block of every type")
	_check(_make(7)._queue, bs._queue, "the same seed gives the same order")
	_check(_make(8)._queue != bs._queue, true, "another seed gives another order")

func _test_cursor() -> void:
	var bs := _make(0)
	for type in BuildSystem.BLOCKS.size():
		bs._queue[0] = type
		for turned in 2:
			for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
				for i in BuildSystem.PLATFORM + 1:
					bs.move_cursor(d)
					_check(_is_on_platform(bs), true, "a moved block stays on the platform")
			bs._cursor = bs._cursor_places() - Vector2i.ONE
			bs.turn()
			_check(_is_on_platform(bs), true, "a turned block stays on the platform")

	bs = _make(0)
	bs._queue.assign([CUBE, BEAM])
	bs._cursor = Vector2i.ONE * (BuildSystem.PLATFORM - 1)
	bs.place()
	_check(_is_on_platform(bs), true, "the next block stays on the platform")

func _test_landing() -> void:
	var bs := _make(0)
	bs._queue.assign([CUBE, CUBE, BEAM, CUBE])
	_place(bs, Vector2i(2, 2))
	_check(bs.can_place(), false, "the next block has to wait")
	bs.place()
	_check(bs._blocks.size(), 1, "and is not placed before")
	bs._cursor = Vector2i(3, 2)
	_check(bs.landing_position().y, 0.5, "beside a block the next one lands on the platform")
	_place(bs, Vector2i(2, 2))
	_check(bs.height(), 2.0, "a block lands on the block below it")
	bs._cursor = Vector2i(1, 2)
	_check(bs.landing_position(), Vector3(2, 2.5, 2.5), "a beam lands on the highest block below it")
	bs._blocks[1]["node"].position.x += 1.0
	_check(bs.landing_position().y, 1.5, "a block that has moved is no support any more")
	bs._cursor = Vector2i(3, 2)
	_check(bs.landing_position().y, 2.5, "but is one in its new place")

func _test_win() -> void:
	var bs := _make(0)
	bs._queue.assign([CUBE, CUBE])
	_place(bs, Vector2i.ZERO)
	bs._blocks[0]["node"].position.y = BuildSystem.TARGET - 0.5
	bs._physics_process(BuildSystem.STABLE_TIME * 0.9)
	_check(bs.state, State.BUILDING, "no win before the tower has stood long enough")
	bs._blocks[0]["node"].linear_velocity = Vector3.RIGHT
	bs._physics_process(BuildSystem.STABLE_TIME * 0.9)
	bs._blocks[0]["node"].linear_velocity = Vector3.ZERO
	bs._physics_process(BuildSystem.STABLE_TIME * 0.9)
	_check(bs.state, State.BUILDING, "a movement starts the time again")
	bs._physics_process(BuildSystem.STABLE_TIME * 0.2)
	_check(bs.state, State.WON, "a tower of the target height that stands still wins")
	_check(bs.can_place(), false, "no placing after the end")

func _test_losses() -> void:
	var bs := _make(0)
	_place(bs, Vector2i.ZERO)
	bs._blocks[0]["node"].position += Vector3(0.4, -0.4, 0.0)
	bs._physics_process(0.01)
	_check(bs.state, State.BUILDING, "a block may shift a little")
	bs._blocks[0]["node"].position.y -= 0.2
	bs._physics_process(0.01)
	_check(bs.state, State.FALLEN, "a block that falls loses the game")

	bs = _make(0)
	bs._queue.assign([CUBE])
	_place(bs, Vector2i.ZERO)
	bs._physics_process(BuildSystem.SETTLE_TIME)
	_check(bs.state, State.OUT_OF_BLOCKS, "a tower that is too low after the last block loses")

	bs = _make(0)
	bs._queue.assign([CUBE])
	_place(bs, Vector2i.ZERO)
	bs._blocks[0]["node"].position.y = BuildSystem.TARGET - 0.5
	bs._physics_process(BuildSystem.SETTLE_TIME)
	_check(bs.state, State.BUILDING, "the last block may complete the tower")

# --- Helpers ---------------------------------------------------------------

func _make(map_seed: int) -> BuildSystem:
	var bs := BuildSystem.new()
	bs.map_seed = map_seed
	root.add_child(bs)
	bs.set_physics_process(false)
	return bs

## Place the current block at `cursor` without waiting, and freeze it.
func _place(bs: BuildSystem, cursor: Vector2i) -> void:
	bs._cursor = cursor
	bs._settle_timer = BuildSystem.SETTLE_TIME
	bs.place()
	bs._blocks[-1]["node"].freeze = true

func _is_on_platform(bs: BuildSystem) -> bool:
	var size := bs.current_size()
	return bs._cursor.x >= 0 and bs._cursor.y >= 0 \
		and bs._cursor.x + size.x <= BuildSystem.PLATFORM and bs._cursor.y + size.z <= BuildSystem.PLATFORM

func _check(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAILED: %s: got %s, expected %s" % [what, actual, expected])
