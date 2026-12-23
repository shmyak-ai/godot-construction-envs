# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Godot 4.8 project ("Bridge") where an agent must connect two cubes (blue and red)
on the two banks of a procedurally generated river by placing physics blocks (plates and
supports) to build a standing bridge between them. A block can be placed on any column and appears
directly on top of what is there. The cubes must be linked by a chain of plates that touch side by
side or lie directly on each other. A cube is as tall as a support with a plate on it, so a flat
bridge is 1 m above the floor of the cubes, on supports where the ground is lower. The game is driven either by
a human (keyboard) or by a reinforcement-learning agent via the `godot_rl_agents` addon.

- Engine: Godot **4.8**, Forward Plus renderer, **Jolt Physics**.
- Main scene: `voxel_terrain.tscn` (`uid://5xfrnni0gg0l`), a one-node scene with
  `src/voxel_terrain.gd` attached. Nearly everything (environments, terrain, cubes, lighting,
  camera, HUD, build system, RL nodes) is built **in code at runtime**, not in the scene.
- One Godot process hosts **N independent environments** at once (vectorization): each is
  a self-contained world+agent (`environment.gd`), laid out side by side at an X/Z offset.

## Scope

This repository builds the **environment** only. RL training lives in another package.
Don't install `godot_rl`, start a trainer or test the TCP connection from here. Check
changes with the tests below, which drive the RL interface (`set_action`, `get_obs`, reward,
`done`) inside Godot. That interface is what the training package depends on: when a change
alters it, update `docs/trainer_env_wrapper.md` and tell the user.

## IMPORTANT: never change the game without approval

**Never add, change or remove anything in the logic or rules of the game unless the user asked for
exactly that or approved it first.** This holds even when the change looks necessary, for example
because the game is too hard to win.

- It covers the map, sizes and physics of blocks, placement, connection, win and loss, limits, reward,
  actions and observation.
- If a request seems to need such a change, or leaves a rule open, stop and ask **before** you write
  the code. Say what the problem is and which options there are.
- Measuring an option in a separate script is fine. Putting it into the game is not.
- After an approved change, list every change of the logic in the answer.

## Running

- **Play/train**: open the project in Godot and run the main scene, or `project_run` via
  the `godot-ai` MCP. There is no separate build step.
- **RL control mode** is the `voxel_terrain.gd::CONTROL_MODE` variable (drives both the
  env count and the `Sync` node):
  - `Sync.ControlModes.TRAINING` (current default) — connects to a Python `godot_rl`
	trainer over TCP (default port `11008`, see `addons/godot_rl_agents/sync.gd`).
	The Godot side blocks waiting for the trainer, so launch the Python trainer to drive it.
  - `HUMAN` — play/test manually with the keyboard (the HUD lists the controls).
	HUMAN auto-spawns a **single** environment (each environment has its own `HumanInput`,
	so N envs would all move at once) — no need to touch `NUM_ENVS`.
  - Switch this one variable when you want to play by hand vs. train.

### Vectorized / parallel environments

- **In-process count** — `voxel_terrain.gd::NUM_ENVS` (default 4), overridable at launch
  with `--n_envs=<N>`. The trainer's `GodotEnv` forwards unknown kwargs as `--key=value`,
  so `GodotEnv(..., n_envs=8)` sets it. The trainer sees `env.num_envs == N`; `sync.gd`
  auto-discovers all N agents in the `"AGENT"` group and sends obs/reward/done as arrays.
- **Multi-process collectors** — for true parallel collection (threads / Ray actors),
  **export** the game and launch K binaries on ports `11008 + i`:
  `godot --headless --export-release "Linux" build/bridge.x86_64`
  (needs Godot 4.8 **export templates** installed; see `export_presets.cfg`). Total envs =
  K processes × N in-process agents.
