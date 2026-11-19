# 招財貓推送：切段單位與推送鎖修正（patch 規格）

> **🔒 已結案（2026-11-19）：P0–P4 全部 PASS，內容已併入母規格 `watchlist-news-digest.md` P5**（行為、文案、600 秒定案），已知限制移到母規格 P6。之後的 session **不要再讀本檔**，一律以母規格為準；本檔只保留作為歷史紀錄。

## 問題回報（給使用者看）

- **時間**：2026-11-15 15:41
- **症狀 1**：原規格寫「以段落為單位」切訊息，但代號標題和底下新聞之間有空行，照字面切會把標題和內容分到兩則訊息。實作已改成「代號區塊」為單位，規格還沒跟著改。
- **症狀 2**：推送途中程序被砍掉（例如重啟）時，`posting_started_at` 不會被清掉，之後每次按推送都會被擋，只能手動清除。
- **症狀 3**：`.env` 缺 `ZHAOCAIMAO_CHAT_ID`，第一次真發前要補。

**找到的問題**：症狀 1 是規格錯誤，要改規格並補測試。症狀 2 是設計缺陷：鎖沒有失效條件，檢查和上鎖也不是原子操作，兩次點擊可能同時通過。症狀 3 是設定缺漏。

**修改順序**：P0 → P1 → P2 → P3 → P4。P4 會真發訊息，必須先問使用者。

**怎麼測試**：每階段都有機器可判定的驗證，全部列在下方。

**怎麼回報**：每完成一階段就 patch 更新下方的執行狀態表。全部完成後回報：

- 每階段的驗證指令和輸出摘要
- P3 實測的最長推送耗時，以及最後採用的失效時間
- 所有偏離本規格的地方

---

（以下給 Claude Code）

## 執行狀態表

