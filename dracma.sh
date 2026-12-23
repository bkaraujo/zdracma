#!/usr/bin/env sh
# Compila, testa e roda o dracma: `./dracma.sh [--release] [server|client|standalone]`.
# --release: ReleaseSafe com LLVM, em zig-out/release (a interface desenha muito mais rápido; compilar leva mais de um
# minuto quando há mudança). Sem ela, debug em zig-out. Os testes rodam sempre em debug.
set -eu

clear

export PATH="$HOME/.local/share/zig/0.17.1:$PATH"

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
PREFIX="$ROOT_DIR/zig-out"
TEST_STAMP="$ROOT_DIR/.zig-cache/.last-test-ok"

RELEASE=
if [ "${1:-}" = --release ]; then
    RELEASE=1
    PREFIX="$ROOT_DIR/zig-out/release"
    shift
fi
BUILD_DIR="$PREFIX/bin"

cd "$ROOT_DIR"

# Roda o comando e imprime quanto tempo levou, mesmo quando falha (e então sai com o código dele).
timed() {
    label=$1
    shift
    start=$(date +%s%N)
    rc=0
    "$@" || rc=$?
    ms=$(( ($(date +%s%N) - start) / 1000000 ))
    printf '%s: %d.%03d s\n' "$label" $((ms / 1000)) $((ms % 1000))
    [ "$rc" -eq 0 ] || exit "$rc"
}

if [ -n "$RELEASE" ]; then
    printf '##########\nzig build (ReleaseSafe, LLVM)\n'
    timed 'tempo de build' zig build -Doptimize=ReleaseSafe -Dllvm=true --prefix "$PREFIX"
else
    printf '##########\nzig build\n'
    timed 'tempo de build' zig build
fi

mkdir -p "$ROOT_DIR/.zig-cache"

if [ ! -f "$TEST_STAMP" ] || [ -n "$(find "$ROOT_DIR" -path "$ROOT_DIR/.zig-cache" -prune -o -path "$ROOT_DIR/zig-out" -prune -o \( -name '*.zig' -o -name 'build.zig' -o -name 'build.zig.zon' \) -newer "$TEST_STAMP" -print -quit)" ]; then
    printf '##########\nzig build test\n'
    timed 'tempo de teste' zig build test -Dtest-shards="$(nproc --all)"
    touch "$TEST_STAMP"
else
    printf '##########\nzig build test (sem alterações de código, pulando)\n'
fi

cd "$BUILD_DIR"

printf '##########\nzig run\n'
: > dracma.log
tail -f dracma.log &
TAIL_PID=$!
trap 'kill "$TAIL_PID" 2>/dev/null || true' EXIT INT TERM

./dracma "$@"