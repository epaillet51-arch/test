#!/bin/sh
# Plays a LAN match between four game processes on this computer.
# Usage: tests/run_lan_test.sh [path to godot]
cd "$(dirname "$0")/.." || exit 1
godot="${1:-godot}"
LAN_DIR=$(mktemp -d)
export LAN_DIR
pids=""
for role in ann bob cas dora; do
	# Each one gets its own user folder, like a separate device.
	mkdir -p "$LAN_DIR/home-$role"
	LAN_ROLE=$role XDG_DATA_HOME="$LAN_DIR/home-$role" "$godot" --headless --max-fps 60 --script tests/lan_test.gd &
	pids="$pids $!"
done
result=0
for pid in $pids; do
	wait "$pid" || result=1
done
rm -r "$LAN_DIR"
[ $result = 0 ] && echo "LAN test passed" || echo "LAN test FAILED"
exit $result
