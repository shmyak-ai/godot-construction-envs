#!/usr/bin/env bash
# Run on your own computer: starts the game on the remote machine over SSH and
# opens it in a VNC viewer. Closing the viewer stops the game.
# Usage: play_remote.sh <ssh-host> [--watch | [--game=NAME] [--map_seed=SEED]] [WIDTHxHEIGHT]    (a Host name from ~/.ssh/config)
set -euo pipefail

host=${1:?Usage: play_remote.sh <ssh-host> [--watch | [--game=NAME] [--map_seed=SEED]] [WIDTHxHEIGHT]}
options=${*:2}    # for play.sh
PORT=5979

# -tt gives the remote script a terminal, so it is stopped when the connection closes.
ssh -tt -o ExitOnForwardFailure=yes -L "$PORT:localhost:$PORT" "$host" \
	"~/src/godot-construction-envs/scripts/play.sh $options" </dev/null &
connection=$!
trap 'kill "$connection" 2>/dev/null || true' EXIT
trap 'exit 130' INT TERM HUP

# The tunnel accepts connections before the display is up, so wait for the VNC greeting.
until [ "$( (exec 3<>"/dev/tcp/localhost/$PORT" && head -c 3 <&3) 2>/dev/null)" = RFB ]; do
	kill -0 "$connection" 2>/dev/null || { echo "The remote game did not start." >&2; exit 1; }
	sleep 0.5
done

if command -v vncviewer >/dev/null; then
	vncviewer "localhost::$PORT"
else
	echo "vncviewer not found. Connect a VNC viewer to localhost, port $PORT. Ctrl+C stops the game."
	wait "$connection"
fi
