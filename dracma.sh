#!/usr/bin/env sh
set -eu

clear

export PATH="$HOME/.local/share/zig/0.17.1:$PATH"

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT_DIR/zig-out/bin"
TEST_STAMP="$ROOT_DIR/.zig-cache/.last-test-ok"

cd "$ROOT_DIR"

printf '##########\nzig build\n'
zig build

mkdir -p "$ROOT_DIR/.zig-cache"

#if [ ! -f "$TEST_STAMP" ] || [ -n "$(find "$ROOT_DIR" -path "$ROOT_DIR/.zig-cache" -prune -o -path "$ROOT_DIR/zig-out" -prune -o \( -name '*.zig' -o -name 'build.zig' -o -name 'build.zig.zon' \) -newer "$TEST_STAMP" -print -quit)" ]; then
#    printf '##########\nzig build test\n'
#    zig build test
#    touch "$TEST_STAMP"
#else
#    printf '##########\nzig build test (sem alterações de código, pulando)\n'
#fi

cd "$BUILD_DIR"

printf '##########\nzig run\n'
: > dracma.log
tail -f dracma.log &
TAIL_PID=$!
trap 'kill "$TAIL_PID" 2>/dev/null || true' EXIT INT TERM

./dracma "$@"