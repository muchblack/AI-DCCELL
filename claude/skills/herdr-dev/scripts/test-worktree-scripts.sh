#!/usr/bin/env bash
# Tests for prepare-worktree.sh and verify-branch.sh, in a throwaway repo.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0
ok()   { if "${@:2}" >/dev/null 2>&1; then echo "ok   $1"; else echo "FAIL $1"; fails=1; fi; }
no()   { if "${@:2}" >/dev/null 2>&1; then echo "FAIL $1"; fails=1; else echo "ok   $1"; fi; }
says() { out=$("${@:3}" 2>&1); if grep -qF -- "$2" <<<"$out"; then echo "ok   $1"; else echo "FAIL $1: $out"; fails=1; fi; }

git init -q -b main "$tmp/p"; cd "$tmp/p" || exit 1
printf 'vendor/\n.env\npublic/build/\n' > .gitignore
mkdir -p app/Sub vendor public/build; mkdir -p tests; echo a > app/A.php; printf 'one\ntwo\nthree\nfour\n' > tests/OldTest.php; echo t > tests/MoveTest.php; echo '{}' > pint.json; echo v > vendor/v; echo k > .env; echo m > public/build/m
git add . && git commit -qm init; base=$(git rev-parse HEAD)
P="bash $here/prepare-worktree.sh"; V="bash $here/verify-branch.sh s $base s-1"

no "refuses when .herdr-dev is not ignored" $P worker s "$base"
echo .herdr-dev/ >> .git/info/exclude
ok "creates worker" $P worker s "$base"
wt=.herdr-dev/worktrees/worker-s; task=.herdr-dev/tasks/s
ok "copies vendor" test -f $wt/vendor/v
no "vendor is not a symlink" test -L $wt/vendor
ok "copies .env" test -f $wt/.env
ok "copies public/build" test -f $wt/public/build/m
ok "reuses worker" $P worker s "$base"

printf 'app/*.php\n?routes/**\n' > $task/owns.txt
says "no report" "FAIL dispatch_id" $V
printf 'dispatch_id: s-1\nresult_sha: %s\n' "$base" > $task/report.md
says "no commits" "FAIL no commits ahead" $V
commit() { git -C $wt add -A && git -C $wt commit -qm x; printf 'dispatch_id: s-1\n- **result_sha**: `%s`\n' "$(git -C $wt rev-parse HEAD)" > $task/report.md; }
echo b >> $wt/app/A.php
says "dirty worktree" "FAIL worktree not clean" $V
commit; ok "all pass" $V
mkdir -p $wt/routes; echo r > $wt/routes/r; commit
says "may_touch asks for a reason" "CHECK boundary" $V
ok "may_touch is not a failure" $V
mkdir -p $wt/app/Sub; echo z > $wt/app/Sub/Z.php; commit
says "single * does not cross directories" "app/Sub/Z.php" $V
no "outside owns fails" $V
git -C $wt rm -q app/Sub/Z.php; git -C $wt mv .gitignore app/G.php; commit
says "rename out of an unowned path is caught" ".gitignore" $V
sed -i.bak 's/s-1/s-0/' $task/report.md; says "stale dispatch_id" "FAIL dispatch_id" $V

# weakened checks: reported as CHECK, never as FAIL
git worktree add -q -b herdr/dev-w .herdr-dev/worktrees/worker-w "$base"
wt=.herdr-dev/worktrees/worker-w; task=.herdr-dev/tasks/w; mkdir -p $task; echo '**' > $task/owns.txt
W="bash $here/verify-branch.sh w $base s-1"
echo '$q->skip(10); // Eloquent, not a skipped test' >> $wt/app/A.php; echo 'eslint-disable' > $wt/notes.md
git -C $wt mv tests/MoveTest.php tests/MovedTest.php; commit
says "clean change, renamed test, query skip()" "PASS no weakened checks" $W
git -C $wt rm -q tests/OldTest.php; commit
says "deleted test" "deleted test: tests/OldTest.php" $W
echo '$this->markTestSkipped();' > $wt/tests/NewTest.php; commit
says "skipped test" "tests/NewTest.php: \$this->markTestSkipped();" $W
echo '// @phpstan-ignore-next-line' >> $wt/app/A.php; commit
says "lint suppression" "app/A.php: // @phpstan-ignore-next-line" $W
echo '{"preset":"empty"}' > $wt/pint.json; commit
says "lint config" "config changed: pint.json" $W
ok "weakened checks are not a failure" $W

git merge -q --no-ff herdr/dev-s -m m
ok "creates reviewer" $P reviewer s HEAD
ok "re-creates reviewer" $P reviewer s HEAD
echo junk > .herdr-dev/worktrees/reviewer-s/junk
no "dirty reviewer stops" $P reviewer s HEAD
mkdir -p .herdr-dev/worktrees/worker-x; no "unregistered dir stops" $P worker x "$base"
[ $fails = 0 ] && echo "ALL PASS"; exit $fails
