extends "res://shared/game_environment.gd"
## One tower game: a platform on flat ground, a BuildSystem, and the keyboard and HUD of a
## human player. It has no RL agent.

const BoxBody := preload("res://shared/building/box_body.gd")
const BuildSystem := preload("res://games/tower/build_system.gd")
const Player := preload("res://games/tower/player.gd")

const GROUND := 15             # edge length of the ground in meters
const PLATFORM_HEIGHT := 2.0

func setup() -> void:
	_add_fixed_box(Vector3(GROUND, 1.0, GROUND), -0.5, Color(0.40, 0.60, 0.28))
	_add_fixed_box(Vector3(BuildSystem.PLATFORM, PLATFORM_HEIGHT, BuildSystem.PLATFORM),
		PLATFORM_HEIGHT / 2.0, Color(0.55, 0.55, 0.60))

	var bs := BuildSystem.new()
	bs.name = "BuildSystem"
	bs.map_seed = fixed_map_seed if fixed_map_seed >= 0 else randi()
	var edge := (GROUND - BuildSystem.PLATFORM) / 2.0
	bs.position = Vector3(edge, PLATFORM_HEIGHT, edge)
	add_child(bs)

	if env_index == 0:
		var player := Player.new()
		player.name = "Player"
		player.bs = bs
		add_child(player)

func size() -> int:
	return GROUND

func camera_view() -> Transform3D:
	var middle := Vector3(GROUND / 2.0, PLATFORM_HEIGHT + BuildSystem.TARGET / 2.0, GROUND / 2.0)
	var from := middle + Vector3(0.0, 8.0, 16.0)
	return Transform3D(Basis(), from).looking_at(middle, Vector3.UP)

## Add a box that never moves, in the middle of the ground, with its center at height `y`.
func _add_fixed_box(box_size: Vector3, y: float, color: Color) -> void:
	var body := BoxBody.make(box_size, color)
	body.freeze = true
	body.position = Vector3(GROUND / 2.0, y, GROUND / 2.0)
	add_child(body)
