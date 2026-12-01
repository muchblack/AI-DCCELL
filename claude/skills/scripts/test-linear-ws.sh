#!/usr/bin/env bash
# linear-ws.sh 的回歸測試：bash claude/skills/scripts/test-linear-ws.sh
set -uo pipefail
SCRIPT="$(cd "$(dirname "$0")" && pwd)/linear-ws.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
printf '# 註解\tlongyou\ncashier\tpersonal\nlotto\tlongyou\n' > "$T/table.tsv"
export LINEAR_WS_TABLE="$T/table.tsv"
fail=0
check() { # 描述 預期輸出 預期exit 指令...
  local desc=$1 want=$2 wantrc=$3; shift 3
  local got rc; got=$("$@" 2>/dev/null); rc=$?
  if [ "$got" = "$want" ] && [ "$rc" = "$wantrc" ]; then echo "ok   $desc"
  else echo "FAIL $desc: got '$got' rc=$rc, want '$want' rc=$wantrc"; fail=1; fi
}

check "個人專案"           personal        0 bash "$SCRIPT" cashier
check "公司專案"           longyou         0 bash "$SCRIPT" lotto
check "查無一律不猜"       "unknown other" 2 bash "$SCRIPT" other
check "專案名前綴不誤配"   "unknown cash"  2 bash "$SCRIPT" cash
check "註解行不當專案"     "unknown #"     2 bash "$SCRIPT" "#"

# 從 git 推專案名：主 checkout 與 worktree 都要回推到 repo 名
git init -q "$T/cashier" && git -C "$T/cashier" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
git -C "$T/cashier" worktree add -q "$T/cashier/.herdr-dev/worktrees/worker-x" -b w 2>/dev/null
check "git 主 checkout"   personal        0 bash -c "cd '$T/cashier' && bash '$SCRIPT'"
check "git worktree"      personal        0 bash -c "cd '$T/cashier/.herdr-dev/worktrees/worker-x' && bash '$SCRIPT'"
mkdir -p "$T/lotto"
check "非 git 用目錄名"    longyou         0 bash -c "cd '$T/lotto' && bash '$SCRIPT'"
check "對照表不存在"       "unknown cashier" 2 env LINEAR_WS_TABLE="$T/none.tsv" bash "$SCRIPT" cashier

exit $fail
