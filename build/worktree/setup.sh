#!/usr/bin/env bash
# Creates, from master, the branch <name>, its worktree <worktree_dir>/<name> and the database schema <name>,
# a copy of public (tables and data).
#   build/worktree/setup.sh <name>
# worktree_dir: set in the build.conf of the repository root.
# DRACMA_PORT: HTTP port of the worktree's application (default 5001; 5000 belongs to the main one).
set -euo pipefail

die() { echo "setup: $*" >&2; exit 1; }

[[ $# -eq 1 ]] || die "usage: $0 <name>"
name=$1
port=${DRACMA_PORT:-5001}

# No "/": the worktree is a single folder. Lowercase: PostgreSQL folds the unquoted names of search_path.
[[ $name =~ ^[a-z][a-z0-9_-]{0,62}$ ]] || die "invalid name '$name': use a-z, 0-9, '-' and '_', starting with a letter"
[[ $name != master && $name != public && $name != pg_* ]] || die "reserved name '$name'"
[[ $port =~ ^[0-9]+$ ]] || die "invalid DRACMA_PORT '$port'"

# The main checkout, even when called from inside a worktree
root=$(dirname "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --path-format=absolute --git-common-dir)")
# Only the general build.conf: the ones of the projects don't override it
dir=$(sed -n 's/^[[:space:]]*worktree_dir[[:space:]]*=[[:space:]]*\(.*[^[:space:]]\)[[:space:]]*$/\1/p' "$root/build.conf" | head -n 1)
[[ -n $dir ]] || die "'worktree_dir' not set in '$root/build.conf'"
[[ $dir == /* ]] || dir=$root/$dir
path=${dir%/}/$name

engine=$(command -v docker || command -v podman) || die "docker or podman not found"
pg() { "$engine" exec -i dracma-postgres "$@"; }
sql() { pg psql -U dracma -d "${2:-dracma}" -v ON_ERROR_STOP=1 -Atc "$1"; }
# Scratch database where the copy of public is renamed to the new schema
scratch=worktree_$name

# Everything is checked before anything is created
git -C "$root" show-ref --verify --quiet "refs/heads/$name" && die "branch '$name' already exists"
[[ ! -e $path ]] || die "'$path' already exists"
found=$(sql "select 1 from pg_namespace where nspname = '$name'") \
    || die "database unreachable (docker compose up -d postgres)"
[[ -z $found ]] || die "schema '$name' already exists"
[[ -z $(sql "select 1 from pg_database where datname = '$scratch'") ]] || die "database '$scratch' already exists"

undo() {
    echo "setup: failed, undoing" >&2
    sql "drop schema if exists \"$name\" cascade" > /dev/null || true
    pg dropdb -U dracma --if-exists "$scratch" || true
    git -C "$root" worktree remove --force "$path" || true
    git -C "$root" branch -D "$name" || true
}

git -C "$root" worktree add -b "$name" "$path" master
trap undo EXIT

# Untracked configuration of the worktree: same as the tracked one, with its schema
# (dracma.server.persistence.database.schema) and its HTTP port (dracma.server.http.port and dracma.client.api).
# The port of the database stays.
mkdir -p "$path/.excluded"
config=$path/.excluded/application.yaml
awk -v name="$name" -v port="$port" '
    /^[[:space:]]*[a-z_]+:[[:space:]]*(#.*)?$/ { section = $1 }
    section == "http:" && /^[[:space:]]*port:/ { sub(/port:.*/, "port: " port) }
    section == "database:" && /^[[:space:]]*schema:/ { sub(/schema:.*/, "schema: " name) }
    section == "client:" && /^[[:space:]]*api:/ { sub(/localhost:[0-9]+/, "localhost:" port) }
    { print }
' "$path/application.yaml" > "$config"
grep -Eq "^[[:space:]]*schema: $name$" "$config" || die "dracma.server.persistence.database.schema not found in application.yaml"
grep -Eq "^[[:space:]]*port: $port$" "$config" || die "dracma.server.http.port not found in application.yaml"

# Schema with the tables and data of public, migration history included: only the newer migrations run.
# Renaming in a scratch database fixes every reference (sequences, defaults, foreign keys) without editing the dump.
pg createdb -U dracma "$scratch"
sql "drop schema public" "$scratch" > /dev/null # the dump creates it
pg pg_dump -U dracma -d dracma -n public --no-owner --no-privileges \
    | pg psql -U dracma -d "$scratch" -q -v ON_ERROR_STOP=1 > /dev/null
sql "alter schema public rename to \"$name\"" "$scratch" > /dev/null
pg pg_dump -U dracma -d "$scratch" -n "$name" --no-owner --no-privileges \
    | pg psql -U dracma -d dracma -q -v ON_ERROR_STOP=1 > /dev/null
pg dropdb -U dracma "$scratch"
trap - EXIT

cat <<EOF
worktree: $path
branch:   $name
schema:   $name (copy of public)
run, from the worktree, with: DRACMA_CONFIG=.excluded/application.yaml zig build run  (server on port $port)
EOF
