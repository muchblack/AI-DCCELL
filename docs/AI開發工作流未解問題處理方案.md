# AI 開發工作流：未解問題處理方案

> 對象：`AI開發工作流改善紀錄.md`「還沒解決的問題」四項。
> 日期：2026-12-24。狀態：`main` 的語氣整理、codex 提權規則已於 2026-12-26 完成；其餘項目尚未執行。
> 標示「實測」者為當天執行過的結果，標示「推論」者尚未驗證。

## 結論

四項裡最該先處理的是第 4 項（兩個分支不同步），它已經造成功能缺漏；其次是第 3 項（codex 提交要提權），根因已查明，有可行的窄範圍解法。第 1、2 項只需小改，不必另建機制。

| 順序 | 問題 | 建議 | 時機 |
|---|---|---|---|
| 1 | `main`／`company` 不同步 | 改成單一主線，語氣差異移到本機的 `~/.claude/rules/persona.md` | 現在 |
| 2 | codex 提交要提權（×32） | 先把規則寫進 brief 範本；窄範圍 `writable_roots` 列為第二步 | 範本現在做，沙箱設定先試一張票 |
| 3 | `herdr-dev` 再變長 | 用一支檢查腳本提醒總行數 | 跑完 3–5 張真實的票之後 |
| 4 | 成效數據剛開始記 | 第一次檢視提前到 5 張票；不做 token 統計 | 小改現在做，其餘等資料 |

## 需要決斷

1. **codex 沙箱要不要開窄範圍寫入？** 建議：等 brief 規則跑過一張票，若提權仍造成中斷再試。不要開放整個 `.git`。

**已決定（2026-12-24）**：分支收斂成單一 `main`，`company` 停止獨立演進。`store-lookup` 與 opencode 的 `ask-better` 留在 `main`，收斂後兩台都有；`herdr-mkt/CONTEXT.md` 已補進 `main`（`517f8af`）。`flow.md` 加入「提交直接申請提權」的規則，已隨 `main` 整理一起加入（2026-12-26）。

## 需要討論

無。

---

## 1. `main` 與 `company` 靠 cherry-pick 同步

**現況（實測，依本機已有的遠端紀錄，未重新 fetch）**

- 兩邊各自領先 134／144 個 commit。排除內容相同的 cherry-pick 後，仍有 44／47 個對不上，其中不少標題相同但內容已不同。
- 檔案差異 45 個，`main` → `company` 為 +252／−1,051 行。

**差異分三類**

| 類別 | 例子 | 處理 |
|---|---|---|
| 刻意的 | `main` 用軍機處語氣（Emperor／皇上），`company` 用一般語氣 | 移到本機的 `persona.md`，repo 內文統一寫 the user |
| 漏同步 | `dispatch`、`herdr-mkt`、`job104`、`health-check.sh` 在 `main` 已改用 `herdr-ctl.sh`，`company` 仍直接呼叫 `herdr agent`；`to-spec` 先存 `docs/spec.md` 也只在 `main` | 以 `main` 為準 |
| 單邊獨有 | `store-lookup`、`ask-better`（`main`）；`herdr-mkt/CONTEXT.md`（原本只在 `company`） | 全部留在 `main`，已決定 |

**已經造成的影響（實測）**：這台機器載入的是 `company`。桌面版 herdr 正在執行，但在沒有 `HC_TERMINAL_ID` 的環境下，`herdr-ctl.sh backend` 會回報找不到後端並以 3 結束；`main` 版已加上 `hc ls` 偵測。

**根因**：語氣差異散在各個 skill 內文，使 cherry-pick 容易衝突，衝突後兩邊內容逐漸不同。拿掉這個差異，才有條件只維護一條主線。

**做法**

1. `main` 的 skill 內文把 Emperor／皇上／陛下改成中性用語，語氣設定移到 `persona.md`（見下方）。
2. 逐檔確認剩餘差異，把 `company` 獨有且要保留的內容補進 `main`。
3. 兩台機器都改用 `main`；`company` 保留不刪，作為回復點。

**語氣差異怎麼只留一處**

