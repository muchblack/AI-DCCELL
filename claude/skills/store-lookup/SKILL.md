---
name: store-lookup
description: >-
  依發票賣方資料（Seller Name、地址、稅局地址、發票明細品項）查出店家實際營業名稱，
  並回填通路大分類／中分類到 part_XX.csv 的 K/L/M 欄。查找與歸類派給 herdr 的 agy pane，
  驗證與回填由腳本執行（既有店家表優先，AI 分類必須落在規則表合法組合內）。
  Triggers on: store lookup, 查店名, 查營業名稱, 實際營業名稱, 回填通路分類, 通路大分類, 通路中分類, 跑 part.
  Examples: "/store-lookup splits/part_02/part_02.csv", "/store-lookup splits/part_03/part_03.csv --rows 20".
metadata:
  short-description: 查店家實際營業名稱並回填通路大中分類
---

# store-lookup

## 輸入（資料目錄 DIR = part 檔往上兩層，即 `splits/` 的上一層）

每份 part 一個資料夾 `splits/part_XX/`，該 part 的結果檔、備份都放同資料夾；`splits/分類規則.csv` 共用。

| 檔案 | 用途 |
|---|---|
| `splits/part_XX/part_XX.csv` | 待處理名單；K=通路、L=通路大分類、M=通路中分類 待填 |
| `既有店家與大中分類.xlsx` | 已知店家主檔（通路 → 大/中分類），比中者以此為準 |
| `大中分類目錄與規則表.xlsx` | 37 組合法 (大, 中) 組合 + 備註 |
| `統編_明細前15_26Q3.csv` | `seller_ban,description,amount`：每統編發票前 15 名品項，判斷販售物的硬證據 |

缺任一檔 → 停下回報，不要猜。

## 用法

```
/store-lookup <part.csv> [--rows N]    # --rows 只處理前 N 筆（試跑用；試跑結果不回填）
```

## 流程

S = `~/.claude/skills/store-lookup/scripts/fill.py`
CTL = `~/.claude/skills/herdr-dev/scripts/herdr-ctl.sh`

1. **抽規則**：`python3 S rules --data DIR --out DIR/splits/分類規則.csv`
2. **找 agy pane**：`bash CTL list`（輸出 `<id>\t<agent>\t<status>\t<cwd>`），取 `cwd` 為 DIR 的 `agy` pane。若 `CTL backend` exit 3 或找不到相符 pane → 回報使用者開 pane 並停止，嚴禁改用 `agy --print`／`codex exec`／`gemini -p`／`opencode run` 等一次性無頭程序，也不要自行單幹。
3. **派工**（一趟完成查名 + 歸類）：每次派工（含修正回合）給一個新 ID，如 `part_02-1`、`part_02-fix1`。
   - 送出：`bash CTL prompt <pane> "<下方範本>"`（**不加 `--wait`**：`prompt` 本身不等待；agy 還在跑工具時 `--wait` 就會提早返回）。
   - 等待：`bash ~/.claude/skills/herdr-dev/scripts/wait-result.sh <pane> <RESULT>.done <ID>`，用 Bash `run_in_background` 跑，只在 `.done` 第一行是 `dispatch_id: <ID>` 且 pane 停下時才返回。
   - 回 `RESULT_READY` 才進第 4 步；`SETTLED_NO_RESULT`／`BLOCKED`／`TIMEOUT` → `bash CTL read <pane> 80` 看畫面再決定，不要直接 apply。
4. **驗證 + 回填**：`python3 S apply --data DIR <part.csv> <result.csv>`
   - 試跑（`--rows`）改用 `python3 S check ...`：只驗證前 N 列，不寫入。
   - 重查部分列（如所有 信心度低）：`python3 S apply --partial ...`，只更新結果檔裡有的統編，其餘列不動。
   - apply 會在 part 檔末尾加／更新「可疑」欄（標準見下節），印出 `可疑=N`。
   - 驗證失敗（缺列、高但無具體網址〔只附首頁不算〕、低卻有店名、非法分類）→ 不寫入；把錯誤清單丟回同一個 agy pane（新 ID，同樣要求最後寫 `.done`），照第 3 步等待後重跑本步。
   - 成功 → 自動備份 `part_XX.bak.csv` 再覆寫 K/L/M。
