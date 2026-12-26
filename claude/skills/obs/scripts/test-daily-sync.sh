#!/usr/bin/env bash
# daily-sync.sh 的測試；使用暫存 repo，不碰真正的 vault 與遠端。
set -eu
SYNC="$(cd "$(dirname "$0")" && pwd)/daily-sync.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export OBSIDIAN_VAULT="$T/vault" OBS_SYNC_STATE="$T/state" CLAUDE_CODE_ENTRYPOINT=cli PATH="$T/bin:$PATH"
unset OBS_DRIVE_NOTES
mkdir "$T/bin"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/notes"\n' "$T" | tee "$T/bin/osascript" > "$T/bin/herdr"; chmod +x "$T"/bin/*
git init -q --bare -b main "$T/remote"
git clone -q "$T/remote" "$T/vault" 2>/dev/null; cd "$T/vault"; git checkout -q -B main
echo a > a.md; git add .; git commit -qm init; git push -q -u origin main
git clone -q "$T/remote" "$T/other"
remote_commit() { (cd "$T/other" && git pull -q && printf '%s\n' "$2" > "$1" && git add . && git commit -qm other && git push -q); }
remote() { git -C "$T/remote" show "main:$1" 2>/dev/null; }
notes() { cat "$T/notes" 2>/dev/null || true; }
again() { rm -f "$OBS_SYNC_STATE/last" "$T/notes"; bash "$SYNC"; }
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; cat "$T/state/sync.log"; exit 1; fi; }

CLAUDE_CODE_ENTRYPOINT=sdk-cli bash "$SYNC"
check '無頭執行不觸發' '[ ! -d "$T/state" ]'

remote_commit b.md b; echo a2 > a.md; echo new > n.md
out=$(bash "$SYNC" 2>&1)
check '本機修改、新檔與遠端更新都同步' '[ "$(remote a.md)" = a2 ] && [ "$(remote n.md)" = new ] && [ "$(cat b.md)" = b ]'
check '成功時不輸出也不通知' '[ -z "$out" ] && [ -z "$(notes)" ]'

echo later > later.md; bash "$SYNC"
check '同一天不重複執行' '! remote later.md'
echo 2000-01-01 > "$T/state/last"; bash "$SYNC"
check '隔天會再執行' 'remote later.md >/dev/null'

remote_commit a.md theirs; echo mine > a.md; again
check '衝突時還原、保留本機內容並通知' '[ "$(cat a.md)" = mine ] && [ ! -d .git/rebase-merge ] && notes | grep -q 同一處 && [ ! -e "$T/state/last" ]'
git reset -q --hard origin/main

mv "$T/remote" "$T/gone"; echo off > off.md; again
check '連不上遠端時通知且不記為完成' 'notes | grep -q 連線 && [ ! -e "$T/state/last" ]'
mv "$T/gone" "$T/remote"; bash "$SYNC"
check '恢復連線後重試成功' '[ "$(remote off.md)" = off ]'

mkdir .git/rebase-merge; echo x > x.md; again
check '有未完成的 git 操作時不動作' 'notes | grep -q 未完成 && git status --short | grep -q x.md'
rmdir .git/rebase-merge

mkdir "$T/state/lock.d"; again
check '另一個同步進行中時略過' '! remote x.md'
rmdir "$T/state/lock.d"

mkdir "$T/drive"; echo n > "$T/drive/想法.md"; export OBS_DRIVE_NOTES="$T/drive"; again
check 'Drive 有新筆記時只通知，不搬檔' 'notes | grep -q "共 1 篇" && [ -e "$T/drive/想法.md" ]'
echo '全部通過'
