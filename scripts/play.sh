#!/usr/bin/env bash
# Play the game by keyboard on a virtual display that a VNC viewer can show.
# Sets CONTROL_MODE to HUMAN for the session and to TRAINING when it ends.
# With --watch it opens only the display, in which Claude Code starts and plays a game.
# --map_seed plays the map with that seed, which the game shows on screen, again.
# Usage: scripts/play.sh [--watch | --map_seed=SEED] [WIDTHxHEIGHT]    (Ctrl+C to stop)
set -euo pipefail
cd "$(dirname "$0")/.."
# A shell started by "ssh <host> <command>" may not have this directory in PATH.
PATH="$HOME/.local/bin:$PATH"

DISPLAY_NUM=79
PORT=5979
WATCH=
MAP_SEED=
case "${1:-}" in
	--watch) WATCH=1; shift ;;
	--map_seed=*) MAP_SEED=$1; shift ;;
esac
SIZE=${1:-2880x1800}

set_mode() {
	sed -i "s/^var CONTROL_MODE := .*/var CONTROL_MODE := Sync.ControlModes.$1/" src/voxel_terrain.gd
}

if (exec 3<>"/dev/tcp/localhost/$PORT") 2>/dev/null; then
	echo "Port $PORT is in use: the game may already be running." >&2
	exit 1
fi

cleanup() {
	[ "$WATCH" ] || set_mode TRAINING
	kill $(jobs -p) 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

[ "$WATCH" ] || set_mode HUMAN
Xtigervnc ":$DISPLAY_NUM" -geometry "$SIZE" -localhost -SecurityTypes None -rfbport "$PORT" 2>/dev/null &
display=$!
until (exec 3<>"/dev/tcp/localhost/$PORT") 2>/dev/null; do
	kill -0 "$display" 2>/dev/null || { echo "The virtual display did not start." >&2; exit 1; }
	sleep 0.2
done

echo "Display ready on localhost:$PORT. Press Ctrl+C to stop."
if [ "$WATCH" ]; then
	wait "$display"
	exit
fi
# In the background, so that the traps run at once instead of after the game exits.
DISPLAY=":$DISPLAY_NUM" godot --path . --resolution "$SIZE" ${MAP_SEED:+-- "$MAP_SEED"} &
wait $!
