extends Node3D
## Orchestrator for all games. Hosts a vector of independent environments of one
## game (each a self-contained world with its own RL agent, see
## game_environment.gd) laid out side by side so one Godot process exposes
## NUM_ENVS environments to the trainer. Shared across all of them: one set of
## lighting, one spectator camera, and one godot_rl Sync node (which discovers
## every agent in the "AGENT" group and bridges them to the Python trainer).

# Single source of truth for how this process runs. Switch to
# Sync.ControlModes.HUMAN to play by hand, TRAINING to connect to the trainer.
# HUMAN forces a single environment (keyboard drives one world, no idle extras).
var CONTROL_MODE := Sync.ControlModes.TRAINING

# How many environments to host in this process (TRAINING only). Overridable at
# launch with --n_envs=<N> (the trainer passes extra GodotEnv kwargs through as
# --key=value), so an exported binary can vary the count without re-exporting.
const NUM_ENVS := 4
const ENV_GAP := 4        # meters of empty space between adjacent environments

const GameEnvironment := preload("res://shared/game_environment.gd")

# The environment script of each game, by its name for the --game launch argument.
# Preloaded by path (not via the global class_name) so it resolves regardless of
# the editor's global-class registration state.
const GAMES: Dictionary[String, GDScript] = {
	"bridge": preload("res://games/bridge/environment.gd"),
	"tower": preload("res://games/tower/environment.gd"),
}
const DEFAULT_GAME := "bridge"

func _ready() -> void:
	var game := _game_name()
	if game not in GAMES:
		printerr("Unknown game '%s'. Choose one of: %s." % [game, ", ".join(GAMES.keys())])
		get_tree().quit(1)
		return
	_setup_lighting()
	_setup_rl(GAMES[game])
	_setup_player()    # last, because the camera aims at the finished world

## Lay out the environments on a near-square grid, then add a single Sync node
## last so its _get_agents() sees every agent already in the tree.
func _setup_rl(env_script: GDScript) -> void:
	# HUMAN play controls a single world; training hosts the full vector.
	var n := 1 if CONTROL_MODE == Sync.ControlModes.HUMAN else _env_count()
	var cols := int(ceil(sqrt(float(n))))

	for i in n:
		var env: GameEnvironment = env_script.new()
		env.name = "Env%d" % i
		env.env_index = i
		env.fixed_map_seed = _map_seed()
		# Spread environments out in X/Z only (Y is shared with the fall plane).
		var col := i % cols
		var row := i / cols
		var stride := env.size() + ENV_GAP
		env.position = Vector3(col * stride, 0.0, row * stride)
		add_child(env)
		env.setup()

	# Sync node: bridges all agents to the Python trainer (TRAINING), or lets you
	# drive the single environment by keyboard (HUMAN). See CONTROL_MODE above.
	var sync := Sync.new()
	sync.name = "Sync"
	sync.control_mode = CONTROL_MODE
	sync.action_repeat = 1
	add_child(sync)

## The game from the --game=<name> launch argument, or DEFAULT_GAME.
func _game_name() -> String:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--game="):
			return arg.split("=")[1]
	return DEFAULT_GAME

## NUM_ENVS, or the --n_envs=<N> launch argument when present.
func _env_count() -> int:
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--n_envs="):
			return maxi(1, arg.split("=")[1].to_int())
	return NUM_ENVS

## The seed from the --map_seed=<seed> launch argument, to play that map again, or -1.
func _map_seed() -> int:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--map_seed="):
			return arg.split("=")[1].to_int()
	return -1

func _setup_lighting() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.68, 0.85)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.60, 0.70, 0.85)
	env.ambient_light_energy = 0.5
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -45, 0)
	sun.shadow_enabled = true
	add_child(sun)

func _setup_player() -> void:
	# Free-fly camera the player navigates with. It starts at the first environment.
	var env: GameEnvironment = get_node("Env0")
	var cam := Camera3D.new()
	cam.set_script(load("res://shared/fly_camera.gd"))
	add_child(cam)
	cam.transform = env.transform * env.camera_view()
	cam.current = true
