# AGENTS.md

This file provides guidance to AI coding agents that work with code in this repository.

## What this is

A Godot 4.8 project (Forward Plus renderer, Jolt Physics): construction games that are also
reinforcement-learning environments, each in its own folder in `games/`. In `bridge`, the main game,
the player builds a bridge. `tower` is a small test game. A game is played by a human
(keyboard) or, only in `bridge` so far, by an agent through the `godot_rl_agents` addon.
The rules of `tower` are in `games/tower/build_system.gd`.

Where to read about Bridge:

- Rules, map, actions, observation, episode ends: `games/bridge/docs/trainer_env_wrapper.md`
  (Sections 4 and 5).
- How an AI agent plays a live game: `games/bridge/docs/ai_agent_play.md`.
- Setup of the addons, running, export for a trainer: `README.md`.
- Exact rules and values: the doc comments and constants in `games/bridge/`.

Don't repeat game details in this file.

## Current focus: the game, not RL

For now, work only on the game as a human plays it. The RL part comes later.

- Judge a change by whether it makes a better game. Don't weigh retraining, the reward, the
  observation or the step limit, and don't propose or ask about changes to them.
- Keep the existing RL code running, so that it can be picked up again. If a change of the game
  alters the RL interface, make the smallest update that keeps the code and its docs correct.

## Scope

This repository builds the **environment** only. RL training lives in another package.
Don't install `godot_rl`, start a trainer or test the TCP connection from here. Check
changes with the tests below, which drive the RL interface (`set_action`, `get_obs`, reward,
`done`) inside Godot. That interface is what the training package depends on: when a change
alters it, update `games/bridge/docs/trainer_env_wrapper.md` and tell the user.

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

- There is no build step. Run the main scene `main.tscn` in Godot, or use `project_run` of
  the `godot-ai` MCP.
- `main.gd::CONTROL_MODE` selects who plays: `TRAINING` (default) connects to a trainer
  over TCP, `HUMAN` starts a single environment for the keyboard.
- Launch arguments: `--game=<name>` selects the game (default `bridge`), `--n_envs=<N>` sets the
  number of environments in the process (default `NUM_ENVS`), `--map_seed=<seed>` fixes the map.
- `train/collect_smoke.py` is a small reference for the trainer side. It is not one of the tests.

## Architecture

The scene holds only one script. It builds everything else **in code at runtime**. Everything under
`addons/` is third-party.

```
main.tscn                  main scene, holds only the script below
shared/                    what every game uses
  main.gd                  orchestrator: light, camera, N environments, one Sync node, list of games
  game_environment.gd      base of each game's environment.gd: what main.gd needs from it
  fly_camera.gd            camera of a human player
  building/box_body.gd     creates the physics bodies of blocks
games/tower/               test game: environment.gd, build_system.gd (all rules), player.gd, tests/
games/bridge/              the main game
  environment.gd           one environment: terrain, cubes and its own nodes below
  board.gd                 grid state and rules that need no physics (no nodes)
  block_spec.gd            fields of a block type; the types are blocks/*.tres
  build_system.gd          cursor, placement, physics bodies, win and loss
  human_input.gd, hud.gd   keyboard and text on screen: what only a human uses
  agent/
    rl_agent_controller.gd actions, reward, episode end and reset
    observation_encoder.gd board to observation (static functions, only reads)
  docs/
  tests/                   run from the command line, not exported
tools/live/                lets an AI agent play a game while the user watches, not exported
```

`games/bridge/docs/extending.md` has a diagram of how these parts call each other.

What is easy to break:

- **Many environments run in one process**, side by side at an X/Z offset. Use local positions, not
  `global_position`, in everything that belongs to one environment.
- **The `Sync` node is added last**, because it looks for the agents only once, at the start. Every
  agent must be in the tree by then.
- **`environment.gd::setup()` injects data before `add_child()`**, so that `_ready()` of the
  children sees it. Set new fields that `_ready()` needs there too.
- **An agent resets only its own environment**, in the same physics step that ends the episode. So
  `get_info()` reports the stored result, not the current state.
- **There are two kinds of `Vector3i`.** In a cell, y is in meters. In a spot, where a placed block
  is stored, y is the bottom of the block in levels of 0.1 m. `heights[x][z]` is the top of the
  terrain in a column.
- **The keyboard and the agent call the same `BuildSystem` methods.** Never put a game rule in
  either of them.

## Where new code goes

`games/bridge/docs/extending.md` has a recipe for each kind of addition: block type, observation
value, action, reward term and game rule. Read it before adding one, and keep it correct when the
design changes. The rules behind it:

- Scripts of one game go in its folder in `games/`. A game may use `shared/`, but no other game.
  When you move a script, move its `.uid` file with it and update the `res://` paths that name it.
- A new game is a folder in `games/` with an `environment.gd` that extends
  `shared/game_environment.gd`, and an entry in `GAMES` in `shared/main.gd`. Nothing else in
  `shared/` may name a game.
- A rule that can be decided from grid cells alone belongs in `Board`, with a check in
  `games/bridge/tests/test_board.gd`. A rule that needs positions or velocities of the physics bodies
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
godot --headless --path . --script res://games/bridge/tests/test_board.gd                       # grid rules
godot --headless --path . --script res://games/bridge/tests/test_observation_encoder.gd         # observation image
godot --headless --path . --script res://games/bridge/tests/test_world.gd                       # terrain and cube positions
godot --headless --path . --script res://games/bridge/tests/test_player.gd                      # keyboard and HUD
godot --headless --path . --script res://games/bridge/tests/test_episode_end.gd                 # reporting of episode ends
godot --headless --fixed-fps 60 --path . --script res://games/bridge/tests/trace_episodes.gd    # whole game
godot --headless --path . --script res://games/tower/tests/test_tower.gd                        # rules of the tower game
```

`trace_episodes.gd` plays seeded episodes and prints a hash of all observations, rewards and
episode ends. For a refactoring, run it before and after: the hash must not change. A change
to the rules, the terrain or the observation is expected to change it.

## Verifying GDScript changes

After editing a `.gd` file, check the editor/compiler diagnostics (e.g. via the `godot-ai`
MCP `logs_read` / reload) before claiming it works — do not trust a stale running instance.
