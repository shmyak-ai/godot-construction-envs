extends Node3D
class_name BridgeEnvironment
## A single self-contained RL environment: one voxel terrain, two anchor cube
## stacks, a BuildSystem and an RLAgent. Instanced N times by voxel_terrain.gd
## (each at its own X/Z world offset) so one Godot process hosts a vector of
## independent environments. All child nodes are built relative to this node, so
## the offset set on its `position` carries through to terrain, cubes and placed
## blocks.

const GRID := 25          # surface is GRID x GRID meters (one column per meter)
const BASE := 1           # shortest column height, in voxels
const AMPLITUDE := 12     # tallest column is BASE + AMPLITUDE voxels
const NOISE_FREQ := 0.09 # lower = broad rolling hills, higher = choppier

# The best route between the cubes needs a stack of at least MIN_STACK supports,
# so there is always a valley to cross, and at most MAX_STACK, because higher
# stacks often fall.
const MIN_STACK := 2
const MAX_STACK := 4
const CUBE_TRIES := 20    # cube positions tried before the terrain is replaced

const Board := preload("res://src/building/board.gd")

# Which environment this is in the layout. Only env 0 draws the HUD, so N
# environments don't stack N overlapping HUDs on screen.
var env_index := 0

# Column heights, filled in while building the terrain so the cubes know how
# high the surface is at any grid cell. _heights[x][z] = top height in meters.
var _heights: Array = []

# Grid cells the two anchor cubes occupy (set in _place_cubes), handed to the
# build system as the bridge's start/end points.
var blue_cell: Vector3i
var red_cell: Vector3i

# Nodes recreated each episode by generate_world(); kept so they can be freed.
var _voxel_surface: MultiMeshInstance3D
var _terrain_body: StaticBody3D
var _cubes: Array = []     # all anchor cubes (incl. stacked filler), freed on reset

# RL wiring (set up once in setup()).
var _build_system: Node3D
var _controller: Node3D

## Build the BuildSystem, the RLAgent, the keyboard input and the HUD for this environment. Called by the
## orchestrator after this node is added to the tree at its layout offset.
func setup() -> void:
	generate_world()

	# Build system: grid cursor, block placement, win/lose. Hand it the world
	# data it needs before it enters the tree (so its _ready sees it).
	_build_system = Node3D.new()
	_build_system.name = "BuildSystem"
	_build_system.set_script(load("res://src/building/build_system.gd"))
	_build_system.board.set_world(_heights, blue_cell, red_cell)
	add_child(_build_system)

	# RL agent (extends AIController3D). Wire its world refs before it enters the
	# tree, then it adds itself to the "AGENT" group in _ready.
	_controller = load("res://src/agent/rl_agent_controller.gd").new()
	_controller.name = "RLAgent"
	_controller.bs = _build_system
	_controller.world = self
	_build_system.add_child(_controller)

	var human_input: Node = load("res://src/player/human_input.gd").new()
	human_input.name = "HumanInput"
	human_input.bs = _build_system
	add_child(human_input)

	if env_index == 0:
		var hud: CanvasLayer = load("res://src/player/hud.gd").new()
		hud.name = "HUD"
		hud.bs = _build_system
		add_child(hud)

## (Re)build the terrain and place the cubes. Called on start and on every
## episode reset, so each episode trains on fresh hills and cube positions.
func generate_world() -> void:
	_clear_world()
	_make_heights()
	while not _choose_cube_cells():
		_make_heights()
	_build_terrain()
	_stack_cubes("BlueCube", blue_cell, Color(0.15, 0.35, 0.90))
	_stack_cubes("RedCube", red_cell, Color(0.90, 0.20, 0.15))
	if _build_system:
		_build_system.board.set_world(_heights, blue_cell, red_cell)

func _clear_world() -> void:
	for n in [_voxel_surface, _terrain_body]:
		if is_instance_valid(n):
			n.queue_free()
	for c in _cubes:
		if is_instance_valid(c):
			c.queue_free()
	_cubes = []

