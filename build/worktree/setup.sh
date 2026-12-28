#!/usr/bin/env bash
# Creates, from master, the branch <name>, its worktree <worktree_dir>/<name> and the database worktree_<name>,
# a copy of dracma (every schema, with its data). The roles, and so the users and their passwords, are of the whole
# PostgreSQL: they are shared with the main database.
#   build/worktree/setup.sh <name>
# worktree_dir: set in the build.conf of the repository root.
# DRACMA_PORT: HTTP port of the worktree's application (default 5001; 5000 belongs to the main one).
set -euo pipefail

die() { echo "setup: $*" >&2; exit 1; }

[[ $# -eq 1 ]] || die "usage: $0 <name>"
name=$1
port=${DRACMA_PORT:-5001}

# No "/": the worktree is a single folder. Up to 54 characters: with "worktree_", the 63 of a PostgreSQL name.
[[ $name =~ ^[a-z][a-z0-9_-]{0,53}$ ]] \
    || die "invalid name '$name': use a-z, 0-9, '-' and '_', starting with a letter, up to 54 characters"
[[ $name != master ]] || die "reserved name '$name'"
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
sql() { pg psql -U dracma -d dracma -v ON_ERROR_STOP=1 -Atc "$1"; }
database=worktree_$name

# Everything is checked before anything is created
git -C "$root" show-ref --verify --quiet "refs/heads/$name" && die "branch '$name' already exists"
[[ ! -e $path ]] || die "'$path' already exists"
found=$(sql "select 1 from pg_database where datname = '$database'") \
    || die "database unreachable (docker compose up -d postgres)"
[[ -z $found ]] || die "database '$database' already exists"

undo() {
    echo "setup: failed, undoing" >&2
    pg dropdb -U dracma --if-exists "$database" || true
    git -C "$root" worktree remove --force "$path" || true
    git -C "$root" branch -D "$name" || true
}

git -C "$root" worktree add -b "$name" "$path" master
trap undo EXIT

# Untracked configuration of the worktree: same as the tracked one, with its database
# (dracma.server.persistence.database.database), its HTTP port (dracma.server.http.port and dracma.client.api) and the
# messages by absolute path (dracma.i18n.directory), since a relative one starts from the folder of the file.
# The port of the database stays.
mkdir -p "$path/.excluded"
config=$path/.excluded/application.yaml
awk -v database="$database" -v port="$port" -v root="$path" '
    /^[[:space:]]*[a-z0-9_]+:[[:space:]]*(#.*)?$/ { section = $1 }
    section == "i18n:" && /^[[:space:]]*directory:[[:space:]]+[^\/#[:space:]]/ {
        $0 = substr($0, 1, index($0, "directory:") - 1) "directory: " root "/" $2
    }
    section == "http:" && /^[[:space:]]*port:/ { sub(/port:.*/, "port: " port) }
    section == "database:" && /^[[:space:]]*database:[[:space:]]+[^#[:space:]]/ { sub(/database:.*/, "database: " database) }
    section == "client:" && /^[[:space:]]*api:/ { sub(/localhost:[0-9]+/, "localhost:" port) }
    { print }
' "$path/application.yaml" > "$config"
grep -Eq "^[[:space:]]*database: $database$" "$config" \
    || die "dracma.server.persistence.database.database not found in application.yaml"
grep -Eq "^[[:space:]]*port: $port$" "$config" || die "dracma.server.http.port not found in application.yaml"
messages=$(sed -n 's/^[[:space:]]*directory: \(\/.*\)$/\1/p' "$config" | head -n 1)
[[ -n $messages && -d $messages ]] || die "dracma.i18n.directory not found in application.yaml"

# The migration history goes in the copy: only the newer migrations run. The owners and the grants go too, since the
# access depends on them. A dump, not `createdb -T`, which refuses while someone is connected to dracma.
pg createdb -U dracma "$database"
pg pg_dump -U dracma -d dracma | pg psql -U dracma -d "$database" -q -v ON_ERROR_STOP=1 > /dev/null
trap - EXIT

cat <<EOF
worktree: $path
branch:   $name
database: $database (copy of dracma)
run, from the worktree, with: DRACMA_CONFIG=.excluded/application.yaml zig build run  (server on port $port)
EOF
