#!/usr/bin/env bash
# Self-check for ai-threat-watch.sh: duty schedule (ROLE work/home), off-duty silence, stale rebuild.
# Fakes herdr-core and date; touches nothing outside a temp dir. Usage: bash test.sh
set -u
S=$(mktemp -d); trap 'rm -rf "$S"' EXIT
W="$(cd "$(dirname "$0")" && pwd)/ai-threat-watch.sh"
mkdir -p "$S/bin" "$S/root/inbox/claude" "$S/root/inbox/codex" "$S/state"; touch "$S/root/README.md"
cat > "$S/bin/herdr-core" <<'X'
#!/bin/bash
case "$1" in
 ls) echo '{"terminals":[{"address":"t9","agent":"codex","where":"Documents / Codex","state":"live","status":"idle"}]}';;
 send) echo "$2" >> "$SENDLOG";;
esac
X
cat > "$S/bin/date" <<'X'
#!/bin/bash
case "$1" in +%H) echo "$FAKE_H";; +%u) echo "$FAKE_D";; *) /bin/date "$@";; esac
X
chmod +x "$S/bin/"*
run() { printf 'AI_THREAT_WATCH_ENABLED=1\nAI_THREAT_ROOT=%s\nAI_THREAT_ROLE=%s\n' "$S/root" "$1" > "$S/env"
  FAKE_H=$2 FAKE_D=$3 SENDLOG="$S/sent" PATH="$S/bin:$PATH" AI_THREAT_CONF="$S/env" AI_THREAT_STATE="$S/state" bash "$W" >/dev/null; }
sent() { [ -f "$S/sent" ] && wc -l < "$S/sent" | tr -d ' ' || echo 0; }
fail=0; ck() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 (got $2 want $3)"; fail=1; fi; }
msg() { touch "$S/root/inbox/codex/$1.md"; }

msg old;  run work 10 3; ck "first run only records"        "$(sent)" 0
msg m1;   run work 10 3; ck "work, weekday 10h: notifies"   "$(sent)" 1
msg m2;   run work 20 3; ck "work, 20h: off duty, silent"   "$(sent)" 1
          run home 20 3; ck "home, 20h: m2 already recorded" "$(sent)" 1
msg m3;   run home 10 3; ck "home, weekday 10h: silent"     "$(sent)" 1
msg m4;   run home 10 6; ck "home, Saturday: notifies new"  "$(sent)" 2
touch -t 200001010000 "$S/state/seen-codex"
msg m5;   run home 10 6; ck "stale records rebuilt silently" "$(sent)" 2
msg m6;   run work 19 1; ck "work, 19h: off duty"           "$(sent)" 2
msg m7;   run home 19 1; ck "home, 19h: on duty"            "$(sent)" 3
msg m8;   run ""   3 1;  ck "no ROLE: always on duty"       "$(sent)" 4
exit $fail
