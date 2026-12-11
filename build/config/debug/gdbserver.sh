#!/usr/bin/env bash
# Builds DRACMA and leaves it stopped under gdbserver, waiting for CLion to connect.
#
# Usage: config/debug/gdbserver.sh [dracma arguments...]
# Environment: DEBUG_PORT (default 1234), DRACMA_CONFIG (read by the application),
#              ZIG (default: newest in ~/.local/share/zig, else the one on PATH).
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
port=${DEBUG_PORT:-1234}
binary=$root/zig-out/bin/dracma
log=$root/zig-out/gdbserver.log
pidfile=$root/zig-out/gdbserver.pid

fail() {
    echo "gdbserver.sh: $*" >&2
    exit 1
}

listening() {
    [[ -n $(ss -Hltn "sport = :$port") ]]
}

# The zig on PATH may be older than the toolchain the IDE uses.
zig=${ZIG:-$(printf '%s\n' "$HOME"/.local/share/zig/*/zig | sort -V | tail -n 1)}
[[ -x $zig ]] || zig=zig

command -v gdbserver >/dev/null || fail "gdbserver not found (sudo apt install gdbserver)"

cd "$root"

# Stop what a previous run of this script left, and only that: stopping the debugger in CLion detaches and leaves the
# application running. setsid made the saved pid the session of both gdbserver and the application.
if [[ -f $pidfile ]]; then
    previous=$(<"$pidfile")
    pkill -s "$previous" -x 'gdbserver|dracma' || true
    for _ in {1..50}; do
        pgrep -s "$previous" -x 'gdbserver|dracma' >/dev/null || break
        sleep 0.1
    done
    rm -f "$pidfile"
fi

listening && fail "port $port is already in use"

# The default backend leaves functions without line information, so the debugger cannot step into them.
"$zig" build -Dllvm=true

setsid nohup gdbserver --once "localhost:$port" "$binary" "$@" >"$log" 2>&1 </dev/null &
echo $! >"$pidfile"

for _ in {1..50}; do
    if listening; then
        echo "gdbserver listening on localhost:$port (log: $log)"
        exit 0
    fi
    sleep 0.1
done

cat "$log" >&2
fail "gdbserver did not start"
