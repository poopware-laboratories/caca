#!/bin/sh
# Run a command, and where a hang would print nothing at all, say where it
# hung instead of waiting for the step's timeout. `zig build test` on macOS
# has printed nothing for a step's whole 15 minutes (TODO.md): the hang is
# outside every test, so `--test-timeout` cannot name it. After `limit`
# seconds this prints the processes under the command and samples the
# stuck ones, then kills them, so the step fails with a report.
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
	{
		pgrep -P "$pid" 2>/dev/null || true
		echo "$pid"
	} | while read -r child; do
		echo "--- sample of $child"
		sample "$child" 1 1 -mayDie -file /dev/stdout 2>&1 | head -60 || true
	done
	pkill -KILL -P "$pid" 2>/dev/null || true
	kill -KILL "$pid" 2>/dev/null || true
) &
watchdog=$!
status=0
wait "$pid" || status=$?
kill "$watchdog" 2>/dev/null || true
wait "$watchdog" 2>/dev/null || true
exit "$status"
