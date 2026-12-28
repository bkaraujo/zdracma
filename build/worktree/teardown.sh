#!/usr/bin/env bash
# Removes the worktree <worktree_dir>/<name>, the database worktree_<name>, the roles of the users that only it has and
# the branch <name>, only when the work is already in master: branch merged (by squash too) and nothing left uncommitted.
#   build/worktree/teardown.sh <name>
# worktree_dir: set in the build.conf of the repository root.
set -euo pipefail

die() { echo "teardown: $*" >&2; exit 1; }

[[ $# -eq 1 ]] || die "usage: $0 <name>"
name=$1

[[ $name =~ ^[a-z][a-z0-9_-]{0,53}$ ]] || die "invalid name '$name'"
[[ $name != master ]] || die "reserved name '$name'"

root=$(dirname "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --path-format=absolute --git-common-dir)")
# Only the general build.conf: the ones of the projects don't override it
dir=$(sed -n 's/^[[:space:]]*worktree_dir[[:space:]]*=[[:space:]]*\(.*[^[:space:]]\)[[:space:]]*$/\1/p' "$root/build.conf" | head -n 1)
[[ -n $dir ]] || die "'worktree_dir' not set in '$root/build.conf'"
[[ $dir == /* ]] || dir=$root/$dir
path=${dir%/}/$name

engine=$(command -v docker || command -v podman) || die "docker or podman not found"
sql_in() { "$engine" exec dracma-postgres psql -U dracma -d "$1" -v ON_ERROR_STOP=1 -Atc "$2"; }
sql() { sql_in dracma "$1"; }
# The CPFs of the users of a database, one per line; nothing when it is not a database of dracma
users_of() {
    local table
    table=$(sql_in "$1" "select to_regclass('app.app_user')") || return 1
    [[ -z $table ]] || sql_in "$1" "select txt_cpf from app.app_user"
}

# Whether master has the work of the branch: its commits or, after a squash, what they change
merged() {
    local branch=refs/heads/$1 master=refs/heads/master base tree squash
    if git -C "$root" merge-base --is-ancestor "$branch" "$master"; then return 0; fi
    # Merging it would change nothing in master. A conflict is not an answer: master may have changed the same lines since
    if tree=$(git -C "$root" merge-tree --write-tree "$master" "$branch" 2> /dev/null) \
        && [[ $tree == "$(git -C "$root" rev-parse "$master^{tree}")" ]]; then return 0; fi
    # A commit of master makes the same change as the whole branch in one commit (left loose: no branch gets it)
    base=$(git -C "$root" merge-base "$master" "$branch") || return 1
    squash=$(git -C "$root" commit-tree "$branch^{tree}" -p "$base" -m "squash of $1") || return 1
    [[ $(git -C "$root" cherry "$master" "$squash") == "- $squash" ]]
}

# Everything is checked before anything is removed
git -C "$root" show-ref --verify --quiet "refs/heads/$name" || die "branch '$name' does not exist"
merged "$name" || die "branch '$name' is not merged into master (is the local master up to date?)"
if [[ -d $path ]]; then
    [[ $(git -C "$path" rev-parse --show-toplevel) -ef $path ]] || die "'$path' is not a worktree"
    [[ $(git -C "$path" branch --show-current) == "$name" ]] || die "'$path' is not on branch '$name'"
    changes=$(git -C "$path" status --porcelain)
    [[ -z $changes ]] || die "uncommitted changes in '$path':"$'\n'"$changes"
    [[ $(pwd -P)/ != "$(cd "$path" && pwd -P)"/* ]] || die "leave the worktree before removing it"
fi
sql "select 1" > /dev/null || die "database unreachable (docker compose up -d postgres)"

# The roles belong to the whole PostgreSQL and outlive the database: the ones to drop are of users no other database has
database=worktree_$name
orphans=()
databases=$(sql "select datname from pg_database where datallowconn and not datistemplate") || die "databases not listed"
if grep -Fxq -- "$database" <<< "$databases"; then
    mine=$(users_of "$database") || die "users of '$database' not read"
    kept=
    while IFS= read -r other; do
        [[ $other != "$database" ]] || continue
        found=$(users_of "$other" < /dev/null) || die "users of '$other' not read"
        kept+=$found$'\n'
    done <<< "$databases"
    while IFS= read -r cpf; do
        [[ $cpf =~ ^[0-9]{11}$ ]] || continue
        grep -Fxq -- "$cpf" <<< "$kept" || orphans+=("$cpf")
    done <<< "$mine"
fi

if [[ -d $path ]]; then git -C "$root" worktree remove "$path"; fi
git -C "$root" worktree prune
# Fails, keeping the database, when the branch is checked out somewhere else
[[ -z $(git -C "$root" for-each-ref --format='%(worktreepath)' "refs/heads/$name") ]] \
    || die "branch '$name' is checked out in another worktree"
# Before the database, which says whose they are: a run that fails here can be repeated
for cpf in "${orphans[@]}"; do sql "drop role if exists \"$cpf\"" > /dev/null; done
sql "drop database if exists \"$database\"" > /dev/null
# -D: the merge into master was verified above; -d would compare with the current HEAD
git -C "$root" branch -D "$name"

echo "removed worktree, database, ${#orphans[@]} user(s) only of it and branch '$name'"