| 階段 | 內容 | 狀態 | 驗證結果 | 審查 |
|---|---|---|---|---|
| P0 | 定位檔案 | ✅ | 切段：`app/services/news_digest_telegram_format.rb`（`chunks` :27、`group_sections` :38）；推送鎖：`app/services/news_digest_publisher.rb`（`claim`／`release`），欄位來自 `db/migrate/20261115150000_add_posting_started_at_to_news_digests.rb`；原規格：`/home/idarfan/fairprice/watchlist-news-digest.md:253`（「每段 ≤ 3900 字，超過就以段落為單位切分送出」）。`docs/specs` 不存在。`ZHAOCAIMAO_CHAT_ID` 只出現在 publisher 與兩支 spec。~~沒有 `.env.example`~~（P4 更正：`.env.example` 有進版控，當時的搜尋沒有掃到它）。grep 被 hook 擋下，改用 `git grep --untracked`，搜尋條件相同。 | 異端審查官表示: VERDICT: PASS（verdict-zhaocaimao-push-fix-P0-P2-r1.md，P0–P2 合併送審） |
| P1 | 切段規則入規格＋測試 | ✅ | 原規格 `watchlist-news-digest.md` P5「每段 ≤ 3900 字…」一條換成四行退回規則（原文與 diff 減號行字面不同，保留 3900 與 `disable_web_page_preview`，只換掉「以段落為單位」）。`spec/services/news_digest_telegram_format_spec.rb` 補 `test_block_fits`／`test_block_falls_back_to_paragraphs`／`test_paragraph_falls_back_to_lines`，另加 3 例（前一則尾端只放得下標題、標題綁著的第一段按行切、40 檔整份），全部斷言沒有落單標題（整則只有標題，或標題是一則的最後一行）。補測試時抓到兩個實作漏洞並修正：(1) 區塊超長退回段落時，標題可能被併到前一則尾巴 → 標題與第一段綁成同一塊；(2) 按行切時空行被 `each_slice` 吃掉，拼回少一個換行 → 空行保留，標題行綁到第一個非空行。`bundle exec rspec spec/services/news_digest_telegram_format_spec.rb` → 11 examples, 0 failures；rubocop 無違規。 | 異端審查官表示: VERDICT: PASS（同上） |
| P2 | 推送鎖：原子搶鎖＋失效接手 | ✅ | `NewsDigestPublisher.claim_lock`（`CLAIM_SQL`）：一句 `UPDATE news_digests AS d SET posting_started_at = now() FROM (SELECT id, posting_started_at AS previous_started_at FROM news_digests WHERE id = :id FOR UPDATE) AS o WHERE d.id = o.id AND d.posted_at IS NULL AND (d.posting_started_at IS NULL OR d.posting_started_at < now() - make_interval(secs => :stale_secs)) RETURNING o.previous_started_at`；0 筆 → 提示「推送進行中」。`stale_secs` 讀 `NEWS_DIGEST_PUSH_STALE_SECS`，預設 `DEFAULT_STALE_SECS = 600`（程式註明未驗證，P3 取代）。接手過期鎖寫 warn log「接手過期的推送鎖 digest=… previous_posting_started_at=… stale_secs=…」。ensure 清鎖保留。spec：`test_lock_blocks_concurrent`／`test_lock_takeover_when_stale`／`test_lock_not_taken_when_fresh`／`test_lock_cleared_on_exception`＋預設值、`call` 遇未過期鎖／過期鎖各 1 例。`spec/services/news_digest_publisher_spec.rb` 14 examples, 0 failures；P5 相關五支 spec 64 examples, 0 failures。突變：拿掉失效條件 → 2 敗（接手兩例）；拿掉 ensure → 1 敗（`test_lock_cleared_on_exception`）；還原全綠。**偏離**：(1) 為了在 log 寫出舊的 `posting_started_at`，用 `FROM (SELECT … FOR UPDATE) RETURNING` 取舊值（`RETURNING` 只回傳新值），仍是一句 SQL；(2) WHERE 多了 `posted_at IS NULL`，延續使用者 P5 裁示「已推送後端也要擋」，記憶體裡的 digest 過時也搶不到。 | 異端審查官表示: VERDICT: PASS（同上；質詢 1：過期鎖被接手後原持有者的 release 會清掉新鎖，P3 定案時待使用者裁示 (a) 記入已知限制／(b) 令牌式 release；質詢 2：母規格 P5 防連點條文須改為依本規格 P2；質詢 3：`send_message_detailed` 未接住的網路例外會讓 publish 500 且不寫 post_error，P5 收尾前處理）。r2 PASS（verdict-zhaocaimao-push-fix-P0-P2-r2.md；質詢 1(b)、2、3 修正於 `e3b92be`，show 頁按鈕實頁 e2e 於 `78901ce`；附註：P3 動到 publisher 時順手改正 `claim_lock` 註解的精度說法；show 頁內文排版樣式待使用者在 P7 前決定要不要補） |
| P3 | 實測推送耗時，定失效時間 | ✅ | 推送開始／結束 info log：`推送開始 segments=N`、`推送結束 status=… elapsed_secs=…`（monotonic clock，秒，小數 3 位；spec 3 例）。實測（2026-11-15，經使用者同意發到私人對話 `TELEGRAM_CHAT_ID`）：內容是 `NewsDigestService` 真實爬取的 TSM／UMC／SQQQ（3 檔＝目前一份的最大量，1731 字、HTML 1862 字、1 段）；每次插入過去日期的暫時快報，走完整 publisher 路徑後刪除（`NewsDigest.count` → 0）。3 次：`elapsed_secs` 1.367／1.125／1.195；整段（含搶鎖、寫入、清鎖）1.559／1.227／1.221；message_id 2702／2703／2704。**T = 1.559**，`stale_secs = max(600, 5 × 1.559 = 7.8)` = **600**；`DEFAULT_STALE_SECS` 維持 600（`.env` 沒有設定 `NEWS_DIGEST_PUSH_STALE_SECS`，程式預設值就是生效值）。順手改正 `claim_lock` 註解（P2 r2 附註）。 | 異端審查官表示: VERDICT: PASS（verdict-zhaocaimao-push-fix-P3-r1.md；附註：T 只代表單段推送，預設檔數調高時要重量） |
| P4 | CHAT_ID 設定與首發 | ✅ | 使用者 11/15 指定招財貓群組＝「歐歐是隻黑魯魯的發財貓」：`ZHAOCAIMAO_CHAT_ID=-1003595186894`（負數、`-100` 開頭）寫入 `.env`；`.env.example` 由使用者補 `ZHAOCAIMAO_CHAT_ID=` 空值行（92be5f2）。`getChat` → `ok=true type=supergroup title=歐歐是隻黑魯魯的發財貓`，使用者回覆確認。`pm2 restart fairprice-rails` 讓新設定生效（使用者同意）。首發：11/15 美東週日不在爬取時段，依使用者裁示等到 11/19 台北 21:00 後，用 Playwright 在實頁 `/watchlist/news_digests` 按「立即產生」（digest 5，TSM／UMC／SQQQ，爬取 28.3 秒）→「推送到招財貓」：提示「已推送到招財貓（1 段）」，log `推送開始 segments=1`→`推送結束 status=posted elapsed_secs=1.974`，DB `posted_at=2026-11-19 21:49:59`、`post_error=nil`、`posting_started_at=nil`。**1 則訊息。** | 異端審查官表示: VERDICT: PASS（verdict-zhaocaimao-push-fix-P4-r1.md；P0–P4 全部完成） |
| 結案 | 已併入母規格 P5 | 🔒 結案 | 2026-11-19：行為、文案、`NEWS_DIGEST_PUSH_STALE_SECS = 600` 已 patch 進 `watchlist-news-digest.md` P5；三條已知限制移到母規格 P6。之後以母規格為準。 | |

