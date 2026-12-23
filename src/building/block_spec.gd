extends Resource
## Describes one type of block. The game reads every difference between block
## types from here. The types a player can choose are listed in
## build_system.gd::BLOCKS.

@export var display_name := ""
## Edge lengths in meters. The height must be a multiple of 0.1 m, so that the next
## block stands directly on this one.
@export var size := Vector3.ONE
@export var color := Color.WHITE
## True if the block is part of the chain that has to link the cubes. Such a block
## must be 0.1 m high.
@export var connects := false
## Value of the cells that this block fills in the observation grid, from 5 on. The
## smaller values are taken, see observation_encoder.gd.
@export var obs_code := 5