- `train/collect_smoke.py` is a reference harness (uses `godot_rl`'s `GodotEnv`) showing
  both axes; run it with `~/Godot/godot_rl_agents/.venv/bin/python`.

## Architecture

Ten project scripts in `src/` (everything else under `addons/` is third-party — `godot_ai` MCP
tooling and `godot_rl_agents`). The data flow is one orchestrator wiring up the rest:

```
voxel_terrain.tscn         main scene, holds only the script below
src/
  voxel_terrain.gd         orchestrator
  world/                   one environment: terrain and cubes
  building/                the game: grid rules, block types, placement, win/lose
  agent/                   the RL interface
  player/                  what only a human uses
tests/                     run from the command line, not exported
tools/live/                lets Claude play a game while the user watches, not exported
```

- **`src/voxel_terrain.gd`** (`Node3D`, the main scene root) — orchestrator. Sets up the one
  shared lighting + fly camera, spawns N `BridgeEnvironment` instances on a near-square
  grid (X/Z offset `GRID + ENV_GAP` apart so their physics don't interfere), and adds the
  single `Sync` node **last** so it discovers every agent. Reads `--n_envs` / `NUM_ENVS`.

- **`src/world/environment.gd`** (`class_name BridgeEnvironment`, `Node3D`) — one self-contained
  environment. Generates the GRID×GRID terrain, a river along z between two flat banks (a
  `MultiMeshInstance3D` plus a matching `StaticBody3D` of per-column box colliders). Every way
  across needs a stack of `VALLEY_STACK` supports. Puts one anchor cube on each bank at the river,
  and creates this env's `BuildSystem` + `RLAgent`. `map_seed` decides the whole map: random for
  each map, or fixed with `--map_seed=<seed>`. `generate_world()` is the per-episode reset;
  all children inherit this node's offset transform.

- **`src/building/board.gd`** (`RefCounted`, no nodes) — the grid state and every rule that
  needs no physics: where a block lands (`landing_spot`), whether plates link the cubes
  (`is_linked`), and the reward distance
  (`compute_gap`). Each `BuildSystem` owns one as `board`.

- **`src/building/block_spec.gd`** (`Resource`) — describes one block type: name, size, color,
  whether it `connects` the cubes, and its value in the observation grid. The types are the
  `src/building/blocks/*.tres` files listed in `build_system.gd::BLOCKS`. No other code names a
  block type.

- **`src/building/build_system.gd`** (`Node3D`) — the game around the board. Owns
  the grid cursor, ghost preview, placement of the physics bodies, and win/lose detection
  (win = `board.is_linked()` and the structure stays still; loss = any block falls or topples). The
  keyboard and the RL agent both play through `move_cursor`/`toggle_type`/`place`. The `changed`
  signal reports any change of cursor, selected type, blocks or state.

- **`src/agent/observation_encoder.gd`** (static functions, no state) — turns the board, the
  cursor, the selected block type and the motion of the blocks into the observation: a `LAYERS ×
  SIZE × SIZE` uint8 grid of cell types with layers of 0.1 m, counted from the deck, and a small
  vector. It only reads the board. Claude's live game prints the same observation.

- **`src/agent/rl_agent_controller.gd`** (`AIController3D`) — the RL agent. Action space is one
  discrete head of size 6 (move ±x/±z, toggle block, place); observation is the encoder's grid and
  vector under the obs keys `grid_2d` and `vector`; reward is +1 each time the blue↔red connecting distance
  (`Board.compute_gap`, steps along the grid) reaches a new minimum. On win, collapse or the
  step limit (`reset_after`) it sets `done`/`needs_reset` and `reset()` rebuilds the world in
  the same step, so `get_info()` reports the stored result (`is_success`, `timeout`), not the
  current state. With a human player nothing resets by itself: the result stays on screen until
  R reloads the scene.

- **`src/player/human_input.gd`** (`Node`) — turns keys into calls of the `BuildSystem` methods.
  R reloads the scene once a game has ended.

- **`src/player/hud.gd`** (`CanvasLayer`) — the on-screen text, with the seed of the map. Redraws on `BuildSystem.changed`.

- **`src/player/fly_camera.gd`** (`Camera3D`) — spectator camera (WASD/EQ move, hold RMB to look).

Key wiring detail: `environment.gd::setup()` injects world data (`board.set_world(...)` and the
`bs`/`world` references) into `BuildSystem`, `RLAgent`, `HumanInput` and `HUD` **before**
those nodes enter the tree, so their `_ready()`
sees populated state. If you add fields that `_ready()` depends on, set them before
`add_child()`. The controller's `world` is its `BridgeEnvironment`, so each agent resets
only its own sub-env on done (correct per-env autoreset).

Coordinate convention: integer `Vector3i` grid cells (x, y, z) where y is height in voxels;
`heights[x][z]` is the terrain top at a column. World positions are cell + 0.5 offsets.
Placed blocks are stored by spot instead: the same x and z, but y is the bottom of the block in
levels of 0.1 m.
**These are local to each environment** — `BuildSystem` must use local node positions (not
`global_position`) for fall/collapse checks and the ghost, so a world placed at an X/Z
offset still behaves correctly. The observation is built from local grid cells, so it
is identical regardless of an environment's offset. Only env index 0 draws the HUD.

## Where new code goes

`docs/extending.md` has a recipe for each kind of addition: block type, observation value,
action, reward term and game rule. Read it before adding one, and keep it correct when the
design changes. The rules behind it:

- Game scripts go in the folder of `src/` that matches their job. When you move one, move its
  `.uid` file with it and update the `res://` paths that name it.
- A rule that can be decided from grid cells alone belongs in `Board`, with a check in
  `tests/test_board.gd`. A rule that needs positions or velocities of the physics bodies
  belongs in `BuildSystem`.
- Describe differences between kinds of things as data, not as `if type == ...` branches
  repeated across functions. A branch that exists in one place is fine.
- A node calls methods on the nodes it creates, and gives them what they need before
  `add_child()`. To tell its creator something, a node emits a signal.
- Keep the RL reward and reset as direct calls: their order within a physics step matters.
- Load project scripts with `const X := preload("res://...")`. A new `class_name` is unknown
  to a headless run until `godot --headless --import` has run again.

## Conventions

- Pure GDScript, static typing throughout (`var x := ...`, typed params/returns). Match the
  existing `##` doc-comment style on functions and the section-divider comments.
- `.gitignore` excludes `/addons/` and `.godot/` — the addons are external tooling and are
  **not** versioned here. Don't commit changes inside `addons/`.

## Tests

```bash
godot --headless --path . --script res://tests/test_board.gd                       # grid rules
godot --headless --path . --script res://tests/test_observation_encoder.gd         # observation image
godot --headless --path . --script res://tests/test_world.gd                       # terrain and cube positions
godot --headless --path . --script res://tests/test_player.gd                      # keyboard and HUD
godot --headless --path . --script res://tests/test_episode_end.gd                 # reporting of episode ends
godot --headless --fixed-fps 60 --path . --script res://tests/trace_episodes.gd    # whole game
```

`trace_episodes.gd` plays seeded episodes and prints a hash of all observations, rewards and
episode ends. For a refactoring, run it before and after: the hash must not change. A change
to the rules, the terrain or the observation is expected to change it.

## When the user says "play"

It means: you play one game yourself, live, while the user watches it in a window. Don't start the
keyboard mode, a replay or a trainer. The user mostly works remotely over SSH, so this machine has
no screen they can see. The game appears on a virtual display that they open from their own computer.

`tools/live/play.gd` runs the real game and plays the moves you send. You play through the RL agent:
the script prints the agent's observation as text and turns your moves into the agent's actions. You
must know exactly what the agent knows, so don't print anything else about the game, don't read the
map in another way, and don't try moves before the live game. The syntax of the moves is at the top
of the script. `docs/trainer_env_wrapper.md` (Section 5) explains the observation.

1. Check that the display is open: port 5979 answers. If not, ask the user to run
   `play_remote.sh <ssh-host> --watch` on their own computer, and wait. At this machine without
   SSH, `scripts/play.sh --watch` opens the same display for a VNC viewer.
2. Start the live game as a background task, with an empty moves file in a temporary folder. Every
   game has a new random map, unless you add `--map_seed=<seed>` because the user wants a map again.
   The output starts with the seed of the map (`map_seed=<seed>`). Use it only for that:

   ```bash
   DISPLAY=:79 godot --path . --script res://tools/live/play.gd -- --moves_file=<file>
   ```

3. Plan the route from the first observation. Then append moves to the file in small groups
   (`echo "g6,13 2p" >> <file>`). Use `g<x>,<z>` to reach a column, because a forgotten single
   step shifts all moves after it. About a second after each group the output has the new observation.
   Check it before the next group.
4. The result stays on screen, so leave it there and tell the user how the game went. Before the
   next game, append `q` to close this one. After the user closes the viewer, check that your game
   process has ended, and stop it if not.

The user can fly the camera during the game, but the building keys are off.

Tips: a support fills 10 layers, so a column needs one for each 10 empty layers below the deck
layer. Every way across the river needs stacks of 6 in its middle, and these often fall. So cross
where the river is narrow.
Finish the supports of one column without a pause, in one group. To switch type less often, place
the supports of a valley on the way across and the plates on the way back.

## Verifying GDScript changes

After editing a `.gd` file, check the editor/compiler diagnostics (e.g. via the `godot-ai`
MCP `logs_read` / reload) before claiming it works — do not trust a stale running instance.
