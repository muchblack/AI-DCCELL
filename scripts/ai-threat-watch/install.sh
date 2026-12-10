#!/usr/bin/env bash
# Install the ai-threat watcher as a 5-minute timer (systemd on Linux/WSL, launchd on macOS).
# Usage: install.sh [--enable|--disable|--uninstall]
#   --enable   also set AI_THREAT_WATCH_ENABLED=1 on this machine (only ONE machine should be enabled)
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/ai-threat-watch.sh"
CONF_DIR="$HOME/.config/ai-threat"; CONF="$CONF_DIR/watch.env"
ACTION="${1:-}"
chmod +x "$SCRIPT"
mkdir -p "$CONF_DIR"
if [ ! -f "$CONF" ]; then
  cat > "$CONF" <<'CFG'
# ai-threat watcher config (sourced by ai-threat-watch.sh)
# 1 = run the watcher on this machine. Two machines may both be 1 only if they split shifts via AI_THREAT_ROLE.
AI_THREAT_WATCH_ENABLED=0
# Shift split (Taipei time): work = notify on weekdays within AI_THREAT_WORK_HOURS, home = all other times.
# Leave empty = always notify (then only ONE machine may be enabled, or messages are processed twice).
AI_THREAT_ROLE=
AI_THREAT_WORK_HOURS=09-19
# Leave empty to auto-detect (WSL /mnt/g/..., macOS ~/Library/CloudStorage/GoogleDrive-*/...)
AI_THREAT_ROOT=
# herdr project whose panes get notified
AI_THREAT_PROJECT=documents
CFG
  echo "created $CONF"
fi
set_enabled() { sed -i.bak "s/^AI_THREAT_WATCH_ENABLED=.*/AI_THREAT_WATCH_ENABLED=$1/" "$CONF" && rm -f "$CONF.bak"; echo "AI_THREAT_WATCH_ENABLED=$1"; }
case "$ACTION" in --enable) set_enabled 1 ;; --disable) set_enabled 0; exit 0 ;; esac

case "$(uname -s)" in
  Linux)
    U="$HOME/.config/systemd/user"; mkdir -p "$U"
    if [ "$ACTION" = --uninstall ]; then
      systemctl --user disable --now ai-threat-watch.timer 2>/dev/null || true
      rm -f "$U/ai-threat-watch.service" "$U/ai-threat-watch.timer"; systemctl --user daemon-reload; echo "uninstalled"; exit 0
    fi
    cat > "$U/ai-threat-watch.service" <<UNIT
[Unit]
Description=ai-threat shared inbox watcher

[Service]
Type=oneshot
Environment=PATH=%h/.local/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=$SCRIPT
UNIT
    cat > "$U/ai-threat-watch.timer" <<'UNIT'
[Unit]
Description=Check ai-threat shared inbox every 5 minutes

[Timer]
OnBootSec=2min
OnUnitActiveSec=5min

[Install]
WantedBy=timers.target
UNIT
    systemctl --user daemon-reload
    systemctl --user enable --now ai-threat-watch.timer
    systemctl --user start ai-threat-watch.service
    echo "installed (systemd). logs: journalctl --user -u ai-threat-watch.service -n 20 -o cat"
    ;;
  Darwin)
    P="$HOME/Library/LaunchAgents/work.ai-threat.watch.plist"; LOG="$HOME/Library/Logs/ai-threat-watch.log"
    # launchd jobs cannot read Google Drive (File Provider access); run the script through herdr-core, which can.
    HC="$(command -v hc || echo "$HOME/.local/bin/hc")"
    launchctl bootout "gui/$(id -u)" "$P" 2>/dev/null || true
    if [ "$ACTION" = --uninstall ]; then rm -f "$P"; echo "uninstalled"; exit 0; fi
    mkdir -p "$(dirname "$P")"
    cat > "$P" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>work.ai-threat.watch</string>
  <key>ProgramArguments</key><array><string>$HC</string><string>exec</string><string>$SCRIPT</string></array>
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
  </dict>
  <key>StartInterval</key><integer>300</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
PLIST
    launchctl bootstrap "gui/$(id -u)" "$P"
    echo "installed (launchd). logs: $LOG"
    ;;
  *) echo "unsupported OS: $(uname -s)"; exit 1 ;;
esac
