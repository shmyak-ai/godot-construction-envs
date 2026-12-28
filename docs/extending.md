# Adding new parts to the game

This guide says which files to change for each kind of addition. Paths are relative to `src/`
unless they start with `tests/` or `docs/`.

## How the parts fit together

```
   keyboard ─► player/human_input.gd ──┐             ┌──► player/hud.gd (text on screen)
                                       ▼             │ signal `changed`
   trainer ─► agent/rl_agent_ ──► building/build_system.gd ──► physics bodies
              controller.gd            │ owns
                  │                    ▼
                  │              building/board.gd ◄── world/environment.gd (terrain, cubes)
                  │                    │ stores blocks described by
                  │                    ▼
                  │              building/block_spec.gd + building/blocks/*.tres
                  ▼
   trainer ◄─ agent/observation_encoder.gd (reads the board)
```

- `Board` knows the grid and its rules. It has no nodes, so its tests need no physics.
- `BuildSystem` knows the physics bodies, the cursor and the state of the game.
- The keyboard and the RL agent call the same `BuildSystem` methods, so both play by the same
  rules. Never put a game rule in either of them.

## Where to start

| I want to add | Files to change | Test | Trained agents |
|---|---|---|---|
| [a block type](#a-block-type) | new `building/blocks/*.tres`, `BLOCKS` in `building/build_system.gd` | `tests/test_board.gd` if it `connects` | retrain |
| [an observation value](#an-observation-value) | `agent/observation_encoder.gd` | `tests/test_observation_encoder.gd` | retrain, new input shape |
| [an action](#an-action) | `agent/rl_agent_controller.gd`, `player/human_input.gd` | `tests/test_player.gd` | retrain, new output size |
| [a reward term](#a-reward-term) | `agent/rl_agent_controller.gd` | a new check that drives the agent as `tests/test_episode_end.gd` does | retrain |
| [a game rule](#a-game-rule) | `building/board.gd` or `building/build_system.gd` | `tests/test_board.gd` | retrain |

After any of these:

1. Run the tests listed in `AGENTS.md`. The hash of `tests/trace_episodes.gd` is expected to
   change.
2. If the actions, observation, reward, `done` or `info` changed, update
   `docs/trainer_env_wrapper.md`, because the training package relies on it.

## A block type

Example: a half pillar, 0.5 m high.

1. Copy `building/blocks/support.tres` to `building/blocks/half_pillar.tres` and change the
   values. `building/block_spec.gd` explains each field.

   ```
   display_name = "HALF PILLAR"
   size = Vector3(0.2, 0.5, 0.2)
   color = Color(0.5, 0.5, 0.55, 1)
   connects = false
   obs_code = 7
   ```

2. Add it to the end of `BLOCKS` in `building/build_system.gd`.

The size, color, placement, HUD text and observation follow from the file. Two limits:

- **Heights are multiples of 0.1 m.** A block that `connects` must be exactly 0.1 m high, because
  `Board` compares only the bottoms of neighbors.
- **The block type in the vector changes.** It spreads the types evenly over 0 to 1, so with three
  types the support has the value 0.5 instead of 1.

`obs_code` is the value of its cells in the observation grid. Take the next free number, and add a
character for it to `CELLS` in `tools/live/play.gd` and a row to the table in
`docs/trainer_env_wrapper.md`.

If the new type behaves differently, for example a rope, a data file is not enough. Add a field
to `BlockSpec` when the difference is a value. Only when it needs its own code, give the spec a
script that extends `BlockSpec`, with a method that `BuildSystem.place()` calls.

## An observation value

Example: the number of placed blocks, as a fraction of 100.

1. In `agent/observation_encoder.gd`, add its name to the end of `VECTOR_NAMES` and its value to the
   end of the array in `encode_vector()`:

   ```gdscript
   minf(board.blocks.size() / 100.0, 1.0),
   ```

2. In `tests/test_observation_encoder.gd`, add the value to `_test_vector()`.
3. Add it to the table in `docs/trainer_env_wrapper.md`, and update the size of the vector there.

Add values at the end, because the training package refers to them by position. Something that
belongs to a place on the map is better shown in the grid, as a new cell value. The encoder must
only read the board, never change it. What it needs from the physics bodies, it gets from
`BuildSystem`.

## An action

Example: action 6 moves the cursor diagonally.

1. In `agent/rl_agent_controller.gd`, raise `size` in `get_action_space()` to 7 and add a line to
   `set_action()`:

   ```gdscript
   6: bs.move_cursor(Vector3i(1, 0, 1))
   ```

2. Add a key for it in `player/human_input.gd`, and name the key in the controls text of
   `player/hud.gd`:

   ```gdscript
   KEY_PAGEDOWN: bs.move_cursor(Vector3i(1, 0, 1))
   ```

3. Check the key in `tests/test_player.gd`, and add the action to the table in
   `docs/trainer_env_wrapper.md`.

If the action does something new, write a method for it in `building/build_system.gd` and call
that method from both places. End the method with `changed.emit()`, so that the HUD updates.

## A reward term

Example: each placed block costs 0.01.

In `agent/rl_agent_controller.gd`, store what the term compares against, add the term in
`_physics_process()` **before** the check for the end of the episode, and restore the stored
value in `reset()`:

```gdscript
var _block_count := 0

# in _physics_process(), next to the existing reward
var block_count: int = bs.board.blocks.size()
reward -= 0.01 * (block_count - _block_count)
_block_count = block_count

# in reset()
_block_count = 0
```

The order matters: the world is rebuilt in the step that ends an episode, so a term computed
after that would describe the new world. Always change `reward` with `+=` or `-=`, because
`Sync` collects it and sets it back to 0.

## A game rule

Decide first where the rule belongs:

- **It can be decided from grid cells** (what is filled, how many blocks, what touches what):
  `building/board.gd`, with a check in `tests/test_board.gd`.
- **It needs positions or speeds of the physics bodies** (falling, leaning, shaking):
  `_physics_process()` in `building/build_system.gd`.

Example: the game is lost when no blocks are left and the cubes are not linked. The number of
blocks is known to the board, so the count is in `Board`. Whether the last block has settled needs
the speeds, so `BuildSystem` ends the game in `_physics_process()`:

```gdscript
# building/board.gd
const MAX_BLOCKS := 130

func blocks_left() -> int:
	return MAX_BLOCKS - blocks.size()

# building/build_system.gd, in _physics_process()
if board.blocks_left() == 0 and not board.is_linked() and _settle_timer >= SETTLE_TIME:
	_set_state(GameState.OUT_OF_BLOCKS)
```

The keyboard and the agent both play through `BuildSystem`, so the rule holds for both.

A rule that ends the game in a new way also needs a value in `GameState`, a text in
`player/hud.gd`, a method like `is_collapsed()`, and a name in the `state` line of
`tools/live/play.gd`. The agent and the keyboard ask only `is_over()`.
