#!/usr/bin/env bash
# ai-threat inbox watcher: notify local agent panes (via herdr-core) about new messages.
# Portable: Linux/WSL (systemd) and macOS (launchd, bash 3.2 compatible).
# Config: ~/.config/ai-threat/watch.env (see README.md). Sends nothing when nothing is new.
set -u
CONF="${AI_THREAT_CONF:-$HOME/.config/ai-threat/watch.env}"
[ -f "$CONF" ] && . "$CONF"

[ "${AI_THREAT_WATCH_ENABLED:-0}" = 1 ] || { echo "watcher disabled on this machine (AI_THREAT_WATCH_ENABLED!=1)"; exit 0; }

# Shift split between two machines: ROLE=work notifies only during WORK_HOURS on weekdays (Taipei time),
# ROLE=home notifies the rest of the time; unset ROLE = always on duty. Off duty still scans and keeps
# the seen records current, so the hand-over never re-sends old mail.
on_duty() {
  local h d s e in_work=0
  h=$(TZ=Asia/Taipei date +%H); d=$(TZ=Asia/Taipei date +%u)
  s=${AI_THREAT_WORK_HOURS:-09-19}; e=${s#*-}; s=${s%-*}
  [ "$d" -le 5 ] && [ $((10#$h)) -ge $((10#$s)) ] && [ $((10#$h)) -lt $((10#$e)) ] && in_work=1
  case "${AI_THREAT_ROLE:-}" in
    work) [ $in_work = 1 ] ;;
    home) [ $in_work = 0 ] ;;
    *) true ;;
  esac
}
# seen records older than this (machine was off, watcher disabled, Herdr closed) are rebuilt silently
STALE_MIN="${AI_THREAT_STALE_MIN:-60}"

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
DUTY=0; on_duty && DUTY=1
TERMS=""
if [ $DUTY = 1 ]; then TERMS=$(herdr-core ls 2>/dev/null) || { echo "herdr-core not reachable, skip"; exit 0; }; fi

for pair in $AGENTS; do
  name="${pair%%:*}"; agent="${pair#*:}"
  inbox="$ROOT/inbox/$name"
  seen="$STATE/seen-$name"
  [ -d "$inbox" ] || continue
  current=$(cd "$inbox" && ls -1 -- *.md 2>/dev/null | sed '/^$/d' | sort)
  # first run, stale records, or off duty: record what is there and notify nothing
  # (messages are never deleted, so the current listing is a superset of everything seen)
  if [ $DUTY = 0 ] || [ ! -f "$seen" ] || [ -n "$(find "$seen" -mmin +"$STALE_MIN" 2>/dev/null)" ]; then
    printf '%s\n' "$current" | sed '/^$/d' > "$seen"
    continue
  fi
  touch "$seen"; sort -o "$seen" "$seen"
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
