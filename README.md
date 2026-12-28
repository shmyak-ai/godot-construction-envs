# Bridge

A Godot 4.8 reinforcement-learning environment. An agent must connect two cubes
(blue and red) on the two banks of a procedurally generated river by placing
physics blocks — flat **plates** and thin **supports** — to build a structure
that links them and stays standing. Episodes end on a **win** (the cubes are
connected by plates and the structure is at rest), a **collapse** (any placed
block falls or topples), when all 130 blocks are placed and the cubes are not
linked, or after 1000 steps when an agent plays.

The game is driven either by a human (keyboard) or by an RL agent through the
[`godot_rl_agents`](https://github.com/edbeeching/godot_rl_agents) addon. A single
Godot process hosts **N independent environments** at once (each its own terrain,
cubes and agent), so one process is already a vectorized environment of size N.

- Engine: Godot **4.8**, Forward Plus renderer, **Jolt Physics**.
- Observation: a `65 × 25 × 25` uint8 grid of cell types (`grid_2d`) and 9 floats (`vector`).
- Action: one discrete head of size 6 (move cursor ±x/±z, toggle block, place).

The game scripts are in `src/`. See `CLAUDE.md` for the code
architecture and `docs/extending.md` for how to add blocks, actions, rewards and rules.

## Installing the addons

The addons are not stored in this repository, so install them once after cloning.
The project does not work without them.

| Addon | Version | Purpose |
|---|---|---|
| [`godot_rl_agents`](https://github.com/edbeeching/godot_rl_agents_plugin) | commit `998c357` | connects the game to a Python trainer |
| [`godot_ai`](https://github.com/hi-godot/godot-ai) | 4.6.2 | lets an AI assistant control the Godot editor over MCP |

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

## Tool for checking the display

Claude Code uses [ImageMagick](https://imagemagick.org) to take screenshots of the virtual
display (`scripts/play.sh`) and check that the game window looks right. The game itself
does not need it. On Ubuntu:

```bash
sudo apt install --no-install-recommends imagemagick
```

## Running in the editor

Open the project in Godot 4.8 and run the main scene (`voxel_terrain.tscn`). The
run mode is the `CONTROL_MODE` variable at the top of `src/voxel_terrain.gd`:

- `Sync.ControlModes.HUMAN` — play by hand (auto-runs a **single** environment).
  Controls are shown in the on-screen HUD.
- `Sync.ControlModes.TRAINING` (default) — connect to a Python trainer over TCP
  (port `11008`). With no trainer listening it falls back to human controls.

The screen shows the seed of the current map. To play that map again, launch the game with
`-- --map_seed=<seed>`, or use `scripts/play.sh --map_seed=<seed>`. **R** then restarts on the
same map. The seed brings back the map, not the moves.

The in-process environment count is `NUM_ENVS` (default 4), overridable at launch
with `--n_envs=<N>`.

## Letting an AI agent play

An AI agent such as Claude Code can also play the game live while you watch. In Claude Code, type
`/play` or ask for a game. This starts the skill in `.claude/skills/play/SKILL.md`, which holds the
rules, the moves and the steps. The game opens in a window on your desktop, or, if you work over
SSH, on a virtual display that `scripts/play_remote.sh <ssh-host> --watch` shows on your own
computer. The skill uses `tools/live/play.gd`, which reads moves from a file and prints the
observation as text, so another AI agent can play in the same way.

The AI agent gets the same observation as the RL agent, from the same code, and its moves become the
same six actions. The differences are:

| | RL agent | AI agent |
|---|---|---|
| Form of the observation | numbers: `grid_2d` and `vector` | the same values as text, with equal neighboring layers printed once and the vector rounded to 3 decimals |
| When it gets one | after every step | at the start, about a second after each group of moves, and at the end of the game |
| Steps left (`vector[7]`) | falls from 1 to 0 | always 1, because a live game has no step limit |
| Result | reward, `done` and `info`, but not the last observation of an episode | a `state` line, such as `building` or `won`, and the last observation; no reward |
| Rules of the game | not given, learned from the reward | described in the skill |
| Shortcuts | none | go to a column, repeat a move, wait until a block can be placed |

The script also prints the seed of the map, only so that the same map can be played again.

## Building the binary for a trainer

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
   GodotEnv(env_path="path/to/Bridge/build/bridge", port=11008, n_envs=8, show_window=False)
   ```

## Training against it

Each collector launches one binary on its own port (`11008 + i`) and talks the
`godot_rl` TCP protocol. A Bridge process exposes `n_agents == N` environments,
so total envs = `collectors × N`. `train/collect_smoke.py` is a small reference
harness.

To **implement an environment wrapper** for the trainer (one that drives several
Bridge environments / collectors), follow `docs/trainer_env_wrapper.md`.