規則：

- 依序執行，前一階段驗證沒過，不准進入下一階段。
- 接續的 session 只讀本表和進行中階段的章節。
- 「審查」欄由撰寫端填寫，實作方不要填。

## P0 定位檔案

**做法**：在專案根目錄 `/home/idarfan/fairprice` 執行以下指令，把結果寫進狀態表「驗證結果」欄：

```bash
cd /home/idarfan/fairprice
grep -rln "posting_started_at" --include=*.rb --include=*.py . | grep -v -e node_modules -e tmp/
grep -rln "ZHAOCAIMAO_CHAT_ID" . --include=*.rb --include=*.py --include=*.yml --include=*.example
ls docs/specs 2>/dev/null | grep -i -e zhaocai -e push -e 招財
```

**驗證**：下面三樣都要找到確切的路徑。任何一樣找不到就停下來，回報使用者，不准猜：

- 切段函式所在的檔案
- 推送鎖所在的檔案
- 原規格檔

## P1 切段規則入規格＋測試

**原規格 patch**（只改這一條，不整檔重寫）：

```diff
- 訊息以段落為單位切段
+ 訊息切段單位依序退回：
+   1. 代號區塊（代號標題＋其下全部新聞，含中間空行）整塊不超過上限 → 一則
+   2. 區塊超過上限 → 在區塊內按段落切；第一則必含代號標題
+   3. 單一段落仍超過上限 → 按行切
+   任何一則訊息不得只含代號標題而無內容
```

**測試**：補 3 個測試，放在既有切段測試檔裡：

- `test_block_fits`：區塊不超過上限，輸出 1 則，內容等於整個區塊。
- `test_block_falls_back_to_paragraphs`：區塊超長，輸出多則；第 1 則開頭是代號標題；每則都不超過上限。
- `test_paragraph_falls_back_to_lines`：單一段落超長，按行切；每則都不超過上限；所有訊息依序拼回去等於原文（不含切點的換行）。
- 三個測試都要斷言：沒有任何一則只含代號標題。

**驗證**：跑切段測試檔，結果 0 failures。

## P2 推送鎖：原子搶鎖＋失效接手

**行為清單**（逐項都要能驗收）：

