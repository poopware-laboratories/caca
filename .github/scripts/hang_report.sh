#!/bin/sh
# Run a command, and where a hang would print nothing at all, say where it
# hung instead of waiting for the step's timeout. `zig build test` on macOS
# has printed nothing for a step's whole 15 minutes (TODO.md): the hang is
# outside every test, so `--test-timeout` cannot name it. After `limit`
# seconds this prints the processes under the command, samples every one of
# them, and kills them all, so the step fails with a report.
#
# Usage: hang_report.sh <limit-seconds> <command> [args...]
#
# HANG_REPORT_OS overrides the platform it watches on (Darwin by default
# from `uname -s`), so the watchdog itself can be exercised where macOS
# cannot.
set -eu

limit=$1
shift

if [ "${HANG_REPORT_OS:-$(uname -s)}" != Darwin ]; then
	exec "$@"
fi

# The process `$1` and everything under it, the command first: the build
# runner runs its tests as grandchildren, and a hang is usually one of
# those.
tree() {
	ps -Ao pid,ppid | awk -v root="$1" '
		{ children[$2] = children[$2] " " $1 }
		END {
			frontier = root
			while (frontier != "") {
				n = split(frontier, pids, " ")
				frontier = ""
				for (i = 1; i <= n; i++) {
					print pids[i]
					frontier = frontier " " children[pids[i]]
				}
			}
		}'
}

"$@" &
pid=$!
(
	n=0
	while [ "$n" -lt "$limit" ]; do
		kill -0 "$pid" 2>/dev/null || exit 0
		sleep 1
		n=$((n + 1))
	done
	echo "::error::$1 ran for $limit seconds; where it is:"
	ps -Ao pid,ppid,stat,etime,command | grep -E 'zig|/test' | grep -v grep || true
	tree "$pid" | while read -r p; do
		echo "--- sample of $p"
		sample "$p" 1 1 -mayDie -file /dev/stdout 2>&1 | head -60 || true
	done
	# Every process, not just the children: a killed `zig build` would
	# otherwise leave its `maker` and the test binary holding the step's
	# output open, and the step would wait for them until its own timeout.
	tree "$pid" | while read -r p; do
		kill -KILL "$p" 2>/dev/null || true
	done
) &
watchdog=$!
status=0
wait "$pid" || status=$?
kill "$watchdog" 2>/dev/null || true
wait "$watchdog" 2>/dev/null || true
exit "$status"
