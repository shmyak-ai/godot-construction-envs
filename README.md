# godot-construction-envs

3D construction games, made in Godot 4.8, that serve as environments for AI and reinforcement learning (RL) agents. 
Each game has its own folder in `games/`, and the launch argument `--game=<name>` selects one:

- `bridge` (default): the main game. Except for the last section, this document describes it.
- [`tower`](#tower): a small test game for the keyboard only.

## Bridge

In **Bridge**, the player must connect two cubes on opposite banks of a river by placing physics
blocks: flat **plates** and thin **supports**. The bridge must link the cubes and stay standing. Each
new map is procedurally generated.

The package has two main purposes:

| Purpose | Who plays | What it is for |
|---|---|---|
| [**1. AI agent play**](#part-1-ai-agent-play) | an AI agent based on a language model, such as a coding assistant | watch live how the agent plans and builds a bridge from the rules alone |
| [**2. RL environment**](#part-2-rl-environment) | a reinforcement learning (RL) agent | train the agent over many games, with a reward |

Both play the same game with the same rules. You can also [play it yourself](#playing-it-yourself)
with the keyboard.

## Installing the addons

The addons are not stored in this repository, so install them once after cloning.
The project does not work without them.

| Addon | Version | Purpose |
|---|---|---|
| [`godot_rl_agents`](https://github.com/edbeeching/godot_rl_agents_plugin) | commit `998c357` | connects the game to a Python trainer |
| [`godot_ai`](https://github.com/hi-godot/godot-ai) | 4.6.2 | lets an AI assistant control the Godot editor over MCP during development; not used to play |

From the project root:

```bash
tmp=$(mktemp -d)
git clone https://github.com/edbeeching/godot_rl_agents_plugin "$tmp/rl"
git -C "$tmp/rl" checkout 998c357
mkdir -p addons
cp -r "$tmp/rl/addons/godot_rl_agents" addons/

curl -fL -o "$tmp/godot-ai.zip" \
  https://github.com/hi-godot/godot-ai/releases/download/v4.6.2/godot-ai-v4-plugin.zip
unzip "$tmp/godot-ai.zip" -d .

godot --headless --import
```

Use `godot-ai-v4-plugin.zip`: the similarly named `godot-ai-plugin.zip` in the same
release does not contain the full addon. The last command makes Godot import the
assets and register the addon scripts; replace `godot` with the path to your Godot
4.8 binary if it is not on `PATH`.

The first import prints an error about `addons/godot_rl_agents/icon.png`. It is harmless:
the plugin loads before its icon has been imported.

---

## Part 1: AI agent play

An AI agent plays one game live while you watch it in a window. Any AI agent that can run shell
commands and read and write files can play. No trainer and no exported binary are needed.

### Starting a game

Open your agent in the project root and ask it:

> Read `games/bridge/docs/ai_agent_play.md` and play a game.

That file has everything the agent needs: the rules, the moves and the steps to start and play a
game.

### How it works

The agent starts the game with `tools/live/play.gd`:

```bash
godot --path . --script res://tools/live/play.gd -- --moves_file=<file>
```

1. The script prints the current state of the game as text.
2. The agent reads it and appends its next moves to the moves file.
3. The game plays these moves in the window, and the script prints the new state.

This repeats until the game ends. The script also prints the seed of the map. Add
`--map_seed=<seed>` to play the same map again.

### Watching over SSH

If the agent runs on a remote machine, run this on your own computer before the game starts:

```bash
scripts/play_remote.sh <ssh-host> --watch
```

It opens a virtual display of the remote machine in a VNC viewer, and the game appears there.

Optionally, install [ImageMagick](https://imagemagick.org) on the remote machine. The agent can then
take screenshots of the virtual display to check that the game window looks right. On Ubuntu:

```bash
sudo apt install --no-install-recommends imagemagick
```

---

## Part 2: RL environment

An RL agent plays through the [`godot_rl_agents`](https://github.com/edbeeching/godot_rl_agents)
addon, which connects the game to a Python trainer over TCP. The trainer itself is not part of this
repository. A single Godot process hosts **N independent environments** at once (each its own
terrain, cubes and agent), so one process is already a vectorized environment of size N.

- Observation: a `65 × 25 × 25` uint8 grid of cell types (`grid_2d`) and 9 floats (`vector`).
- Action: one discrete head of size 6 (move cursor ±x/±z, toggle block, place).
- Protocol and episode ends: `games/bridge/docs/trainer_env_wrapper.md`. Reward: `games/bridge/agent/rl_agent_controller.gd`.

### Running in the editor

Start your trainer, then open the project in Godot 4.8 and run the main scene (`main.tscn`).
By default the game connects to a trainer on port `11008`. With no trainer listening it falls back
to human controls.

The number of environments in the process is `NUM_ENVS` in `shared/main.gd` (default 4),
overridable at launch with `--n_envs=<N>`.

### Building the binary for a trainer

A trainer that collects experience in parallel launches **exported binaries**
(one per collector/process), so you need to export the game once.

1. **Install export templates** for Godot 4.8 (one-time, the usual blocker):
   in the editor, *Editor → Manage Export Templates → Download and Install*.
   They must match your editor version (e.g. 4.8). Until installed, export is
   disabled.
2. **Export from the GUI** (recommended): *Project → Export…* — the `Linux`
   preset is already present (from `export_presets.cfg`) with its path set to
   `build/bridge.x86_64`. Select it, click **Export Project…**, and **uncheck
   "Export With Debug"** for a release build. The preset has `embed_pck=true`, so
   this produces a single self-contained `build/bridge.x86_64` (untick **Embed
   PCK** if you'd rather have a separate `build/bridge.pck` beside it).
3. **Or export headlessly** from a terminal. `godot` is usually not on `PATH`, so
   call your Godot 4.8 binary directly (adjust the name to yours):

   ```bash
   mkdir -p build
   ~/Godot/<godot-4.8-binary> --headless --export-release "Linux" build/bridge.x86_64
   ```

   Optionally symlink it so the bare `godot` command works:
   `ln -s ~/Godot/<godot-4.8-binary> ~/.local/bin/godot`.
4. The trainer points at the binary **without** the suffix — `godot_rl`'s
   `GodotEnv` appends `.x86_64` itself:

   ```python
   GodotEnv(env_path="path/to/godot-construction-envs/build/bridge", port=11008, n_envs=8, show_window=False)
   ```

### Training against it

Each collector launches one binary on its own port (`11008 + i`) and talks the
`godot_rl` TCP protocol. A Bridge process exposes `n_agents == N` environments,
so total envs = `collectors × N`. `train/collect_smoke.py` is a small reference
harness.

To **implement an environment wrapper** for the trainer (one that drives several
Bridge environments / collectors), follow `games/bridge/docs/trainer_env_wrapper.md`.

---

## How the two uses differ

The AI agent gets the same observation as the RL agent, from the same code, and its moves become the
same six actions. The differences are:

| | RL agent | AI agent |
|---|---|---|
| Form of the observation | numbers: `grid_2d` and `vector` | the same values as text, with equal neighboring layers printed once and the vector rounded to 3 decimals |
| When it gets one | after every step | at the start, about a second after each group of moves, and at the end of the game |
| Steps left (`vector[7]`) | falls from 1 to 0 | always 1, because a live game has no step limit |
| Result | reward, `done` and `info`, but not the last observation of an episode | a `state` line, such as `building` or `won`, and the last observation; no reward |
| Rules of the game | not given, learned from the reward | described in the instructions |
| Shortcuts | none | go to a column, repeat a move, wait until a block can be placed |

## Playing it yourself

Set the `CONTROL_MODE` variable at the top of `shared/main.gd` to `Sync.ControlModes.HUMAN` and
run the main scene (`main.tscn`) in Godot. This starts a **single** environment, and the
screen shows the controls. Set the variable back to `Sync.ControlModes.TRAINING` to use a trainer.

The screen also shows the seed of the current map. To play that map again, launch the game with
`-- --map_seed=<seed>`, or use `scripts/play.sh --map_seed=<seed>`. **R** then restarts on the
same map. The seed brings back the map, not the moves.

A plate is cyan while a chain of plates links it to a cube, and yellow otherwise. The AI and RL agents
see the same in their observation, where linked plates have their own value.

## Changing the game

The game scripts are in `games/bridge/`, and what every game can use is in `shared/`.
`games/bridge/docs/extending.md` shows how the scripts fit together and how to add blocks,
actions, rewards and rules.

## Tower

Build a tower 13 m high on a 5 × 5 m platform. The game gives cubes, beams and slabs in a random
order and shows the next one. You choose where each block goes and how it is turned. You win when the
tower reaches the target height and stands still for 10 seconds. You lose when a block falls or all
30 blocks are used up.

```bash
godot --path . -- --game=tower                      # on this machine
scripts/play_remote.sh <ssh-host> --game=tower      # from your own computer, over SSH
```

The screen shows the controls. The rules are in `games/tower/build_system.gd`.
