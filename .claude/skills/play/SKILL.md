---
name: play
description: Claude plays one live game of Bridge while the user watches it in a window. Use when the user says "play", asks for a game or another game, or wants a map played again by its seed. Not for keyboard play by the user, replays, tests or training.
---

# Play a live game

You play one game yourself, live, while the user watches. Don't start the keyboard mode, a replay or
a trainer.

`tools/live/play.gd` runs the real game and plays the moves you send. You play through the RL agent:
the script prints the agent's observation as text and turns your moves into the agent's actions.

## What you may know

You must know exactly what the agent knows, and find your own way to play:

- Don't print anything else about the game, don't read the map in another way, and don't try moves
  before the live game.
- Never write strategies, tips or lessons from a game into this skill or any other file.

## The game

**Goal.** Connect the two cubes, one on each bank of a river, with a bridge that stands.

**Map.** 25 × 25 columns of 1 m × 1 m, x from 0 to 24 and z from 0 to 24. The river runs along z.
The cursor starts at the blue cube.

**Blocks.** A game has 130 blocks, plates and supports together. Placed blocks are physics bodies and can't be
removed.

| Block | Width | Height | Links the cubes |
|---|---|---|---|
| plate | 1 m × 1 m | 0.1 m (1 layer) | yes |
| support | 0.1 m × 0.1 m | 1 m (10 layers) | no |

**Placement.** A block can be placed on every column, in any order of types. It appears directly on
top of the highest block, cube or ground of the column. The next block can be placed only when every
block has stayed at or below 0.15 m/s for 0.25 s. The cursor and the block type can change meanwhile.

**Link.** A chain of plates must link the cubes. Only the uppermost plate of each column counts, even
if supports stand on it. Two of them are linked when their columns are side by side and they are at most
two layers apart in height, at any height. The tops of the cubes are in layer 60. A cube is linked to the
uppermost plate of a column beside it if that plate is in layers 58 to 62. Corners don't link.

**End.**

- Won: the cubes are linked and every block stays still for 10 seconds.
- Collapsed: a block moves more than 0.2 m from the place where it was put.
- Out of blocks: all 130 blocks are placed and still, and the cubes are not linked.
- A live game has no step limit, so the value for the steps left stays at 1.

## Moves

| Move | Effect |
|---|---|
| `l` `r` | cursor −x, +x |
| `u` `d` | cursor −z, +z |
| `t` | switch the block type (plate, support) |
| `p` | place a block, as soon as the blocks are stable |
| `g6,13` | go to column x 6, row z 13 |
| `q` | quit |

A number repeats the move after it: `2p` places two blocks. Put a space between `g6,13` and a number
after it. A cursor that moves past the edge goes on at the opposite edge.

## Observation

Each report has the state, the cursor, the values of the vector and the grid. The grid is printed in
layers of 0.1 m from the top down, with x to the right and z down. Equal layers next to each other
are printed once. Layer 60 is the deck: a plate there is level with the tops of the cubes.

`.` empty, `#` ground, `C` cube, `+` where the next block would go, `=` plate linked to a cube,
`p` any other plate, `s` support

The grid shows where blocks were placed. Only the vector shows whether they moved. Section 5 of
`docs/trainer_env_wrapper.md` explains each value of the vector.

## Steps

1. Find out where the user can see the game. Use the first row that fits:

   | Check | Where the game appears |
   |---|---|
   | The user said where they want to watch | there |
   | Port 5979 on localhost answers | virtual display: it is already open |
   | `$SSH_CONNECTION` is empty, and `$DISPLAY` or `$WAYLAND_DISPLAY` is set | desktop: the user sits at this machine |
   | `$SSH_CONNECTION` is set | virtual display: the user can't see the screen of this machine |
   | None of these | ask the user |

   The desktop needs no preparation. If the virtual display is not open yet, ask the user to run
   `play_remote.sh <ssh-host> --watch` on their own computer, and wait until the port answers.
2. Start the game as a background task, with an empty moves file in a temporary folder:

   ```bash
   # desktop
   godot --path . --script res://tools/live/play.gd -- --moves_file=<file>
   # virtual display
   DISPLAY=:79 godot --path . --script res://tools/live/play.gd -- --moves_file=<file>
   ```

   Every game has a new random map. Add `--map_seed=<seed>` only if the user wants a map again. The
   output starts with the seed of the map. Use it only for that.
3. Read the first observation. Then append moves to the file in small groups
   (`echo "g6,13 2p" >> <file>`). Use `g<x>,<z>` to reach a column, because a forgotten single step
   shifts all moves after it. About a second after each group is played, the output has the new
   observation. Read it before you send the next group.
   Check its `state` line every time: `building` means that the game goes on, `won`,
   `collapsed` or `out_of_blocks` that it has ended. After a loss, send no more moves and tell the user at once. If a script
   sends several groups, it must make this check after each group and stop when the game has ended.
4. When the game has ended, tell the user the result and the seed. The result stays on screen, so
   leave it there. Before the next game, append `q` to close this one. After the user closes the
   game window or the viewer, check that your game process has ended, and stop it if not.

The user can fly the camera during the game, but the building keys are off.
