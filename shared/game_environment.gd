@abstract
extends Node3D
## What shared/main.gd needs from one environment of any game. Each game extends this
## script and adds it to main.gd::GAMES.

## Which environment this is in the layout. Only environment 0 draws the HUD, so N
## environments don't stack N overlapping HUDs on screen.
var env_index := 0

## Seed of every map of this environment, or -1 for a new random map each time.
var fixed_map_seed := -1

## Build the world and add the keyboard input, the HUD and, if the game has one, the RL agent. main.gd calls this
## once, after this node is in the tree at its layout offset.
@abstract func setup() -> void

## Edge length in meters of the square that this environment covers from its origin along
## +X and +Z.
@abstract func size() -> int

## Where the camera of a human player starts, relative to this node. Called after setup().
@abstract func camera_view() -> Transform3D
