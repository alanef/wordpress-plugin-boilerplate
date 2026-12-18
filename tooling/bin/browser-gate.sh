#!/usr/bin/env bash
# Managed by wordpress-plugin-boilerplate/tooling - do not edit in a plugin repo.
#
# Run a heavy browser job (Playwright/Chromium surface checks, smoke sweeps) politely on a
# shared host:
#   - one job at a time across every repo on the machine (flock on a shared lock file);
#   - waits while the 1-minute load average is above a threshold;
#   - runs at low CPU and I/O priority.
#
# Usage: bin/browser-gate.sh <command> [args...]
#   BROWSER_GATE_LOCK      lock file (default ~/.cache/browser-gate.lock)
#   BROWSER_GATE_MAX_LOAD  start only below this 1-minute load (default: number of CPUs)
#   BROWSER_GATE_WAIT      seconds to wait for the lock before giving up (default 3600)
# The job sees BROWSER_GATE_WORKERS (default 1, capped at 2); use it for Playwright workers
# and reuse one browser across pages rather than launching one per page.
set -euo pipefail

if [ $# -eq 0 ]; then
	echo "usage: $0 <command> [args...]" >&2
	exit 2
fi

lock="${BROWSER_GATE_LOCK:-$HOME/.cache/browser-gate.lock}"
mkdir -p "$(dirname "$lock")"
max_load="${BROWSER_GATE_MAX_LOAD:-$(nproc 2>/dev/null || echo 4)}"
wait_s="${BROWSER_GATE_WAIT:-3600}"
workers="${BROWSER_GATE_WORKERS:-1}"
[ "$workers" -gt 2 ] 2>/dev/null && workers=2
export BROWSER_GATE_WORKERS="$workers"

exec 9>"$lock"
if ! flock -n 9; then
	echo "browser-gate: another browser job holds $lock; waiting up to ${wait_s}s" >&2
	flock -w "$wait_s" 9 || { echo "browser-gate: gave up waiting for $lock" >&2; exit 75; }
fi

load_ok() {
	awk -v max="$max_load" '{ exit !($1 < max) }' /proc/loadavg 2>/dev/null
}
waited=0
while [ -r /proc/loadavg ] && ! load_ok; do
	if [ "$waited" -ge "$wait_s" ]; then
		echo "browser-gate: load stayed above $max_load for ${wait_s}s; giving up" >&2
		exit 75
	fi
	[ "$waited" -eq 0 ] && echo "browser-gate: load $(cut -d' ' -f1 /proc/loadavg) >= $max_load; waiting" >&2
	sleep 15
	waited=$((waited + 15))
done

prio=(nice -n 10)
command -v ionice >/dev/null 2>&1 && prio+=(ionice -c 3)
# The lock stays held (fd 9) for the life of the command.
"${prio[@]}" "$@"
