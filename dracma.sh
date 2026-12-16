#!/usr/bin/env sh
set -eu

clear

export PATH="$HOME/.local/share/zig/0.17.1:$PATH"

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT_DIR/zig-out/bin"

cd "$ROOT_DIR"

printf '##########\nzig build\n'
zig build

cd "$BUILD_DIR"

printf '##########\nzig run\n'
: > dracma.log
tail -f dracma.log &
TAIL_PID=$!
trap 'kill "$TAIL_PID" 2>/dev/null || true' EXIT INT TERM

./dracma "$@"