#!/usr/bin/env bash
# verify-branch.sh — mechanical pre-merge checks (Phase 3 step 1). Run from main's checkout, on main.
#   verify-branch.sh <slug> <base_sha> <dispatch_id>
# Reads .herdr-dev/tasks/<slug>/{report.md,owns.txt}. owns.txt: one git glob per line;
# a leading "?" marks may_touch_with_reason; blank lines and "#" comments are ignored.
# Prints PASS/FAIL/CHECK per item; exit 1 on any FAIL. CHECK needs main's judgement.
set -uo pipefail
[ $# -eq 3 ] || { echo "usage: verify-branch.sh <slug> <base_sha> <dispatch_id>" >&2; exit 2; }
slug=$1 base=$2 id=$3
root=$(git rev-parse --show-toplevel) || exit 2
cd "$root" || exit 2
branch="herdr/dev-$slug"
wt=".herdr-dev/worktrees/worker-$slug"
task=".herdr-dev/tasks/$slug"
rc=0
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; rc=1; }

for ref in "$base" "$branch"; do
  git rev-parse -q --verify "$ref^{commit}" >/dev/null || { echo "FAIL unknown ref: $ref"; exit 1; }
done
[ -s "$task/owns.txt" ] || { echo "FAIL missing $task/owns.txt"; exit 1; }

first=$(head -n1 "$task/report.md" 2>/dev/null | tr -d '\r')
if [ "$first" = "dispatch_id: $id" ]; then pass "dispatch_id"
else fail "dispatch_id: report starts with '${first:-<no report>}'"; fi

n=$(git rev-list --count "HEAD..$branch")
if [ "$n" -gt 0 ]; then pass "commits ahead: $n"; else fail "no commits ahead of main (uncommitted work?)"; fi

head=$(git rev-parse "$branch")
claimed=$(grep -m1 result_sha "$task/report.md" 2>/dev/null | grep -oE '[0-9a-f]{7,40}' | head -n1)
if [ -n "$claimed" ] && [ "${head#"$claimed"}" != "$head" ]; then pass "result_sha"
else fail "result_sha: report '${claimed:-none}', branch $head"; fi

if git merge-base --is-ancestor "$base" "$branch"; then pass "base_sha"
else fail "branch does not descend from $base"; fi

owns=() maybe=()
while IFS= read -r g || [ -n "$g" ]; do
  g=${g%$'\r'}
  case $g in ''|\#*) ;; \?*) maybe+=(":(exclude,top,glob)${g#\?}") ;; *) owns+=(":(exclude,top,glob)$g") ;; esac
done < "$task/owns.txt"
changed() { git -c core.quotePath=false diff --name-only --no-renames "$base..$branch" -- . "$@"; }
outside=$(changed ${owns[@]+"${owns[@]}"} ${maybe[@]+"${maybe[@]}"}) || { echo "FAIL boundary: bad pattern"; exit 1; }
beyond=$(changed ${owns[@]+"${owns[@]}"}) || { echo "FAIL boundary: bad pattern"; exit 1; }
if [ -n "$outside" ]; then fail "boundary, outside owns:"; printf '  %s\n' "$outside"
elif [ -n "$beyond" ]; then echo "CHECK boundary, needs a reason in the report:"; printf '  %s\n' "$beyond"
else pass "boundary"; fi

# Ways to go green without fixing the code: deleted/skipped tests, suppressed or reconfigured linters.
tests='(^|/)(tests?|__tests__|specs?)/|[._-](test|spec)\.[a-z]+$|Test\.php$|_test\.(go|py)$|(^|/)test_[^/]*\.py$'
configs='(^|/)(phpstan[^/]*\.(neon|php)(\.dist)?|phpunit\.xml(\.dist)?|pint\.json|psalm\.xml|\.golangci\.ya?ml|\.?ruff\.toml|biome\.jsonc?|\.(eslint|prettier|stylelint)(rc[^/]*|ignore)|(eslint|prettier|stylelint)\.config\.[^/]+)$'
skips='markTest(Skipped|Incomplete)|->skip\(|(it|test|describe)\.(skip|only|todo)|(^|[^a-zA-Z])x(it|describe)\(|t\.Skip|pytest\.(mark\.)?(skip|xfail)|unittest\.skip'
mutes='(eslint|stylelint)-disable|@phpstan-ignore|@psalm-suppress|@ts-(ignore|nocheck|expect-error)|phpcs:(ignore|disable)|//nolint|# noqa|# type: ignore'
gdiff() { git -c core.quotePath=false diff --no-ext-diff --no-color -M "$@" "$base..$branch" -- . ':(exclude,top)*.md'; }
weak=$(
  gdiff --name-only --diff-filter=D | grep -E "$tests" | sed 's/^/deleted test: /'
  gdiff --name-only | grep -E "$configs" | sed 's/^/config changed: /'
  gdiff -U0 --src-prefix=a/ --dst-prefix=b/ | T=$tests S=$skips M=$mutes awk '
    /^\+\+\+ / { f = substr($0, 7); t = f ~ ENVIRON["T"]; next }
    /^\+/ { l = substr($0, 2); if (l ~ ENVIRON["M"] || (t && l ~ ENVIRON["S"])) print f ": " l }'
)
if [ -n "$weak" ]; then echo "CHECK weakened checks, needs a reason in the report:"; printf '%s\n' "$weak" | cut -c1-200 | sed 's/^/  /'
else pass "no weakened checks"; fi

if ! dirty=$(git -C "$wt" status --porcelain 2>&1); then fail "worktree: $dirty"
elif [ -n "$dirty" ]; then fail "worktree not clean:"; printf '%s\n' "$dirty"
else pass "clean worktree"; fi
exit $rc
