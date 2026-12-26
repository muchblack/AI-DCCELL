#!/usr/bin/env bash
# SessionStart hook：每天第一次啟動 Claude 時，在背景同步 Obsidian vault 的 git。
# 不讀 stdin、不輸出到對話；結果寫進記錄檔，需要處理時才發系統通知。
# 只做 git。Drive 筆記要經 AI 編譯歸檔，這裡只提醒使用者執行 /obs sync。
# 成功才記為今天已同步；失敗時下次啟動會重試。測試：test-daily-sync.sh
set -u
[ "${CLAUDE_CODE_ENTRYPOINT:-cli}" = cli ] || exit 0   # claude -p 等無頭執行不觸發

STATE="${OBS_SYNC_STATE:-$HOME/.local/share/obs-sync}"
TODAY=$(date +%Y-%m-%d)
[ "$(cat "$STATE/last" 2>/dev/null)" = "$TODAY" ] && exit 0
mkdir -p "$STATE"

# macOS 沒有 flock；超過 10 分鐘的鎖視為殘留
LOCK="$STATE/lock.d"
[ -n "$(find "$LOCK" -maxdepth 0 -mmin +10 2>/dev/null)" ] && rmdir "$LOCK"
mkdir "$LOCK" 2>/dev/null || exit 0
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$STATE/sync.log"; }
notify() {
  log "${1}：${2}"
  if [ "$(uname -s)" = Darwin ]; then
    osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' -e 'end run' "$1" "$2"
  else
    herdr notification show "$1" --body "$2"
  fi >/dev/null 2>&1
}
fail() { notify 'Obsidian 同步失敗' "$1"; exit 0; }

VAULT="${OBSIDIAN_VAULT:-$(sed -n 's/^export OBSIDIAN_VAULT=//p' "$HOME/.zshrc" 2>/dev/null | tr -d "\"'")}"
[ -n "$VAULT" ] && [ -d "$VAULT/.git" ] || { log "略過：找不到 git 管理的 vault（${VAULT}）"; exit 0; }
export GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=10'
g() { git -C "$VAULT" "$@" >> "$STATE/sync.log" 2>&1; }

for busy in rebase-merge rebase-apply MERGE_HEAD CHERRY_PICK_HEAD; do
  [ -e "$VAULT/.git/$busy" ] && fail "vault 有未完成的 git 操作（${busy}），請先處理"
done
g rev-parse '@{upstream}' || fail '目前分支沒有設定遠端，未同步'

# 先 commit 再 pull：工作區有改動時 rebase 會拒絕執行
g add -A || fail 'git add 失敗，詳見 sync.log'
if ! g diff --cached --quiet; then
  g commit -q -m "vault: auto sync $(date '+%Y-%m-%d %H:%M')" || fail 'git commit 失敗，詳見 sync.log'
fi

pushed=0
for _ in 1 2; do   # 遠端常有自動 commit，推送被搶先時再試一次
  if ! g pull -q --rebase; then
    [ -d "$VAULT/.git/rebase-merge" ] || [ -d "$VAULT/.git/rebase-apply" ] || fail '無法從遠端更新，可能是連線問題，下次啟動會重試'
    g rebase --abort
    fail '本機與遠端改到同一處，已還原，請手動執行 /obs sync'
  fi
  g push -q && { pushed=1; break; }
done
[ $pushed = 1 ] || fail '推送失敗，本機內容已 commit，下次啟動會重試'
echo "$TODAY" > "$STATE/last"
log "完成：$(git -C "$VAULT" log -1 --format='%h %s')"

if [ -d "${OBS_DRIVE_NOTES:-}" ]; then
  count=$(find "$OBS_DRIVE_NOTES" -maxdepth 1 -type f \( -name '*.md' -o -name '*.txt' \) ! -name '.*' | wc -l | tr -d ' ')
  [ "$count" = 0 ] || notify 'Drive 有新筆記' "共 $count 篇，執行 /obs sync 匯入並整理"
fi
exit 0
