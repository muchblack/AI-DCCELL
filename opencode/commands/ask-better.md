---
description: 審查提問的缺口並給改寫版本（ask-better）
---
先以 skill 工具載入 `ask-better`，再依其規則處理：

- 有帶參數（`$ARGUMENTS` 非空）：審查該段文字
- 沒帶參數：審查使用者的上一則訊息
- 參數是 `off` 或 `on`：照 skill 的開關動作執行（建立／刪除 `~/.config/ask-better/off`）

$ARGUMENTS