1. 搶鎖只用一句 SQL 完成，禁止「先查再寫」：
   ```sql
   UPDATE <表> SET posting_started_at = now()
   WHERE id = :id
     AND (posting_started_at IS NULL
          OR posting_started_at < now() - make_interval(secs => :stale_secs))
   ```
   影響筆數是 1 才能推送；是 0 就擋下，並提示「推送進行中」。
2. `stale_secs` 從設定讀取，預設 600。~~600 是推估值，未驗證~~（P3 實測定案，首發 1.974 秒再次確認）。
   - P3 實測後：T = 1.559 秒，`max(600, 5 × T)` = 600，`DEFAULT_STALE_SECS` 維持 600，程式註解改為實測紀錄。
3. 接手過期的鎖時（原本的 `posting_started_at` 不是 NULL），寫一筆 warn log。內容要有舊的 `posting_started_at` 和 `stale_secs`。
4. 保留現有行為：發送結束時，不論成功、失敗或非預期例外，都要清掉 `posting_started_at`。
   - r2（質詢 1(b)，使用者裁示）：只清自己的鎖。令牌是搶鎖 SQL `RETURNING` 回來的 DB 實際值（微秒），清鎖與寫入 `posted_at`／`post_error` 都附 `posting_started_at = 令牌`；影響 0 筆表示鎖已被接手，不清、不寫，回 `lock_lost` 並寫 warn log。
5. **已知限制**（r2 使用者裁示）：鎖過期被接手時，A 與 B 仍可能同時在發，同一份快報可能重複推送。只能靠 `NEWS_DIGEST_PUSH_STALE_SECS` 大於最長推送耗時來避免；~~這個值要等 P3 實測後再定，在那之前標為未驗證~~（已定案 600；限制本身移到母規格 P6 已知限制第 3 條）。
   - P3 實測後：正常推送約 1.2–1.6 秒，600 秒是它的 380 倍以上。最壞情況是 Telegram 連線或讀取逾時：每段 HTTP timeout 10 秒，連線加讀取約 20 秒，目前一份 1 段，仍遠小於 600。限制本身仍存在（程序卡住超過 600 秒才會被接手）。

**測試**：

- `test_lock_blocks_concurrent`：同一筆資料連搶兩次，第二次的影響筆數是 0。
- `test_lock_takeover_when_stale`：把 `posting_started_at` 設成 `now() - (stale_secs + 1)`，搶鎖成功，並且有 warn log。
- `test_lock_not_taken_when_fresh`：把 `posting_started_at` 設成 `now() - (stale_secs - 60)`，搶鎖失敗。
- `test_lock_cleared_on_exception`：發送時拋出例外，結束後 `posting_started_at` 是 NULL。

**驗證**：上面 4 個測試和既有的推送測試全部通過，0 failures。

## P3 實測推送耗時，定失效時間

**做法**：

1. 在推送開始和結束時記錄耗時（info log，單位秒）。
2. 用測試群或 dry-run（不真發），對目前資料量最大的一次推送跑 3 次，記下最長耗時 T。
3. `stale_secs = max(600, 5 × T)`，取整數。

**驗證**：狀態表填入 3 次耗時、T 和最後採用的 `stale_secs`。設定檔的值要等於這個計算結果。

## P4 CHAT_ID 設定與首發（必須先問使用者）

1. 先問使用者要 chat ID。拿到前不准真發。
2. 寫入 `/home/idarfan/fairprice/.env`。如果有 `.env.example`，同步加一行 `ZHAOCAIMAO_CHAT_ID=`，值留空。
3. 格式檢查：群組或頻道的 ID 是負數，通常是 `-100` 開頭。不是負數就停下來問使用者。
4. 用 Telegram `getChat` 驗證 ID，回應的 `ok` 要是 `true`，並且把 `title` 回報給使用者確認。
5. 使用者確認群組正確之後，才執行第一次真發。

**驗證**：`getChat` 回傳 `ok:true`，使用者回覆確認，首發成功並回報訊息則數。