Claude Code 會自動載入 `~/.claude/rules/` 的檔案，套用到該機器的所有專案（依[官方文件](https://code.claude.com/docs/en/memory.md)，尚未在這兩台機器實測）。語氣放在這裡，repo 裡就不必有兩個版本：

1. repo 的 `CLAUDE.md` 與 skill 內文一律用中性用語（the user／使用者），兩台相同。
2. 只在要軍機處語氣的那台機器新增 `~/.claude/rules/persona.md`，不進 repo 的部署清單。內容為：角色是軍機處大臣；所有文件裡的 the user／使用者就是皇上；只用於對話視窗，寫進 Linear、commit、文件時不用。
3. 不要這個語氣的機器不放這個檔案，不需要任何開關或判斷。

`main` 要改的檔案（實測）：`claude/CLAUDE.md`，以及 `career-ops`、`herdr-dev`（3 檔）、`markitdown`、`mockup-to-code`、`obs`、`store-lookup`、`topic-pulse` 的內文，逐處確認後再改。`.gemini/GEMINI.md`、`opencode/AGENTS.md` 屬於其他工具，不讀 `~/.claude/rules`，要另外處理。

注意：這台的 `~/.claude/CLAUDE.md` 是一般檔案，不是 `bootstrap.sh` 預期的 symlink，內容也與 repo 不同。切換前要先比對並把獨有內容收回 repo。

**不做**：不寫雙向同步腳本，那只是讓兩份內容繼續存在。

**驗證**：`git diff origin/main origin/company` 只剩刻意保留的檔案；兩台各跑一次 `test-herdr-ctl.sh`。
**風險**：這台機器的 skill 目錄是連到 repo 的 symlink，切換分支會立刻影響所有進行中的 session，應在沒有開發任務時切換。

## 2. codex 在 worktree 提交需要提權

**根因（實測，codex-cli 0.180.0）**：worktree 的 git 資料放在主 repo 的 `.git/worktrees/<名稱>`，codex 沙箱把它設為唯讀，因此建不了 `index.lock`。

在拋棄式 repo 用 `codex sandbox` 測試四種設定：

| `writable_roots` | 能否提交 | 副作用 |
|---|---|---|
| 不設定 | 否 | 無 |
| 整個 `.git` | **仍然否** | hooks 與 config 變成可寫，等於能在沙箱外執行程式 |
| `objects`、`refs`、`logs`、該 worktree 目錄 | 可以 | hooks、config 仍唯讀，但可改動 `main` 的指標 |
| `objects`、`refs/heads/herdr`、`logs/refs/heads/herdr`、該 worktree 目錄 | 可以 | hooks、config 仍唯讀，`main` 指標也動不了 |

最後一種範圍最小。提交時會出現 `packed-refs.lock` 唯讀的錯誤訊息，但結束碼是 0，commit 有建立。

**做法**

1. **現在**：在 `flow.md` 的 commit 指示旁加一句「在 worktree 執行 `git add`／`git commit` 時直接申請提權，不要先在沙箱內試，也不要回報 BLOCKED」。開發、修正、調校三種 brief 都要帶到。確認有效後，再從 `lessons` 移除這條。`approve-loop.sh` 本來就會自動核准 worktree 內的 `git add`／`commit`。
2. **之後**：挑一張票試第四種設定。路徑含 worktree 名稱，每張票不同；設定是否必須在 codex 啟動時帶入，尚未確認（推論：需要）。

**不做**

- 不開放整個 `.git`：無效又不安全。
- 不改由主控代為提交：現行流程明定主控不替 worker 提交，RED／GREEN 的 commit 紀錄也會失去意義。

**驗證**：下一張票的 `events.tsv` 裡，沒有因 `git add`／`git commit` 產生的 `NEEDS_REVIEW`。
**範圍限制**：這只解決 git 提交。podman、監聽埠、npm 的提權是另一條紀錄，不會一起消失。

## 3. `herdr-dev` 會不會再變長

**現況（實測）**：`SKILL.md` 121 行、`flow.md` 408 行，每次都要讀的共 529 行；另有三份用到才讀的參考檔。未發現任何行數檢查。

**做法**：跑完 3–5 張真實的票後，加一支檢查，`SKILL.md` 與所有參考檔合計（目前 957 行）超過 1,050 行就提醒。要加規則，先想能否刪掉舊的或寫成腳本。

**不做**：不再做第二輪瘦身。新版還沒跑過真實的票，現在刪不知道刪對沒有。
**驗證**：第一張票跑完，確認沒有因為文件拆分而漏讀步驟。
**風險**：為了壓行數，把規則擠成難讀的長句。算總行數可避免只是把內容搬到參考檔，所以用提醒，不直接擋下。

## 4. 成效數據剛開始記

**現況（實測）**：`~/.local/share/herdr-dev/` 尚未建立，這台機器目前是 0 筆。上一套遙測只累積 8 筆就被刪除。

**做法**

- 第 1 張票結案後，確認真的有寫入一筆。
- 第一次檢視從「滿 20 張票」提前到「滿 5 張票，或 2027-01-31，先到者為準」（改 `record-metrics.py` 的 `REVIEW_EVERY`）。5 筆只夠看中斷原因，不夠比較前後成效。
- 到期只問一題：最常見的中斷原因是什麼？答不出來，或答案沒有促成任何修改，就刪掉。

**不做**：不統計 token。Claude 與 codex 的 session 紀錄裡有用量，agy 沒找到同樣便宜可靠的來源；而且 pane 會跨票沿用，無法準確歸到單一張票。目前也沒有任何決定要靠它。
**風險**：紀錄存在各台機器本地，兩台不會合併，看的時候要各跑一次 `record-metrics.py --report`。

---

## codex 與 agy 的意見

三方各自獨立分析，原始報告在 `/home/vincent/code/.herdr/workflow-open-issues/`（`codex.md`、`agy.md`）。

**一致**：提權規則寫進 brief 範本、不開放整個 `.git`、不改由主控提交、不改用獨立 clone；token 統計不做；行數檢查晚點再加；第一次檢視提前到 5 張票。

**不一致與裁定**

| 議題 | codex | agy | 裁定 |
|---|---|---|---|
| 分支 | 先整理一次差異，之後以 `git merge` 取代 cherry-pick，保留兩個分支 | 單一 `main`，各機器差異放本機檔案 | 採 agy。語氣可以移到 `~/.claude/rules/`，不需另寫載入機制，codex 顧慮的額外成本不大。若待確認項目中有很多必須保留的差異，改採 codex 的做法 |
| 優先順序 | 提權優先，因為幾乎不花力氣 | 同 codex | 本文把分支排第一，是看影響大小。實際動手可先做提權那一句，幾分鐘就完成 |

**查證後的更正**

- agy 認為 `company` 是刻意移除 `hc ls` 偵測。不正確：該段由 `aa97732` 加在 `main`，從未進過 `company`，屬於漏同步。
- 改善紀錄寫「`main` 缺少 `stop` 指令」。codex 查證目前兩邊都已有桌面版的 `stop`，這個例子已過時。
- 窄範圍 `writable_roots`：codex 只讀原始碼判斷「可能可行，需要實測」；上方表格就是實測結果。
