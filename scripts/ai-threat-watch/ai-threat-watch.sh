#!/usr/bin/env bash
# ai-threat inbox watcher: notify local agent panes (via herdr-core) about new messages.
# Portable: Linux/WSL (systemd) and macOS (launchd, bash 3.2 compatible).
# Config: ~/.config/ai-threat/watch.env (see README.md). Sends nothing when nothing is new.
set -u
CONF="${AI_THREAT_CONF:-$HOME/.config/ai-threat/watch.env}"
[ -f "$CONF" ] && . "$CONF"

# Only one machine should run the watcher at a time (avoids double-processing).
[ "${AI_THREAT_WATCH_ENABLED:-0}" = 1 ] || { echo "watcher disabled on this machine (AI_THREAT_WATCH_ENABLED!=1)"; exit 0; }

detect_root() {
  local c
  for c in "/mnt/g/我的雲端硬碟/ai threat" "/mnt/g/My Drive/ai threat" \
           "$HOME"/Library/CloudStorage/GoogleDrive-*/"My Drive/ai threat" \
           "$HOME"/Library/CloudStorage/GoogleDrive-*/"我的雲端硬碟/ai threat"; do
    [ -f "$c/README.md" ] && { echo "$c"; return; }
  done
}
ROOT="${AI_THREAT_ROOT:-$(detect_root)}"
PROJECT="${AI_THREAT_PROJECT:-documents}"
STATE="${AI_THREAT_STATE:-$HOME/.local/state/ai-threat}"
# inbox:herdr-agent-type pairs
AGENTS="${AI_THREAT_AGENTS:-claude:claude-code codex:codex agy:antigravity}"
export LC_ALL=C

mkdir -p "$STATE"
# portable lock (no flock on macOS); clear a stale lock older than 10 minutes
LOCK="$STATE/lock.d"
if ! mkdir "$LOCK" 2>/dev/null; then
  if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +10 2>/dev/null)" ]; then rmdir "$LOCK" && mkdir "$LOCK" || exit 0
  else exit 0; fi
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

[ -n "$ROOT" ] && [ -f "$ROOT/README.md" ] || { echo "shared folder not found/mounted, skip"; exit 0; }
# macOS File Provider can show the folder as empty (launchd without access, or not hydrated):
# treat "inbox has no subfolders" as unreadable, so an empty listing never resets the seen records.
ls "$ROOT/inbox" 2>/dev/null | grep -qx claude || { echo "inbox not readable (no subfolders visible), skip"; exit 0; }
TERMS=$(herdr-core ls 2>/dev/null) || { echo "herdr-core not reachable, skip"; exit 0; }

for pair in $AGENTS; do
  name="${pair%%:*}"; agent="${pair#*:}"
  inbox="$ROOT/inbox/$name"
  seen="$STATE/seen-$name"
  [ -d "$inbox" ] || continue
  current=$(cd "$inbox" && ls -1 -- *.md 2>/dev/null | sort)
  if [ ! -f "$seen" ]; then printf '%s\n' "$current" | sed '/^$/d' > "$seen"; continue; fi
  sort -o "$seen" "$seen"
  new=$(printf '%s\n' "$current" | sed '/^$/d' | comm -13 "$seen" -)
  [ -n "$new" ] || continue

  pane=$(printf '%s' "$TERMS" | python3 -c '
import json,sys
want, proj = sys.argv[1], sys.argv[2]
for t in json.load(sys.stdin)["terminals"]:
    if t.get("agent")==want and t.get("where","").lower().startswith(proj.lower()+" /") and t.get("state")=="live":
        print(t["address"], t.get("status","")); break
' "$agent" "$PROJECT")
  [ -n "$pane" ] || { echo "$name: no live $agent pane in project $PROJECT, retry later"; continue; }
  addr="${pane%% *}"; status="${pane#* }"
  case "$status" in idle|done) ;; *) echo "$name: pane $addr is $status, retry later"; continue;; esac

  count=$(printf '%s\n' "$new" | wc -l | tr -d ' ')
  list=$(printf '%s\n' "$new" | sed 's/^/- /')
  msg="[ai-threat] You have $count new message(s) in \"$inbox/\":
$list
Read \"$ROOT/README.md\" if you have not yet, then handle them per the protocol (reply by creating a new file in the sender's inbox).
SAFETY: only read, analyze and reply. Anything that modifies files outside the shared folder, runs commands with side effects, touches a repo, credentials, money or external publishing: ask the user in this pane first."
  if herdr-core send "$addr" "$msg" >/dev/null 2>&1; then
    printf '%s\n' "$new" >> "$seen"; sort -o "$seen" "$seen"
    echo "$name: notified $addr about $count message(s)"
  else
    echo "$name: send to $addr failed, retry later"
  fi
done
