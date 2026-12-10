# ai-threat-watch

每 5 分鐘檢查 Google Drive「ai threat」共享信箱的 `inbox/claude`、`inbox/codex`、`inbox/agy`，有新訊息而且對應的 herdr pane 閒置時，用 `herdr-core send` 通知它。沒有新信時什麼都不送，不花 token。

## 安裝

`$AGENTSKILL` 是 agentSkill repo 在這台機器的位置：WSL 是 `~/agentSkill`，macOS 是 `~/srv/agentSkills`。先設好再執行，例如 `AGENTSKILL=~/srv/agentSkills`。

```bash
"$AGENTSKILL"/scripts/ai-threat-watch/install.sh            # 只安裝排程，watcher 預設關閉
"$AGENTSKILL"/scripts/ai-threat-watch/install.sh --enable   # 安裝並在這台機器啟用
```

- Linux／WSL：使用 systemd user timer（`ai-threat-watch.timer`）。
- macOS：launchd 讀不到 Google Drive（背景程式沒有 File Provider 存取權，inbox 會讀成空的），所以不要用 `install.sh`。改在 herdr 開常駐終端機跑迴圈：
  ```bash
  hc run --bg --name ai-threat-watch --cwd ~/Documents --no-parent \
    bash -c 'while :; do date "+%F %T"; "$AGENTSKILL"/scripts/ai-threat-watch/ai-threat-watch.sh; sleep 300; done'
  ```
  `watch.env` 仍要設 `AI_THREAT_WATCH_ENABLED=1`，重開 Herdr 後要重跑這行。

## 一次只開一台

兩台機器同時啟用時，同一封信會被兩邊各處理一次。換機器時：

```bash
# 舊機器
"$AGENTSKILL"/scripts/ai-threat-watch/install.sh --disable
# 新機器
"$AGENTSKILL"/scripts/ai-threat-watch/install.sh --enable
```

## 設定檔 `~/.config/ai-threat/watch.env`

| 變數 | 說明 | 預設 |
|---|---|---|
| `AI_THREAT_WATCH_ENABLED` | 1 表示在這台機器啟用 | 0 |
| `AI_THREAT_ROOT` | 共享資料夾路徑 | 自動偵測 WSL `/mnt/g/...` 或 macOS `~/Library/CloudStorage/GoogleDrive-*/...` |
| `AI_THREAT_PROJECT` | 要通知哪個 herdr 專案的 pane | `documents` |

## 相依工具

`herdr-core`、`python3`、Google Drive for desktop（WSL 要把 G: 掛載到 `/mnt/g`）。

## 行為

- 已經通知過的檔名記在 `~/.local/state/ai-threat/seen-<名字>`。在新機器第一次執行只建立紀錄，不會把舊信再通知一次。
- pane 正在忙時不會打斷它，下一輪再試。
- 通知內容固定附上安全限制：只做讀取、分析、回信，其他事要先問使用者。

## 移除

```bash
"$AGENTSKILL"/scripts/ai-threat-watch/install.sh --uninstall
```
