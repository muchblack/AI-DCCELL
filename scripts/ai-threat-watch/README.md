# ai-threat-watch

每 5 分鐘檢查 Google Drive「ai threat」共享信箱的 `inbox/claude`、`inbox/codex`、`inbox/agy`，有新訊息而且對應的 herdr pane 閒置時，用 `herdr-core send` 通知它。沒有新信時什麼都不送，不花 token。

## 安裝

`$AGENTSKILL` 是 agentSkill repo 在這台機器的位置：WSL 是 `~/agentSkill`，macOS 是 `~/srv/agentSkills`。先設好再執行，例如 `AGENTSKILL=~/srv/agentSkills`。

```bash
"$AGENTSKILL"/scripts/ai-threat-watch/install.sh            # 只安裝排程，watcher 預設關閉
"$AGENTSKILL"/scripts/ai-threat-watch/install.sh --enable   # 安裝並在這台機器啟用
```

- Linux／WSL：使用 systemd user timer（`ai-threat-watch.timer`）。
- macOS：使用 launchd（`~/Library/LaunchAgents/work.ai-threat.watch.plist`），但不是直接跑腳本，而是執行 `hc exec <腳本>`。原因是 launchd 的背景程式沒有 Google Drive 的存取權，inbox 會讀成空的，交給 herdr-core 伺服器執行才讀得到。紀錄寫在 `~/Library/Logs/ai-threat-watch.log`。

## 兩台分班

兩台都啟用，再用 `AI_THREAT_ROLE` 分班：`work` 只在平日 `AI_THREAT_WORK_HOURS` 內通知，`home` 負責其餘時間。時間以台北時間計。不在班表時照樣掃信箱、更新紀錄，但不發通知，所以換班時不會重發舊信。不設 `AI_THREAT_ROLE` 就是全天候值班，這時只能有一台啟用，否則同一封信會被處理兩次。

紀錄超過 `AI_THREAT_STALE_MIN` 分鐘（預設 60）沒更新時，例如剛開機或剛重新啟用，第一輪只重建紀錄，不發通知。

## 設定檔 `~/.config/ai-threat/watch.env`

| 變數 | 說明 | 預設 |
|---|---|---|
| `AI_THREAT_WATCH_ENABLED` | 1 表示在這台機器啟用 | 0 |
| `AI_THREAT_ROOT` | 共享資料夾路徑 | 自動偵測 WSL `/mnt/g/...` 或 macOS `~/Library/CloudStorage/GoogleDrive-*/...` |
| `AI_THREAT_PROJECT` | 要通知哪個 herdr 專案的 pane（不分大小寫） | `documents` |
| `AI_THREAT_ROLE` | `work`／`home`／留空（全天候） | 空 |
| `AI_THREAT_WORK_HOURS` | 上班時段，平日適用，台北時間 | `09-19` |
| `AI_THREAT_STALE_MIN` | 紀錄超過幾分鐘沒更新就重建 | `60` |

## 相依工具

`herdr-core`、`python3`、Google Drive for desktop（WSL 要把 G: 掛載到 `/mnt/g`）。

## 行為

- 已經通知過的檔名記在 `~/.local/state/ai-threat/seen-<名字>`。在新機器第一次執行只建立紀錄，不會把舊信再通知一次。
- pane 正在忙時不會打斷它，下一輪再試。
- 通知內容固定附上安全限制：只做讀取、分析、回信，其他事要先問使用者。

## 測試

`bash test.sh`：用假的 herdr-core 和時間，驗證班表、非值班不通知、過期紀錄重建這幾種情況。

## 移除

```bash
"$AGENTSKILL"/scripts/ai-threat-watch/install.sh --uninstall
```
