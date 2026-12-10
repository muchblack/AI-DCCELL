#!/usr/bin/env bash
# Import notes from a Google Drive folder into the Obsidian inbox.
# Usage: drive-import.sh <vault-root>
# Env:   OBS_DRIVE_NOTES  Drive notes folder (default: WSL Drive for desktop path)
# Output lines: IMPORTED <vault path> | SKIPPED <file> (<reason>) | NOTHING | UNAVAILABLE <reason>
set -u
VAULT="${1:?vault root required}"
SRC="${OBS_DRIVE_NOTES:-/mnt/g/我的雲端硬碟/筆記}"
DONE_DIR="$SRC/已匯入"
DEST="$VAULT/myWiki/00-收件匣/drive-import"

[ -d "$SRC" ] || { echo "UNAVAILABLE $SRC not found (Drive not mounted?)"; exit 0; }

# pick a free name in dir: name.md -> name-YYYYMMDD.md -> name-YYYYMMDD-2.md ...
free_name() {
  local dir="$1" base="$2" stem ext cand n=2
  stem="${base%.*}"; ext="${base##*.}"
  cand="$base"; [ -e "$dir/$cand" ] || { echo "$cand"; return; }
  cand="$stem-$(date +%Y%m%d).$ext"
  while [ -e "$dir/$cand" ]; do cand="$stem-$(date +%Y%m%d)-$n.$ext"; n=$((n+1)); done
  echo "$cand"
}

found=0
while IFS= read -r -d '' f; do
  name="${f##*/}"
  case "$name" in
    .*|desktop.ini) continue ;;
    *.md|*.txt) ;;
    *) echo "SKIPPED $name (unsupported type; .gdoc/.gsheet are cloud shortcuts without content)"; continue ;;
  esac
  found=1
  mkdir -p "$DEST" "$DONE_DIR"
  case "$name" in *.txt) out="$(free_name "$DEST" "${name%.txt}.md")" ;; *) out="$(free_name "$DEST" "$name")" ;; esac
  stamp="source: google-drive
imported: $(date +%Y-%m-%d)
drive_file: \"$name\""
  if head -1 "$f" | grep -qx -- '---'; then
    { echo '---'; echo "$stamp"; tail -n +2 "$f"; } > "$DEST/$out"
  else
    { echo '---'; echo "$stamp"; echo '---'; echo; cat "$f"; } > "$DEST/$out"
  fi || { echo "SKIPPED $name (copy failed)"; rm -f "$DEST/$out"; continue; }
  mv -- "$f" "$DONE_DIR/$(free_name "$DONE_DIR" "$name")" \
    && echo "IMPORTED ${DEST#$VAULT/}/$out" \
    || echo "IMPORTED ${DEST#$VAULT/}/$out (warning: original not moved to 已匯入/)"
done < <(find "$SRC" -maxdepth 1 -type f -print0 | sort -z)

[ "$found" = 1 ] || echo "NOTHING"
