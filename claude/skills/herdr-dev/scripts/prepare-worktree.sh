#!/usr/bin/env bash
# prepare-worktree.sh — create/reuse a herdr-dev pane worktree (run by main, from the project root)
#   prepare-worktree.sh worker   <slug> <base_sha>    branch herdr/dev-<slug>, reused across fix rounds
#   prepare-worktree.sh reviewer <slug> <merge_sha>   detached, re-created every review round
# Prints the absolute worktree path. Also copies gitignored vendor/, public/build/ and .env.
set -euo pipefail

die() { echo "prepare-worktree: $*" >&2; exit 1; }
[ $# -eq 3 ] || die "usage: worker|reviewer <slug> <sha>"
role=$1 slug=$2 sha=$3
root=$(git rev-parse --show-toplevel)
cd "$root"
git check-ignore -q .herdr-dev/x || die ".herdr-dev/ is not gitignored"
git rev-parse -q --verify "$sha^{commit}" >/dev/null || die "unknown commit: $sha"

wt="$root/.herdr-dev/worktrees/$role-$slug"
branch="herdr/dev-$slug"
registered() { git worktree list --porcelain | grep -qxF "worktree $wt"; }
mkdir -p ".herdr-dev/tasks/$slug"

if [ -e "$wt" ] && ! registered; then
  die "$wt exists but git does not know it; inspect it, do not re-add blindly"
fi

case $role in
  worker)
    if [ ! -e "$wt" ]; then
      if git show-ref -q --verify "refs/heads/$branch"; then
        git worktree add -q "$wt" "$branch" >&2
      else
        git worktree add -q "$wt" -b "$branch" "$sha" >&2
      fi
    fi ;;
  reviewer)
    if [ -e "$wt" ]; then
      # no --force: a dirty reviewer tree stops here for main to look at
      git worktree remove "$wt" >&2 || die "reviewer worktree is not clean: $wt"
    fi
    git worktree add -q --detach "$wt" "$sha" >&2 ;;
  *) die "role must be worker or reviewer" ;;
esac

# Real copies, never symlinks: a vendor symlink makes Composer autoload main's classes.
for p in vendor public/build .env; do
  if [ -e "$p" ] && [ ! -e "$wt/$p" ] && git check-ignore -q "$p"; then
    mkdir -p "$(dirname "$wt/$p")"
    if [ "$(uname)" = Darwin ]; then cp -Rc "$p" "$wt/$p"; else cp -a --reflink=auto "$p" "$wt/$p"; fi
  fi
done
echo "$wt"
