extends Resource
## Describes one type of block. The game reads every difference between block
## types from here. The types a player can choose are listed in
## build_system.gd::BLOCKS.

@export var display_name := ""
## Edge lengths in meters. A block stands on the floor of its 1 m grid cell and
## fills the whole cell for placement, however flat it is.
@export var size := Vector3.ONE
@export var color := Color.WHITE
## True if the block is part of the bridge deck, which has to link the cubes.
@export var connects := false
## Channel of the observation image that shows the top of this block. Types can
## share a channel; it then shows the highest of them in each column.
@export var obs_channel := 0