func _make_heights() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.frequency = NOISE_FREQ
	noise.seed = randi()  # fresh hills/hollows each run

	# Start every column list fresh so re-running gives new terrain.
	_heights = []
	for x in GRID:
		var row := []
		row.resize(GRID)
		for z in GRID:
			var n := noise.get_noise_2d(float(x), float(z))             # -1..1
			row[z] = BASE + int(round((n * 0.5 + 0.5) * AMPLITUDE))    # voxel height
		_heights.append(row)

func _build_terrain() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = box
	mm.instance_count = GRID * GRID

	var i := 0
	for x in GRID:
		for z in GRID:
			var h: int = _heights[x][z]
			# A box of unit size scaled in Y, sitting on the ground (y = 0).
			var b := Basis().scaled(Vector3(1.0, float(h), 1.0))
			var origin := Vector3(x + 0.5, h * 0.5, z + 0.5)
			mm.set_instance_transform(i, Transform3D(b, origin))
			mm.set_instance_color(i, _color_for(h))
			i += 1

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true  # use the per-instance colors

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "VoxelSurface"
	mmi.multimesh = mm
	mmi.material_override = mat
	add_child(mmi)
	_voxel_surface = mmi

	# The MultiMesh above is only visual. Give the terrain a matching solid
	# body (one box collider per column) so the physics cubes rest on it
	# instead of falling through.
	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	for x in GRID:
		for z in GRID:
			var h: int = _heights[x][z]
			var shape := BoxShape3D.new()
			shape.size = Vector3(1.0, float(h), 1.0)
			var cs := CollisionShape3D.new()
			cs.shape = shape
			cs.position = Vector3(x + 0.5, h * 0.5, z + 0.5)
			body.add_child(cs)
	add_child(body)
	_terrain_body = body

## Pick the cells of the two cubes. Returns false if no tried pair has a valley
## of the wanted depth between them.
func _choose_cube_cells() -> bool:
	var board := Board.new()
	for i in CUBE_TRIES:
		var a := Vector2i(randi() % GRID, randi() % GRID)
		var b := Vector2i(randi() % GRID, randi() % GRID)
		if a == b:
			continue
		# Both cubes stand at the same height so a flat plate bridge can connect
		# them: the shorter column gets extra cubes stacked on top to reach the
		# taller one. The topmost cube of each stack is the connection anchor. The
		# deck is one support above the floor of the anchors.
		var deck: int = maxi(_heights[a.x][a.y], _heights[b.x][b.y]) + 1
		blue_cell = Vector3i(a.x, deck, a.y)
		red_cell = Vector3i(b.x, deck, b.y)
		board.set_world(_heights, blue_cell, red_cell)
		if board.has_route(MAX_STACK) and not board.has_route(MIN_STACK - 1):
			return true
	return false

## Stack cubes on a column from its terrain top until the topmost one, the anchor,
## reaches into `cell`. Places only the anchor when already level.
func _stack_cubes(base_name: String, cell: Vector3i, color: Color) -> void:
	var ground: int = _heights[cell.x][cell.z]
	for y in range(ground, cell.y - 1):
		_add_cube("%s_fill_%d" % [base_name, y], Vector2i(cell.x, cell.z), color, y, 1.0)
	_add_cube(base_name, Vector2i(cell.x, cell.z), color, cell.y - 1, 1.0 + Board.CUBE_RISE)

## Add a fixed cube of the given height in meters that stands on level `y_row`.
func _add_cube(node_name: String, cell: Vector2i, color: Color, y_row: int, height: float) -> void:
	var cube := RigidBody3D.new()
	cube.name = node_name
	cube.freeze = true  # fixed anchor: keeps collision but never moves

	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.0, height, 1.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	cube.add_child(mi)

	var shape := BoxShape3D.new()
	shape.size = mesh.size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cube.add_child(cs)

	cube.position = Vector3(cell.x + 0.5, y_row + height / 2.0, cell.y + 0.5)
	add_child(cube)
	_cubes.append(cube)

func _color_for(h: int) -> Color:
	# Valley green up to hilltop light green.
	var t := clampf(float(h - BASE) / float(AMPLITUDE), 0.0, 1.0)
	return Color(0.20, 0.42, 0.16).lerp(Color(0.58, 0.76, 0.38), t)