5. **抽查回報**：信心度分布、既有表比中數 / AI 歸類數、「既有表蓋掉 AI 分類」清單、所有 中/低 列、以及看起來可疑的列（店名與公司性質明顯不搭、分類與明細品項不符）。不要宣稱已核實未親自查過的店名。
6. **寫回總表**：每次 apply（含 `--partial`）成功後跑 `python3 S sync --data DIR "MASTER"`（MASTER = DIR 下檔名含「原始待整理資料」的 `.xlsx`，排除 `.bak.xlsx`；不是剛好一個就問使用者），依統編把所有 part 的 K/L/M 寫回總表同名欄（先備份 `.bak.xlsx`；part 未回填的列不動總表）。回報時附它印出的 寫入／未回填／查無統編 數。

## 「可疑」欄標準

欄位**只記 `信心度中` / `信心度低`**（空白＝高，不等於已核實）。下表其餘條件仍由 `fill.py suspects()` 判定，但只印在 apply 輸出的「其他可疑」清單，供第 5 步抽查，不寫入欄位。

| 標記 | 條件 | 為何可疑 |
|---|---|---|
| `信心度中` / `信心度低` | agy 給的信心度 | part 檔沒有信心度欄，靠這欄保留 |
| `無明細卻引品項` | 有寫「明細品項：」但該統編在明細檔無資料 | 證據是捏造的 |
| `引用品項不在明細：X` | 「明細品項：」後以「、」切開的品項，不是任一 description 的子字串 | 證據是捏造或改寫的 |
| `品項為轉述非原文` | 出現「明細品項為…」轉述句 | 無法逐字驗證，part_02 實測此寫法常夾帶不存在品項 |
| `既有表蓋掉AI分類：AI=大/中` | 既有表分類 ≠ agy 分類 | 兩邊打架，至少一方需人看 |
| `座位未證實卻為高` | 信心度高但理由含「座位未證實」 | 違反座位規則（應封頂中） |
| `無店面/團購卻歸實體通路` | 店名或理由含 無實體／無店面／團購／網購／電商，大分類卻非「網路購物」「其他」 | 理由與分類自相矛盾 |

人工抽查發現的問題寫在回報裡，不寫入欄位。腳本判不出、需在第 5 步人工抽查的：店名與公司名毫無關聯（如 A 藥局 → B 連鎖藥局，可能是加盟也可能誤配）、分類與明細品項的品類明顯不符。

## agy 派工範本（英文，填入 PART / DIR / RESULT / N / ID）

