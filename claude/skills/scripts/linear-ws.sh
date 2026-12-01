#!/usr/bin/env bash
# 決定這個專案在 lite-linear 用哪個 workspace（workspace_key，例如 personal、longyou）。
# 每次 lite-linear MCP 呼叫都要帶 workspace_key；帶錯會讀到、甚至改到別個 workspace 的票，所以查不到一律不猜。
#
# 用法：
#   linear-ws.sh [專案名]   不給專案名：git repo 取 repo 名（worktree 也回推到主 repo），非 git 取目前目錄名
# 輸出：workspace_key；查無 → stdout 印「unknown <專案名>」、exit 2
# 對照表：$LINEAR_WS_TABLE，預設 ~/.config/linear-workspaces.tsv（tab 分隔：專案名<TAB>workspace_key；# 開頭為註解）
set -euo pipefail
TABLE="${LINEAR_WS_TABLE:-$HOME/.config/linear-workspaces.tsv}"

name="${1:-}"
if [ -z "$name" ]; then
  if common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then
    name=$(basename "$(dirname "$common")")
  else
    name=$(basename "$PWD")
  fi
fi

ws=$(awk -F'\t' -v k="$name" '$1==k && $1 !~ /^#/ {print $2; exit}' "$TABLE" 2>/dev/null || true)
[ -n "$ws" ] || { echo "unknown $name"; exit 2; }
echo "$ws"
