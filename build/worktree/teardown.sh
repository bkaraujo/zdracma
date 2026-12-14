#!/usr/bin/env bash
# Removes the worktree <worktree_dir>/<name>, the database schema <name> and the branch <name>,
# only when the work is already in master: branch merged and nothing left uncommitted.
#   build/worktree/teardown.sh <name>
# worktree_dir: set in the build.conf of the repository root.
set -euo pipefail

die() { echo "teardown: $*" >&2; exit 1; }

[[ $# -eq 1 ]] || die "usage: $0 <name>"
name=$1

[[ $name =~ ^[a-z][a-z0-9_-]{0,62}$ ]] || die "invalid name '$name'"
[[ $name != master && $name != public && $name != pg_* ]] || die "reserved name '$name'"

root=$(dirname "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --path-format=absolute --git-common-dir)")
# Only the general build.conf: the ones of the projects don't override it
dir=$(sed -n 's/^[[:space:]]*worktree_dir[[:space:]]*=[[:space:]]*\(.*[^[:space:]]\)[[:space:]]*$/\1/p' "$root/build.conf" | head -n 1)
[[ -n $dir ]] || die "'worktree_dir' not set in '$root/build.conf'"
[[ $dir == /* ]] || dir=$root/$dir
path=${dir%/}/$name

engine=$(command -v docker || command -v podman) || die "docker or podman not found"
sql() { "$engine" exec dracma-postgres psql -U dracma -d dracma -v ON_ERROR_STOP=1 -Atc "$1"; }

# Everything is checked before anything is removed
git -C "$root" show-ref --verify --quiet "refs/heads/$name" || die "branch '$name' does not exist"
git -C "$root" merge-base --is-ancestor "refs/heads/$name" refs/heads/master \
    || die "branch '$name' is not merged into master"
if [[ -d $path ]]; then
    [[ $(git -C "$path" rev-parse --show-toplevel) -ef $path ]] || die "'$path' is not a worktree"
    [[ $(git -C "$path" branch --show-current) == "$name" ]] || die "'$path' is not on branch '$name'"
    changes=$(git -C "$path" status --porcelain)
    [[ -z $changes ]] || die "uncommitted changes in '$path':"$'\n'"$changes"
    [[ $(pwd -P)/ != "$(cd "$path" && pwd -P)"/* ]] || die "leave the worktree before removing it"
fi
sql "select 1" > /dev/null || die "database unreachable (docker compose up -d postgres)"

if [[ -d $path ]]; then git -C "$root" worktree remove "$path"; fi
git -C "$root" worktree prune
# Fails, keeping the schema, when the branch is checked out somewhere else
[[ -z $(git -C "$root" for-each-ref --format='%(worktreepath)' "refs/heads/$name") ]] \
    || die "branch '$name' is checked out in another worktree"
sql "drop schema if exists \"$name\" cascade" > /dev/null
# -D: the merge into master was verified above; -d would compare with the current HEAD
git -C "$root" branch -D "$name"

echo "removed worktree, schema and branch '$name'"
