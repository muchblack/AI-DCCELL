#!/usr/bin/env bash
# record-metrics.py 與 wait-result.sh 事件記錄的測試（暫存 repo，不碰真實紀錄）
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export HERDR_METRICS_FILE="$tmp/out/metrics.jsonl"
fails=0
eq()  { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: want '$2' got '$3'"; fails=1; fi; }
has() { if grep -qF -- "$2" <<<"$3"; then echo "ok   $1"; else echo "FAIL $1: '$2' not in: $3"; fails=1; fi; }
M() { python3 "$here/record-metrics.py" "$@" 2>&1; }
field() { tail -1 "$HERDR_METRICS_FILE" | python3 -c "import json,sys; print(json.load(sys.stdin)['$1'])"; }

git init -q -b main "$tmp/p"; cd "$tmp/p" || exit 1
echo a > f; git add f; git commit -qm a; base=$(git rev-parse HEAD)
printf 'b\nc\n' > f; git commit -qam b; head=$(git rev-parse HEAD)
task=.herdr-dev/tasks/s; mkdir -p $task "$tmp/bin"
state() { echo "{\"slug\":\"s\",\"round\":$1,\"base_sha\":\"$base\",\"merge_commit\":\"$head\"}" > .herdr-dev/state.json; }
state 1

has "report without data" "還沒有紀錄" "$(M --report)"
has "no events → unknown, not zero" "中斷 無資料" "$(M s PASS)"
rm -f "$HERDR_METRICS_FILE"

# 真的跑 wait-result.sh，確認它自己會記
printf '#!/usr/bin/env bash\necho "{\\"result\\":{\\"agent\\":{\\"agent_status\\":\\"$(cat %s/st)\\"}}}"\n' "$tmp" > "$tmp/bin/herdr"; chmod +x "$tmp/bin/herdr"
W() { HERDR_BACKEND=tui PATH="$tmp/bin:$PATH" WAIT_RESULT_NAP=0 WAIT_RESULT_IDLE_CHECKS=2 WAIT_RESULT_MAX_SECONDS=5 bash "$here/wait-result.sh" p1 "$1" s-1; }
echo blocked > "$tmp/st"; eq "wait output unchanged" BLOCKED "$(W $task/report.md)"
echo done > "$tmp/st"; echo "dispatch_id: s-1" > $task/report.md; eq "wait result" RESULT_READY "$(W $task/report.md)"
eq "events logged" "WAIT BLOCKED WAIT RESULT_READY" "$(cut -f2 $task/events.tsv | paste -sd' ' -)"
echo "dispatch_id: s-1" > "$tmp/reply.md"; W "$tmp/reply.md" >/dev/null
eq "other skills' waits are not logged" no "$([ -e "$tmp/events.tsv" ] && echo yes || echo no)"

now=$(date +%s)
printf '%s\tWAIT\ts-1\n%s\tNEEDS_REVIEW\tTOKEN=abc123 npm ci --x\n%s\tNEEDS_REVIEW\tnpm ci\n%s\tBLOCKED\t\n%s\tRESULT_READY\t\n' \
  $((now-5400)) $((now-5000)) $((now-4000)) $((now-3000)) $((now-100)) > $task/events.tsv
out=$(M s ESCALATED)
has "summary line" "修正 1 輪｜中斷 3 次｜耗時 1 小時 30 分" "$out"
eq "changed lines" 3 "$(field changed_lines)"
eq "reasons grouped" "{'NEEDS_REVIEW: npm ci': 2, 'BLOCKED': 1}" "$(field interruption_reasons)"
eq "env values not stored" 0 "$(grep -c abc123 "$HERDR_METRICS_FILE")"
state 2; M s PASS --ticket T-1 >/dev/null
eq "later PASS replaces the row" "1 PASS" "$(wc -l < "$HERDR_METRICS_FILE" | tr -d ' ') $(field outcome)"
has "wrong slug refused" "不是 other" "$(M other PASS)"
rep=$(M --report); has "report totals" "共 1 張票" "$rep"; has "report reasons" "NEEDS_REVIEW: npm ci" "$rep"
line=$(cat "$HERDR_METRICS_FILE"); for i in $(seq 18); do sed "s/\"slug\": \"s\"/\"slug\": \"x$i\"/" <<<"$line"; done >> "$HERDR_METRICS_FILE"
case "$(M s PASS)" in *該看一次了*) echo "FAIL reminder too early"; fails=1 ;; *) echo "ok   no reminder at 19" ;; esac
rm $task/events.tsv; printf '%s\tWAIT\ts-9\n' "$now" > $task/events.tsv
has "reminder at 20" "已累積 20 張票" "$(M s PASS)"
echo '{broken' >> "$HERDR_METRICS_FILE"; before=$(cksum < "$HERDR_METRICS_FILE"); M s PASS >/dev/null
eq "corrupt file is left untouched" "$before" "$(cksum < "$HERDR_METRICS_FILE")"
[ $fails = 0 ] && echo "ALL PASS"; exit $fails
