#!/bin/sh
# Tests for hang_report.sh: where it does not watch, the command runs as
# it is (output and exit code); where it watches, a command that ends is
# left alone and one that hangs is reported, then killed with 137, along
# with everything it started.
set -u

script=$(dirname "$0")/hang_report.sh
failures=0

check() { # what, expected, actual
	if [ "$2" != "$3" ]; then
		printf 'FAIL: %s: expected "%s", got "%s"\n' "$1" "$2" "$3" >&2
		failures=$((failures + 1))
	fi
}

# Where it does not watch, the command runs as it is.
out=$(sh "$script" 5 sh -c 'printf hi; exit 3')
status=$?
check "the output passes through" "hi" "$out"
check "the exit code passes through" "3" "$status"

# Where it watches, a command that ends in time is left alone.
start=$(date +%s)
HANG_REPORT_OS=Darwin sh "$script" 30 sh -c 'exit 7' >/dev/null 2>&1
status=$?
check "an ending command keeps its code" "7" "$status"
elapsed=$(($(date +%s) - start))
if [ "$elapsed" -ge 30 ]; then
	echo "FAIL: the watchdog outlived its command" >&2
	failures=$((failures + 1))
fi

# Where it watches, a hang is reported and killed, with the process under
# it that would hold the step's output open: a killed `zig build` leaves
# its `maker` and the test binary behind.
started=$(mktemp)
report=$(mktemp)
# To a file, not `$( )`: the command substitution would wait for the
# process that outlives the kill, which is the one this checks for.
HANG_REPORT_OS=Darwin sh "$script" 1 sh -c "sh -c 'sleep 60 & echo \$! > $started; wait' & wait" >"$report" 2>&1
status=$?
out=$(cat "$report")
case $out in
*"::error::"*) ;;
*)
	echo "FAIL: a hang is not reported" >&2
	failures=$((failures + 1))
	;;
esac
check "a hang is killed" "137" "$status"
inner=$(cat "$started" 2>/dev/null || echo none)
# A moment for a killed process to be reaped and its pid to go.
sleep 1
if [ "$inner" = none ] || kill -0 "$inner" 2>/dev/null; then
	echo "FAIL: what the command started outlived it" >&2
	failures=$((failures + 1))
	kill -KILL "$inner" 2>/dev/null || true
fi
rm -f "$report" "$started"

if [ "$failures" -ne 0 ]; then
	exit 1
fi
echo "hang_report: all passed"
