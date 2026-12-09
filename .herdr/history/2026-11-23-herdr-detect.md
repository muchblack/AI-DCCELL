## [20:17] herdr 雙 runtime 偵測修正
根因：skills 寫死 legacy `herdr agent list`，只有 herdr-core 在跑時誤判「沒有 herdr」，改用無頭 CLI（禁止）。
解法：一律經 `herdr-ctl.sh`（backend 先試 legacy 再試 hc），等結果用 `wait-result.sh`；herdr-dev／ask／dispatch／health-check 與各 agent 設定檔已改。修改併入 commit aa97732。
