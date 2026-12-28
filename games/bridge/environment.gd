extends "res://shared/game_environment.gd"
class_name BridgeEnvironment
## A single self-contained RL environment: one voxel terrain with a river, two anchor
## cubes on its banks, a BuildSystem and an RLAgent. Instanced N times by main.gd
## (each at its own X/Z world offset) so one Godot process hosts a vector of
## independent environments. All child nodes are built relative to this node, so
## the offset set on its `position` carries through to terrain, cubes and placed
## blocks.

const GRID := 25          # surface is GRID x GRID meters (one column per meter)
const NOISE_FREQ := 0.09  # lower = straighter river, higher = more bends

# The river runs along z between two flat banks. A stack is the number of supports that
# a column needs below a flat bridge. Every way across the river needs a stack of
# VALLEY_STACK supports. Next to the banks it needs at least EDGE_STACK.
const VALLEY_STACK := 6
const EDGE_STACK := 2
const BANK_HEIGHT := VALLEY_STACK    # leaves 1 m of ground below the river

const Board := preload("res://games/bridge/board.gd")

## Seed of the current map. The same seed gives the same terrain and cube positions.
var map_seed := 0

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
var _cubes: Array = []     # the two anchor cubes, freed on reset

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
	_build_system.set_script(load("res://games/bridge/build_system.gd"))
	_build_system.board.set_world(_heights, blue_cell, red_cell)
	add_child(_build_system)

	# RL agent (extends AIController3D). Wire its world refs before it enters the
	# tree, then it adds itself to the "AGENT" group in _ready.
	_controller = load("res://games/bridge/agent/rl_agent_controller.gd").new()
	_controller.name = "RLAgent"
	_controller.bs = _build_system
	_controller.world = self
	_build_system.add_child(_controller)

	var human_input: Node = load("res://games/bridge/human_input.gd").new()
	human_input.name = "HumanInput"
	human_input.bs = _build_system
	add_child(human_input)

	if env_index == 0:
		var hud: CanvasLayer = load("res://games/bridge/hud.gd").new()
		hud.name = "HUD"
		hud.bs = _build_system
		hud.world = self
		add_child(hud)

func size() -> int:
	return GRID

## Above the middle between the cubes, moved back along the river: blue is on the left, red
## on the right, and the arrow keys move the cursor in the same directions as on screen.
func camera_view() -> Transform3D:
	var blue := Vector3(blue_cell)
	var red := Vector3(red_cell)
	var middle := (blue + red) / 2.0 + Vector3(0.5, 0.0, 0.5)
	var distance := maxf(12.0, blue.distance_to(red))    # keeps both cubes in view
	var from := middle + Vector3(0.0, 0.8, 0.6) * distance
	return Transform3D(Basis(), from).looking_at(middle, Vector3.UP)

## (Re)build the terrain and place the cubes. Called on start and on every
## episode reset, so each episode trains on a fresh river and cube positions.
func generate_world() -> void:
	_clear_world()
	map_seed = fixed_map_seed if fixed_map_seed >= 0 else randi()
	_make_heights()
	_choose_cube_cells()
	_build_terrain()
	_add_cube("BlueCube", blue_cell, Color(0.15, 0.35, 0.90))
	_add_cube("RedCube", red_cell, Color(0.90, 0.20, 0.15))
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
	noise.seed = map_seed

	_heights = []
	for x in GRID:
		var row := []
		row.resize(GRID)
		_heights.append(row)
	for z in GRID:
		# Far apart in the noise, so that course and width don't follow each other.
		var middle := GRID / 2.0 + clampf(noise.get_noise_2d(z, 100.0) * 11.0, -6.0, 6.0)
		var half_width := 3.5 + clampf(noise.get_noise_2d(z, 200.0) * 3.0, -1.5, 1.5)
		for x in GRID:
			var off := absf(x + 0.5 - middle) / half_width    # 0 in the middle, 1 at the bank
			_heights[x][z] = BANK_HEIGHT
			if off < 1.0:
				# Steep sides and a flat bottom.
				_heights[x][z] = BANK_HEIGHT + 1 - maxi(EDGE_STACK, roundi(VALLEY_STACK * (1.0 - pow(off, 4))))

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

## Put one cube on each bank, right at the river, at independent places along it. The
## banks are level, so a flat bridge can connect the cubes. The deck is one support above
## the banks.
func _choose_cube_cells() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	var deck := BANK_HEIGHT + 1
	blue_cell = Vector3i(0, deck, rng.randi() % GRID)
	while _heights[blue_cell.x + 1][blue_cell.z] == BANK_HEIGHT:
		blue_cell.x += 1
	red_cell = Vector3i(GRID - 1, deck, rng.randi() % GRID)
	while _heights[red_cell.x - 1][red_cell.z] == BANK_HEIGHT:
		red_cell.x -= 1

## Add a fixed cube that stands on the bank and reaches into `cell`.
func _add_cube(node_name: String, cell: Vector3i, color: Color) -> void:
	var height := 1.0 + Board.CUBE_RISE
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

	cube.position = Vector3(cell.x + 0.5, BANK_HEIGHT + height / 2.0, cell.z + 0.5)
	add_child(cube)
	_cubes.append(cube)

func _color_for(h: int) -> Color:
	# Dark green at the bottom of the river up to light green banks.
	var t := float(h - 1) / (BANK_HEIGHT - 1)
	return Color(0.20, 0.42, 0.16).lerp(Color(0.58, 0.76, 0.38), t)