```
Task: for each data row of PART (first N rows if N given), find the store's actual operating/brand name
(consumer-facing storefront/brand, not the registered company name) and classify it.

Inputs (all in DIR):
- PART columns: 'Seller Ban （複製）', 'Seller Name', 'Seller Address', '稅局地址'.
- 統編_明細前15_26Q3.csv: seller_ban,description,amount = top-15 invoice line items per seller. Read it with a
  script filtered by seller_ban; do not load it whole into context.
- 既有店家與大中分類.xlsx column '通路': 25775 known brand names.
- splits/分類規則.csv: the ONLY allowed (通路大分類, 通路中分類) pairs, with 備註 notes.

Name lookup:
1. Search the web (Google Maps, twincn/findcompany, Facebook, food blogs) using name + address. Also search
   e-commerce platforms for the company name / brand / invoice item names: 蝦皮 shopee.tw, momo, PChome,
   Yahoo奇摩購物/拍賣, 露天, Coupang, Pinkoi, and brand shop sites (Shopline, Cyberbiz, 91APP, WACA, EasyStore).
   A seller's shop page or product page there counts as a deep link; a platform search-results page does not.
2. When undecided (multiple candidates, address matches but brand unclear, company name unrelated to the
   candidate store), look up the row's Seller Ban in 統編_明細前15_26Q3.csv and check whether the items match what
   the candidate store sells. Match => may raise confidence; mismatch => try next candidate or mark 低.
3. No candidate found by name? Before marking 低 you MUST also try: (a) the address ALONE on Google Maps
   (brand names are often unrelated to the company name, e.g. 倫森餐飲 => Southbound by A Train);
   (b) 2-3 distinctive invoice item names from 統編_明細前15_26Q3.csv searched directly (menu/product names);
   (c) the company name and those item names on the e-commerce platforms listed in step 1 (many sellers exist
   only as an online shop). Mention in 理由 that all three were tried when you mark 低.
4. An upstairs / high-floor address is NOT evidence of "no storefront" (upstairs bars, cafes, studios are common).
5. If the brand exists in 既有店家與大中分類.xlsx '通路', use EXACTLY that spelling. Otherwise drop branch suffixes.

Confidence (信心度):
- 高: a real URL you found confirms name + address (optionally also invoice items match).
- 中: plausible but not fully confirmed, or no URL.
- 低: not found; leave 實際營業名稱 empty.
'依據' MUST contain at least one real deep-link URL for 高 (path to the specific store page; a bare site root like https://www.ubereats.com/ is rejected). Cite invoice items as "明細品項：A、B。" using descriptions copied
verbatim from your script output (never paraphrase, never write "明細品項為..."); if the ban has no rows, write "無明細".
Never cite evidence you did not actually see — citations are machine-checked against the file.

Classification:
- Pick exactly one pair from splits/分類規則.csv, copied character-for-character. Respect 備註
  (餐廳/簡餐 and 速食店 need seating; no-seating street stall => 其他餐飲; 公司行號/B2B/醫院 => 其他; etc.).
- Use invoice items as evidence (e.g. 95無鉛汽油 => 加油站, 香菸/啤酒 => 菸酒專).
- Online-only sellers: shop on a marketplace (蝦皮, momo, PChome, Yahoo奇摩購物/拍賣, 露天, Coupang, Pinkoi)
  => 網路購物 / 綜合網購平台/拍賣; only an own brand site (Shopline, Cyberbiz, 91APP, WACA, EasyStore, own domain)
  => 網路購物 / 品牌自營. Sellers with a real storefront keep the storefront's category.
- Rows with empty name (信心度 低): classify as 其他 / 其他商業服務/非快銷品通路(如醫院/B2B/電費水費等.
- Seating claims need a URL (Maps photos / review); if none, note "座位未證實" in 理由 and cap 信心度 at 中.

Output RESULT (UTF-8 with BOM), one row per processed row, original order, columns exactly:
'Seller Ban （複製）','Seller Name','實際營業名稱','信心度','依據','通路大分類','通路中分類','理由'
Do NOT modify PART or any other file (except RESULT.progress below).
Progress: first run `date +%s` once and remember it as START, then count TOTAL rows to process. After finishing
each row, compute elapsed = now - START with a shell command (never estimate) and print one line
"進度 k/TOTAL｜已花 HhMMm｜<Seller Name>", and overwrite RESULT.progress with just "k/TOTAL HhMMm".
LAST step, only after RESULT is fully written: create RESULT.done whose first line is exactly "dispatch_id: ID".
Then reply only with counts per 信心度 and the total elapsed time.
```

RESULT 路徑：`DIR/splits/part_XX/part_XX_查找結果.csv`（試跑用同資料夾 `part_XX_前N筆_查找結果.csv`）。

查進度：pane 畫面會逐列印出 `進度 k/TOTAL｜已花 HhMMm`；使用者問進度時用 `cat <RESULT>.progress`（一行，不必 `CTL read` 整個畫面）。

## 鐵則

- 分類合法性由 `fill.py` 驗證，不採信 agy 自稱合規。
- 既有店家表比中者一律以表為準。
- 查無店名（信心度低）：`fill.py apply` 一律把 通路 填 Seller Name、分類填 `其他／其他商業服務/非快銷品通路(如醫院/B2B/電費水費等`，「可疑」欄照記 `信心度低`。
- 試跑（`--rows`）只產結果檔供使用者檢視，不回填 part 檔。
- 一個 part 檔一個 session；跑完建議開新 session 再跑下一份。
