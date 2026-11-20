# 規格：到價通知 → 招財貓新聞快報（watchlist-news-digest）

## 執行狀態表（每階段驗證通過即 patch 本表；接續 session 只讀本表＋進行中階段）

| 階段 | 內容 | 狀態 | 驗證證據（指令／輸出摘要） | 審查 |
|---|---|---|---|---|
| P0 | 偵察既有程式，填「實測紀錄」 | ✅ | 實測紀錄四項＋cache store 補充已填（含路徑）。原驗證 9223 未過 → 依修補 01（改用 9222、沿用 cdp_helper、admin 清單、TelegramService 加新方法、檔案旗標）與修補 02（分支、規格入版控、`/usr/bin/curl`、P5 先補特性測試）重跑：分支 `feature/watchlist-news-digest`（自名人堂 P4.1 `4461201` 開出）；規格 commit `7331fae`；`/usr/bin/curl -s http://127.0.0.1:9222/json/version \| python3 -c …` → `P0 OK`（Chrome/157.0.8103.51）。 | 異端審查官表示: VERDICT: PASS（verdict-watchlist-news-digest-P0-r1.md；附註 1：`cdp_available?` 實為 :551–557，P1 回填時更正） |
| P1 | Python sidecar：報價頁新聞清單 | ✅ | `lib/marketwatch_scrapers/quote_news_scraper.py`（`sys.path` 引用 `cdp_helper`：`get_target` 自開分頁＋`activate_target`／`cdp_navigate`／`cdp_eval`／`close_owned_tabs`；MarketWatch 不適用 `prepare_page`）。依 stock→fund→etf 嘗試；`/search` 或標題 Page Not Found 判定該類型不存在；無時間戳卡片（dianomi 贊助廣告位）不列入、計 `skipped`。r2（修補 03）：`source` 改 author→provider；頂層 status 依 A 判定；sidecar 總時限 200 秒、eval≤5 秒、navigate≤30 秒、逐檔處理。規格驗證：`--tickers TSM,UMC,SQQQ` → exit 0、`status=success`、`P1 OK`、整批 13.8 秒（TSM 4.0／UMC 3.5／SQQQ 4.6 秒；39／40／40 則；SQQQ `/fund/sqqq`）；`source` 為空（補位前）TSM 3（皆 marketwatch.com）／UMC 0／SQQQ 0，補位後皆 0；`ZZZZQ` → `{"status":"error",…,"error":"all tickers failed"}`、exit 0、7.8 秒；`TSM,ZZZZQ` → `partial`；Chrome 分頁數前後皆 1。unittest 17 例 OK（舊程式 10 例不過）。timeout 240（見硬規則 2）。commit `35ae59d`。 | 異端審查官表示: VERDICT: PASS（verdict-watchlist-news-digest-P1-r2.md；r1 FAIL：Other Sources 的 source 全空，修補 03 後修正。質詢 1：硬規則 2 第 5 點調和 B4 與 A 的寫法，下次 request 揭露） |
| P2 | Rails 選稿＋Markdown 服務 | ✅ | Service 名稱維持 `app/services/news_digest_service.rb`（`NewsDigestService`，回傳 `Result(status, markdown, tickers, error)`）；sidecar 呼叫另立 `app/services/marketwatch_quote_news_fetcher.rb`（CDP 9222 預檢 → `ScraperSlots` → `TimedCapture` 240 秒 → JSON → status 白名單；不用 `NewsDigest::` 命名空間，避免與 P4 的 `NewsDigest` model 衝突）。`bundle exec rspec spec/services/news_digest_service_spec.rb spec/services/marketwatch_quote_news_fetcher_spec.rb` → 22 passed（規格 9 情境＋修補 03 A／C＋清單、使用者、fetcher 白名單／逾時／非 JSON／CDP 離線）。實跑 `NewsDigestService.new.call`（正式庫 admin 清單＋真 sidecar，唯讀）→ success、TSM／UMC／SQQQ、19 秒，TSM 首則 `11/11 13:29`。完整 rspec 1770 examples 0 failures；rubocop 無違規。commit `764ce10`。**修補 04 補強**：`## 代號` 後空一行；標題 `\ [ ]` 加 `\`、網址 `( )`→`%28 %29`；新增 4 例（kramdown 渲染 blockquote 只含來源說明、h2＝代號數；`Nvidia [NVDA] beats (again)` 渲染後 `<a>` 文字逐字相同、href 括號編碼；反斜線標題）→ P2 兩支 spec 26 passed；實跑 blockquote 1（來源說明）、h2 TSM／UMC／SQQQ；完整 rspec 1774 passed。 | 異端審查官表示: VERDICT: PASS（verdict-watchlist-news-digest-P2-r1.md；質詢 1：「區塊之間空一行」P4 前須 patch 規格並經使用者確認；質詢 2：P5 fixture 加含 `]` 的標題；質詢 3：P4 create 須 `include CdpPrecheckable` 並有 request spec） |
| P3 | 美股交易日曆資料表＋爬取時段判斷 | ✅ | migration `20261115120000_create_market_holidays`（`date` unique、`kind` check closed／early_close）已 `db:migrate` 至 `fairprice_production`；`app/models/market_holiday.rb`；`db/seeds/market_holidays.rb`（照抄規格日期，頂端註明每年 12 月人工更新，`upsert_all unique_by: :date`）跑兩次 → `bin/rails runner 'p MarketHoliday.count'` 輸出 34；`app/services/market_calendar.rb`（America/New_York、PRE_OPEN_MINUTES 預設 90 可由 ENV 覆寫、過期年份 → 不開市＋檔案旗標 `tmp/state/market_calendar_stale_alert_{year}` 每年通知一次）。新 migration 後依使用者執行 `setup-fp-test.sh`，測試庫 datdba 與 49 張表擁有者皆 fp_test。`bundle exec rspec spec/services/market_calendar_spec.rb` → 19 passed（規格 9 項＋修補 01 兩次只通知 1 次＋seed 34 筆等）；突變測試（忽略 early_close、拿掉旗標檢查）→ 5 敗，還原後全綠。完整 rspec 1793 passed。`schema.rb` diff 757 行皆為 Rails 8.1.4.1 欄位排序改變，逐表排序比對後實際差異只有新增 `market_holidays` 與版本號。commit `8be171f`。**質詢 1 裁示 (b)＋退避補強**：發送成功才建正式旗標；失敗寫 `.last_attempt`（內容為嘗試時刻），未滿 1 小時不重送只記 log；新增 3 例＋改 1 例（舊程式 4 敗）→ `market_calendar_spec` 22 passed。 | 異端審查官表示: VERDICT: PASS（verdict-watchlist-news-digest-P3-r1.md；質詢 1：過期通知旗標建立時機待使用者裁示 (a) 維持／(b) 發送成功才建立；質詢 2：P7 PR 說明須註明 schema.rb 衝突時以 `bin/rails db:schema:dump` 重新產生，不手動合併） |
| P4 | 資料表＋隱性頁面＋入口按鈕 | ✅ | migration `20261115130000_create_news_digests`（`trading_date` unique、`markdown`、`tickers` jsonb、`generated_at` index、`posted_at`、`post_error`）已 `db:migrate` 至 `fairprice_production`，`fp_test` 經 `setup-fp-test.sh` 重建（50 張表）；`app/models/news_digest.rb`（`current_trading_date` 以美東日期、`for_today`、`recent`）；路由掛在 `/watchlist/news_digests`（index／show／create，`publish` 路由先佔位、action 於 P5 實作）；`NewsDigestsController` `include CdpPrecheckable`、非 admin 一律 404；create 依序擋：非爬取時段（後端也擋）→ 今日已有 → CDP 9222 不在線 → service error，全通過才寫入；Markdown 以 kramdown GFM＋SafeListSanitizer 渲染（`NewsDigestHtml`，連結加 `rel=noopener noreferrer`）；「立即產生」掛 `submit-once` behavior（vitest 3 例）；`/watchlist` 頁首「📰 新聞快報」只對 admin 顯示。request spec 13 例全綠；突變測試（拿掉 CDP 預檢、拿掉 `require_admin!`）各有對應案例轉紅；完整 rspec 1809 examples, 0 failures；rubocop 無違規。重啟後實頁：assets 4 檔 200、入口按鈕連結正確、表格 9 列不變、非爬取時段按鈕 disabled 並顯示「下次可爬取：11/16 08:00 美東／11/16 21:00 台北」（證據 `~/fairprice-review/evidence/watchlist-news-digest-P4/`）。commit `a13e243`。 | 異端審查官表示: VERDICT: PASS（verdict-watchlist-news-digest-P4-r1.md；質詢 1：create 的競態處理必須在 P6 之前修正並補 spec；質詢 2：4a 回填實際寫法）。r2 PASS（verdict-watchlist-news-digest-P4-r2.md；質詢 1 以 `NewsDigest.create_or_fetch_today!` 修正，commit `021f1b2`；質詢 2 回填於 `b95d475`；附註：手動產生但未推送的那一天，排程不會補推，若需要補推在 P6 決定；正式站重啟後的實頁驗證併入 P7） |
| P5 | Telegram 推送招財貓頻道 | ✅ | 實作 `87777b4`（特性測試）→ `4d3a345`（主體）→ `e3b92be`（令牌鎖、例外保底）→ `78901ce`（按鈕樣式）→ `f6f5286`（耗時 log、600 定案）；修正規格 `zhaocaimao_push_fix_spec.md` P0–P4 已併入本階段（見下方逐條）。**逐條驗收**：(1) 轉換 fixture：`news_digest_telegram_format_spec.rb` 11 例（fixture 逐字、`&<>`／href `"` escape、`Nvidia [NVDA] beats (again)` 的 `<a>` 文字逐字相同、`]`／`\` 標題、先 escape 再轉標記、切段 7 例含 40 檔 > 3900）。(2) TelegramService：`87777b4` 在未改動程式上補 `send_message` 特性測試 5 例（成功 true、HTTP 400 false、ReadTimeout／SocketError false、`parse_mode: "HTML"`、`chat_id:` 覆寫）；`4d3a345` 加 `send_message_detailed` 後同檔全綠（成功／失敗／非 JSON／delivery_unknown 兩組）。(3) request spec 必交 5 項：`news_digests_spec.rb:129`（POST 寫 posted_at）、`:147`（已推送過）、`:156`（另一請求推送中）、`:165`（CHAT_ID 未設定、不搶佔）、`:176`（失敗寫 post_error、show 顯示原因）；第 2 段失敗文案在 `news_digest_publisher_spec.rb:72`。四支相關 spec 72 examples, 0 failures；全套 1875 passed（11/19）。(4) show 頁按鈕：`p4-before-publish.png`（橘色「推送到招財貓」）。(5) 首發（使用者 11/15 同意、11/19 21:49）：digest 5，log `推送開始 segments=1`→`推送結束 status=posted elapsed_secs=1.974`，提示「已推送到招財貓（1 段）」（`p4-after-publish.png`），`p5-posted-label.png` 綠底「已推送 11/19 21:49」、無推送按鈕。(6) 重送防護（11/19 22:09，直接 POST publish）：提示「未推送：已推送過」（`p5-repost-rejected.png`），10 ms 結束，log 無「推送開始」，`posted_at` 不變，Telegram 未被呼叫。(7) 失效時間：首發 1.974 秒 vs P3 1.367／1.125／1.195（整段 1.559／1.227／1.221），`NEWS_DIGEST_PUSH_STALE_SECS` 定案 600。(8) 修正規格審查：P0–P2 r1 PASS `e01a340`、r2 PASS `c14c0f5`；P3 PASS `ce6f4fa`；P4 PASS `68f602e`。(9) 群組畫面（使用者於 **11/19 22:27** 截圖，涵蓋 21:49 首發後到 22:27 為止）：`p5_evidence_tg_head.png`：OhmyBot「🐱 招財貓新聞快報｜2026-11-19 21:49」開頭，TSM 3 則、UMC 開始，與 digest 5 內容一致；`p5_evidence_tg_tail.png`：群組最底部，最後一則是 **22:01 的歐歐盤前報告**（pm2 `ouou-pre-market` → `bin/ouou-pre-market.sh` → `ouou:pre_market`；`~/.pm2/logs/ouou-pre-market-out.log`「啟動：紐約時間 09:00（EST）」＝台北 22:00、「✅ 歐歐盤前報告已發送」），內容為報價與「📅 近期財報」，**非 news digest**，也不是快報的分段（快報只有 1 段，`segments=1`）。21:49 到 22:27 之間群組沒有第二份快報，與 (6) 伺服器端證據相符。截圖皆在 `~/fairprice-review/evidence/watchlist-news-digest-P5/`。(10) `message_id`（r1 問題 1）：首發當時 publisher 只把 `message_ids` 放在回傳值，首發的 id 沒有留下、事後無法查回 → **2026-11-19 經使用者裁示放寬**，以 (5)(6)(9) 的群組截圖＋log＋DB 代替，缺的 id 由 P6 驗收「第一次實機排程推送 log 須含 message_ids 並與群組對得上」補上。r2 修正：`推送結束` log 加上 `message_ids=[…]`（只印 id，不印 chat_id 與內容；結果不明的段以 `?` 佔位並註明「第 N 段結果不明」），`Result` 新增 `unknown_segment`，失敗與 `lock_lost` 也回傳已送出的 id；spec 新增 3 例（log 不含 chat_id／內容、第 2 段確定未送出只列第 1 段 id、第 2 段逾時以 `?` 標出），改 2 例，`news_digest_publisher_spec.rb` 與相關四支 spec 75 examples, 0 failures；突變（拿掉 `?` 佔位）→ 逾時那例轉紅，還原全綠。 | 異端審查官表示: VERDICT: FAIL（verdict-watchlist-news-digest-P5-r1.md；問題 1：首發沒有 `message_id`，(a) log 加 message_ids、(b) 使用者裁示 b1 放寬）。r2 PASS（verdict-watchlist-news-digest-P5-r2.md；修正於 `07e1b57`；附註：P6 實機驗收條「推送成功 message_id=…」實作時改以 P5 的「推送結束 status=posted … message_ids=[…]」為準並 patch；P6 第一次實機排程推送前必須重啟 `fairprice-rails`，需使用者同意） |
| P6 | pm2 排程（依美東時間、休市不爬） | ✅ | (1) `NewsDigestScheduledRun`＋`rake news_digest:run`＋`bin/news-digest-run.sh`＋`ecosystem.config.cjs` 的 `news-digest-run`（cron `*/15 12-14 * * *` UTC＝台北 20:00–22:59；原文的台北時間字串已更正）。(2) `spec/tasks/news_digest_run_spec.rb` 8 passed：休市日、07:59 ET 略過且 sidecar 0 次；08:00 ET 產生並推送，stdout 有 `推送結束 status=posted … message_ids=[2705]`；連跑兩次第二次略過；手動未推送不補推；sidecar error 時 exit 1 且不寫入；created: false 略過不推；推送失敗 exit 1。(3) 突變：拿掉 crawl_allowed、拿掉 for_today、拿掉 created 判斷，各自有案例轉紅（拿掉 stdout 同步時 8 例全紅）。(4) 實機（時段外）：11/20 16:30 台北跑 `bash bin/news-digest-run.sh` → `[news_digest:run] 非爬取時段，略過`，exit 0。(5) 已知限制三條維持並記錄理由；不補推；log 驗收條改 P5 格式（皆 2026-11-20 使用者裁示）。**缺**：pm2 註冊與實機排程推送（`pm2 list`、首推 log 的 message_ids 與群組截圖逐段對照）。使用者裁示等 PASS 後再上線。 | 異端審查官表示: VERDICT: PASS（verdict-watchlist-news-digest-P6-r1.md，r1；附註：上線當天補驗請求附 `pm2 list`、首推 log 原文、群組截圖逐段對照，並比對首次觸發的台北時間落在 20:00–22:59 以證實 pm2 daemon 為 UTC）。r2 上線補驗 PASS（verdict-watchlist-news-digest-P6-r2.md）：2026-11-20 17:36 上線；21:00:54 首次排程推送 `digest=6 推送結束 status=posted elapsed_secs=1.618 message_ids=[222]`，群組訊息連結 `t.me/c/3595186894/222`、截圖 `evidence/watchlist-news-digest-P6/p6_tg_head.png`／`p6_tg_tail.png` 逐段對照相符；觸發全落在台北 20:04–21:45（證實 UTC）；附註：20:00 觸發延到 20:04:46，美東 08:00 準時性列 P7 觀察 |
| P7 | 端對端驗收 | ⬜ | | |

狀態：⬜ 未開始／🔄 進行中／✅ 通過／❌ 卡關（附原因）。審查欄由異端審查官填寫，未填不得進下一階段。

---

## 目標

讀 `/watchlist` 到價通知清單**前 3 檔**（依頁面拖曳排序），抓 MarketWatch 報價頁的相關新聞，每檔 3 篇，產生 Markdown 快報，推送到 Telegram「招財貓」頻道。

## 硬規則

1. **隱性掛載**：不加 sidebar 項目。路由巢狀在既有 watchlist 下面，唯一入口是 `/watchlist` 頁首的一顆小按鈕「📰 新聞快報」。這是使用者明確要求，取代「新功能須加 sidebar」的通則；「必須有入口」的通則仍然適用。
2. **語言分工**：瀏覽器爬取只用 Python sidecar，以 `lib/barchart_scrapers/cdp_helper.py`（`prepare_page`／`cdp_navigate`／`cdp_eval`／`close_owned_tabs`）直連 CDP **9222**，不用 Playwright。其他部分（讀 watchlist、選稿、Markdown、推送、排程觸發）都用 Ruby/Rails。
   - Rails 端呼叫模式比照 `app/services/barchart_scraper_service.rb:605–657` `run_scraper`：`["python3", 腳本, *args]`、`chdir: Rails.root`、`ScraperSlots.with_slot`、`TimedCapture.call(*cmd, timeout: 240)`（P1 實測回填：3 檔正常 14 秒、不存在代號 8 秒；最壞情況＝頁面載入但既無卡片也非「不存在」頁，每類型等滿 `CARDS_WAIT_S` 20 秒，3 檔×3 類型約 210 秒，120 秒會整批被砍、已成功的代號也一起遺失，故取 240）、stdout `JSON.parse` 後依 `status` 白名單（success／partial／error）。
   - 呼叫前用與 `BarchartScraperService#cdp_available?`（:551–557）相同的判斷：GET `http://127.0.0.1:9222/json/version`，2xx 才往下；否則不啟動 sidecar，記 log「CDP 9222 不在線」。
   - 9223 cdp-relay 已不存在，禁止重建或引用。
   - **sidecar 自身時限**（修補 03 B；以下數值皆為**推估值，未驗證**）：
     1. 整批總時限 200 秒（比 Rails `TimedCapture` 的 240 秒短）。用完時，目前與之後的代號標 `{"error":"time_budget_exceeded"}`，照樣輸出 JSON 並 exit 0，已抓到的代號不會因外層硬砍而遺失；`TimedCapture` 只當最後的安全網。
     2. 每次 `cdp_eval` 的 timeout＝min(剩餘時間, 5 秒)；`cdp_navigate` 也要受限，取 min(剩餘時間, 30 秒)（`cdp_navigate` 沒有 timeout 參數，以 `asyncio.wait_for` 包住，不修改共用的 `cdp_helper.py`）。
     3. 依清單排序逐檔處理，不得平行處理，確保時限用完時被犧牲的是排序較後的代號。
     4. P1 驗證證據附每檔實際耗時與整批總耗時；正常情況單檔超過 40 秒時回報使用者再調整，不得自行改數字。
     5. 結束前一律輸出 JSON 並 exit 0；只有 CDP 連不上或全部代號失敗時，才用頂層 `error` 表示（定義見 P1）。
3. **MarketWatch 資料只能解析 DOM 取得**，禁止呼叫 MarketWatch／Dow Jones 的任何內部 API。sidecar 只關閉自己開的分頁，不可關閉使用者的 Chrome。
4. **watchlist 直接讀 DB**，不爬 fairprice-ohmy.com 自己的頁面：`User.find_by!(email: ENV.fetch("NEWS_DIGEST_USER_EMAIL", "mr.idarfan@gmail.com")).price_alerts.order(:position, :id)`，`symbol` 去重後取前 N（包含 `active=false` 已觸發者）。
4a. **權限**：新聞快報所有頁面與動作限 admin（沿用既有 admin 判斷方式，P4 回填實際寫法）；非 admin 一律回 404。
   - P4 回填：`NewsDigestsController` 用 `before_action :require_admin!`，內容為 `head :not_found unless current_user&.admin?`，與 `Admin::UsersController#require_admin!`（`app/controllers/admin/users_controller.rb:44–45`）相同。`/watchlist` 頁首的「📰 新聞快報」入口按鈕只對 admin 顯示（頁面對非 admin 本來就是 404，顯示按鈕只會帶到 404）。
4b. **分支**：`feature/watchlist-news-digest` 從名人堂 P4.1 分支開出（不從 main）。不得改動名人堂相關檔案。合併順序：P4.1 先合併 main → 本分支 rebase → 發 PR；P7 通過前不合併。規格檔納入版控，每次 patch 狀態表都要 commit。
5. **不做摘要、不讀文章內文**：每則新聞只列標題原文（不翻譯）、來源、時間、連結。sidecar 不得開啟文章頁。
6. 新增的 controller 連接新 service 時，**request spec 是必交項目**，涵蓋 route → controller → service 的完整 HTTP 路徑。
7. 「完成」需要端對端證據（P7）。只有單元測試數字不算完成。
8. **只在爬取時段爬取**：爬取時段＝美股交易日，美東時間從開盤前 90 分鐘（08:00）到當日收盤。自動排程與「立即產生」按鈕都要先過 `MarketCalendar.crawl_allowed?`（P3）。判斷不通過時，不得啟動 sidecar。P1 開發驗證時手動直接執行 sidecar，不受此限。

## 已實測事實（2026-11-12，內建瀏覽器，已登入）

- **報價頁網址**：`https://www.marketwatch.com/investing/{stock|fund|etf}/{ticker 小寫}`。
  - TSM、UMC 在 `stock`，SQQQ 在 `fund`（`stock/sqqq` 未驗證）。
  - 依 stock → fund → etf 順序嘗試，條件是頁面存在 `.element--article`。
- **新聞卡片**：每則 `div.element--article`。
  - 時間：`data-timestamp`（epoch ms）。
  - 標題連結：`.article__headline a`，`href` 要去掉 `?` 之後的部分。
  - 美東時間：`.article__timestamp[data-est]`。
  - 來源：`.article__author`，去掉開頭的 `by `／`on `。
  - 同一篇可能重複出現在多個區塊，要以 URL 去重。
- **區塊**：
  - 頁面「News from Dow Jones」區塊實測出現的網域：marketwatch.com、wsj.com、barrons.com、investors.com。以這四個網域判定 Dow Jones 優先。
  - Other Sources 包括 tipranks、zacks、gurufocus、fool、benzinga 等。
  - UMC、SQQQ 的 Dow Jones 區塊常是數個月前的舊聞，所以需要時間窗過濾。
- **watchlist 頁 DOM**（P0 確認 DB 欄位用）：每列 `tr[data-alert-id]`，代號在 `td[data-ownership-symbol]`。2026-11-12 的前 3 檔是 TSM、UMC、SQQQ。

---

## P0 偵察

找出以下項目，填入下方「實測紀錄」。必須附檔案路徑，禁止憑命名猜測。

1. `/watchlist` 的 controller、model、資料表，以及排序欄位（拖曳排序存在哪一欄）。用 `bin/rails routes | grep -i watchlist` 起手。
2. 到價通知目前發送 Telegram 的 service 路徑、方法簽名、token 和 chat id 從哪個 ENV 讀取。
3. Rails 呼叫 Python sidecar 的既有寫法，參考 `BarchartScraperService#fetch_pmcc_short_calls`：包括 Python 執行檔路徑、CDP 位址、timeout、如何解析 stdout JSON。
4. CDP 9222 目前是否在線：`/usr/bin/curl -s http://127.0.0.1:9222/json/version`；並記下 `cdp_available?` 與 cdp_helper 的實際路徑。

**驗證**：實測紀錄四項都有路徑或指令輸出，且 `/usr/bin/curl` 回傳含 `Browser` 欄位的 JSON（修補 02：規格內所有 `curl` 一律寫 `/usr/bin/curl`，避免被 rtk 改寫輸出）：
```bash
git checkout -b feature/watchlist-news-digest   # 從目前所在的名人堂 P4.1 分支開
git add watchlist-news-digest.md && git commit -m "spec: watchlist-news-digest (P0 done)"
/usr/bin/curl -s http://127.0.0.1:9222/json/version | python3 -c "import json,sys;assert 'Browser' in json.load(sys.stdin);print('P0 OK')"
```

### 實測紀錄（P0 填）
| 項目 | 結果 |
|---|---|
| watchlist model／表／排序欄 | 路由 `config/routes.rb:122` `resources :watchlist_alerts, path: :watchlist, controller: :stock_alerts, except: [:show]`（collection `reorder`；member `toggle`、`toggle_condition`）。controller `app/controllers/stock_alerts_controller.rb:7` `current_user.price_alerts.order(:position, :id)`；拖曳排序 `reorder`（:50–55）寫 `position`。model `app/models/price_alert.rb`（`belongs_to :user`、`before_create :set_position`＝該使用者最大 position＋1）。表 `price_alerts`（`db/schema.rb:666`）：`symbol`、`position integer default 0`、`active`、`triggered_at`、`user_id`…，`position` 有索引。**每個使用者各自一份**：正式庫 users 6、只有 user_id=3（admin）有 9 筆；前 3 檔 TSM(pos 0)、UMC(1)、SQQQ(2, active=false 已觸發)，與規格實測一致。 |
| Telegram service／ENV | `app/services/telegram_service.rb`：`TelegramService.new(chat_id: nil)`，讀 `ENV["TELEGRAM_BOT_TOKEN"]`、`ENV["TELEGRAM_CHAT_ID"]`（`chat_id:` 可覆寫）；`#send_message(text)` POST `sendMessage`，固定 `parse_mode: "HTML"`、timeout 10 秒，**回傳 true/false**（不回 `message_id`、不支援 `disable_web_page_preview`、不切段）。到價通知呼叫端：`app/services/stock_price_checker.rb:8,58–70`（`StockPriceChecker#send_notification`），由 `lib/tasks/stock_alerts.rake:6` 執行；`market_open?`（:36–43）只判斷週末＋美東 09:30–16:00，**不含假日**。 |
| sidecar 呼叫模式 | Rails：`app/services/barchart_scraper_service.rb:605–657` `run_scraper(type, extra_args:, timeout:)`：`cmd = ["python3", "lib/barchart_scrapers/#{type}_scraper.py", symbol, *extra_args]`（`/usr/bin/python3` 3.12.3，非 venv），`chdir: Rails.root`；先取 `ScraperSlots.with_slot` 全站名額；有時限的 type 經 `TimedCapture.call(*cmd, timeout:)`（`app/services/timed_capture.rb`，子程序開獨立 process group，逾時 TERM→5 秒→KILL），時限表 `SCRAPER_TIMEOUTS_S`（:31），不在表上不設時限；stdout `JSON.parse`，依 `status` 白名單（success／partial／…，其餘原樣上拋）；exit 非 0 取 stderr。Python：`lib/barchart_scrapers/cdp_helper.py`（`CDP_BASE = "http://127.0.0.1:9222"`，直接走 WebSocket，未使用 Playwright；自開分頁、只關自己開的分頁 `close_owned_tabs`）。`pmcc_short_call_scraper.py:41` 由 `cdp_helper` 匯入 `prepare_page`／`cdp_eval`／`cdp_navigate`。 |
| CDP 9222 狀態／cdp_available? 路徑 | `cdp_available?`：`app/services/barchart_scraper_service.rb:551–557`（GET `http://127.0.0.1:9222/json/version`）；cdp_helper：`lib/barchart_scrapers/cdp_helper.py:19`（`CDP_BASE`）。9222 → HTTP 200 `Browser: Chrome/157.0.8103.51`（`chrome-cdp-keeper`→`~/chrome-cdp-keeper/ports/9222.sh`）。9223 → HTTP 000 無回應，`ss -tlnp` 無監聽、`pm2 jlist` 無 `cdp-relay`、repo 程式碼無 9223 引用（**依修補 01 改用 9222**）。9224 → 200 同版本（Playwright MCP 用，非爬蟲）。 |
| 補充：cache store（P3 用） | development `:memory_store`（`ActiveSupport::Cache::MemoryStore`，只活在單一程序內）；production `[:file_store, "tmp/cache/"]`。pm2 啟動的 rake 每次都是新程序 → 依修補 01，P3 年度過期通知改用檔案旗標 `tmp/state/`。 |

## P1 sidecar：報價頁新聞清單

檔案：`lib/marketwatch_scrapers/quote_news_scraper.py`。以 `sys.path` 引用 `lib/barchart_scrapers/cdp_helper.py`，不得複製一份。只關自己開的分頁。
MarketWatch 不適用 `prepare_page`（`cdp_helper.py:246` 網址寫死為 Barchart），改用 `get_target`＋`activate_target`＋`cdp_navigate`，分頁管理機制相同。（修補 03）

- 輸入：`--tickers TSM,UMC,SQQQ --mode list`
- 輸出到 stdout，只能有單一 JSON：
  ```json
  {"status":"success", "elapsed_s":13.8,
   "results":{"TSM":{"quote_url":"...","items":[{"title":"","url":"","ts":0,"source":"","host":""}],"skipped":0,"elapsed_s":4.0},
              "XXX":{"error":"not_found","elapsed_s":6.2}},
   "error":"..."}
  ```
  （`error` 只在頂層 status＝error 時出現；`skipped`＝無時間戳而略過的卡片數，實測為 dianomi 贊助廣告位；`elapsed_s` 為耗時秒數，供時限驗證用。）
- `source`：依序取 `.article__author` → `.article__provider`，兩者都去掉開頭的 `by `／`on `（不分大小寫）並 trim；兩者皆無時為空字串，由 P2 以 `host` 補位。（修補 03）
- **頂層 `status` 定義**（修補 03 A）：
  - 「失敗」＝代號結果帶 `error` 鍵（`not_found`、`time_budget_exceeded`、抓取例外）。抓取成功但 `items` 為空**不算失敗**。
  - `success`：全部代號都沒有 `error`。
  - `partial`：至少一檔成功，且至少一檔失敗。
  - `error`：CDP 連不上，或全部代號都失敗；全部失敗時附 `"error": "all tickers failed"`。
  - 收到 `error` 時 P2／P4／P6 的處理見各階段。
- 每檔回傳頁面上的全部卡片（已去重），不在 sidecar 內選稿。

**驗證**（一律以 P0 查到的既有寫法執行 sidecar）：
```bash
python3 lib/marketwatch_scrapers/quote_news_scraper.py --tickers TSM,UMC,SQQQ --mode list > /tmp/mw.json
python3 -c "import json;d=json.load(open('/tmp/mw.json'));assert d['status']=='success';r=d['results'];assert all(len(r[t]['items'])>=3 for t in ['TSM','UMC','SQQQ']);assert '/fund/sqqq' in r['SQQQ']['quote_url'];assert all(i['title'] and i['url'].startswith('http') and i['ts']>0 for t in r for i in r[t]['items']);print('P1 OK')"
```
另外跑一個不存在的代號（例如 `ZZZZQ`），必須輸出 `error`，且 exit code 為 0。
`python3 -m unittest lib/marketwatch_scrapers/test_quote_news_scraper.py` 全綠，至少涵蓋（修補 03）：只有 `.article__provider` 的卡片 `source` 不為空；全部代號 `not_found` → `error`；全部代號 `items` 為空 → `success`；一檔成功、一檔逾時 → `partial`；eval 卡住時在總時限內結束並把剩下的代號標 `time_budget_exceeded`。
證據另附：每檔耗時與整批總耗時；每檔 `source` 為空的筆數（補位前）與補位後的筆數（必須為 0）。

## P2 Rails：選稿＋Markdown

Service：`app/services/news_digest_service.rb`。名稱可依既有慣例調整，調整後回填本表。

- **前 N 檔**：依 P0 找到的排序欄取前 `N`（預設 3）。不分「監控中／已觸發」，全部列入。同一代號有多筆通知時，去重後再取前 N。
- **選稿規則**（每檔 `per`，預設 3；時間窗 `days`，預設 7）：
  1. 丟棄 `ts` 早於現在減 `days` 天的文章。
  2. Dow Jones 網域的文章按時間新到舊排在前面，接著是其他來源按時間新到舊。取前 `per` 篇。
  3. 不足 `per` 篇就照實列出，不補舊聞。0 篇時顯示「近期無相關新聞」。
- 時間顯示一律轉成台北時間，格式 `MM/DD HH:MM`。
- **來源補位**（修補 03 C）：sidecar 回傳的 `source` 為空時，用 `host` 補上並去掉開頭的 `www.`（例 `www.tipranks.com` → `tipranks.com`）。
- **sidecar 頂層 status 的處理**（修補 03 A）：
  - `error`：不產生快報，也不寫入 `news_digests`；把錯誤原因回傳給呼叫端（P4 顯示、P6 記 log）。
  - `partial`：照常產生快報。失敗的代號依 `error` 類型顯示：`time_budget_exceeded` →「⚠️ 逾時未取得」，其他 →「⚠️ 抓取失敗」。
- 「現在」一律由參數注入（預設 `Time.current`），以便測試使用固定時間。
- **Markdown 格式**（固定）：

```
# 🐱 招財貓新聞快報｜YYYY-MM-DD HH:MM

> 來源：到價通知清單前 N 檔 × MarketWatch 相關新聞（台北時間）

## TSM

1. **[標題原文](url)**
   - 來源｜MM/DD HH:MM

## UMC

1. **[標題原文](url)**
   - 來源｜MM/DD HH:MM

_僅供參考，不構成投資建議_
```

> 標題列、來源說明、每檔段落、免責聲明之間各空一行。不空行時，kramdown 會把 `##` 以後的內容全部吞進引言框（P2 審查實測）。P5 的 fixture 以空行版為準。（修補 04）

- **標題與網址跳脫**（修補 04）：標題中的 `\`、`[`、`]` 各自前面加 `\`；網址中的 `(`、`)` 改成 `%28`、`%29`。（標題含 `]` 時，Markdown 的 `[標題](url)` 連結語法本身就會斷掉，所以從 P2 產生 Markdown 時就處理；P5 的還原規則見 P5。）

**驗證**：`bundle exec rspec spec/services/news_digest_service_spec.rb` 全綠。至少涵蓋以下情境：
- 過期文章被丟棄
- Dow Jones 優先
- 同 URL 去重
- 同代號多筆通知去重
- 不足 per 篇
- 0 篇
- 單一代號回 error 時其他代號照常輸出
- 時區轉換：用固定 fixture，`ts=1794374940000` 必須顯示為 `11/11 13:29`
- 標題與 sidecar 回傳的 `title` 逐字相同（不翻譯、不截斷）；每則新聞只有「標題連結」與「來源｜時間」兩行
- 用 kramdown 渲染產出的 Markdown：`<blockquote>` 只能包含來源說明那一行，`<h2>` 數量必須等於代號數（修補 04）
- 標題 `Nvidia [NVDA] beats (again)`：kramdown 渲染後 `<a>` 的文字逐字等於原標題（修補 04）

## P3 美股交易日曆資料表＋爬取時段判斷

- **Migration** `market_holidays`：
  - 欄位：`date:date unique`、`name:string`、`kind:string`（`closed`／`early_close`）、`close_time:string null`（early_close 時填 `"13:00"`，美東時間）
- **Seed** `db/seeds/market_holidays.rb`：資料來源是 NYSE 官方頁 https://www.nyse.com/markets/hours-calendars（2026-11-12 擷取），照抄下表，不得自行推算。
  - `closed`：
    - 2026：01-01、01-19、02-16、04-03、05-25、06-19、07-03、09-07、11-26、12-25
    - 2027：01-01、01-18、02-15、03-26、05-31、06-18、07-05、09-06、11-25、12-24
    - 2028：01-17、02-21、04-14、05-29、06-19、07-04、09-04、11-23、12-25（2028-01-01 為週六，不放假）
  - `early_close`（13:00 ET）：2026-11-27、2026-12-24、2027-11-26、2028-07-03、2028-11-24
  - seed 要可重跑：以 `date` 做 upsert。
- **`app/services/market_calendar.rb`**：一律用 `America/New_York` 時區，夏令時間由 ActiveSupport 處理，禁止寫死 UTC 偏移。
  - `trading_day?(date)`：週一到週五，而且不在 `closed` 名單。
  - `session(date)`：開盤 09:30；收盤 16:00，early_close 日為 13:00。
  - `open_now?(at = Time.current)`：交易日，而且時間落在 session 內。
  - `crawl_allowed?(at = Time.current)`：交易日，而且時間落在 `[開盤 − PRE_OPEN_MINUTES, 收盤)` 之間。`PRE_OPEN_MINUTES` 預設 90，可用 ENV `NEWS_DIGEST_PRE_OPEN_MINUTES` 覆寫。
  - `next_crawl_window(at)`：下一個可爬取的起始時刻，供頁面顯示用。
  - **資料過期警示**：查詢日期所在年份在表中沒有任何資料時，記 log warning，並經由既有 Telegram service 通知 admin，每個年份最多通知一次。用檔案旗標 `tmp/state/market_calendar_stale_alert_{year}` 記錄（存在即視為已通知；目錄不存在時自動建立）。不用 `Rails.cache`（development 是 memory_store，跨程序不保留）。此時一律判斷為不開市，寧可不爬。
    - **旗標建立時機與失敗退避**（P3 審查質詢 1，使用者裁示 (b)＋退避，2026-11-15）：**發送成功才建立**正式旗標 `market_calendar_stale_alert_{year}`。發送失敗（`send_message` 回 false，或 `TelegramService.new` 拋例外，例如沒有 `TELEGRAM_BOT_TOKEN`）時，寫入 `tmp/state/market_calendar_stale_alert_{year}.last_attempt`（內容為嘗試時刻），距上次嘗試未滿 1 小時不重送、只記 log；滿 1 小時才再試。成功時建立正式旗標並刪除 `.last_attempt`。無論成敗，判斷結果一律為不開市。
- 每年 12 月要人工更新下一年度的 seed。在本規格與 seed 檔頂端註明這一點。

**驗證**：`bundle exec rspec spec/services/market_calendar_spec.rb` 全綠，至少涵蓋：
- 2026-11-26 10:00 ET → false（感恩節）
- 2026-11-27 12:59 ET → true；13:00 ET → false（提早收盤）
- 2026-11-28 → false（週六）
- 2026-11-30 09:29 ET → false；09:30 ET → true
- 夏令時間：2027-03-15（EDT）10:00 ET → true，而且台北時間顯示為 22:00
- `crawl_allowed?`：2026-11-30 07:59 ET → false；08:00 ET → true
- `crawl_allowed?`：2026-11-27 12:59 ET → true；13:00 ET → false
- `crawl_allowed?`：2026-11-26 08:30 ET → false（休市日）
- 查詢 2029 年任一日 → false，並觸發過期警示
- 連續兩次查詢 2029 年，Telegram stub 只被呼叫 1 次（修補 01）
- 發送失敗時不建正式旗標、寫 `.last_attempt`；失敗後 59 分鐘再查不重送，61 分鐘再查會重送；重送成功後建立正式旗標並刪除 `.last_attempt`（P3 質詢 1 裁示）

`bin/rails runner 'p MarketHoliday.count'` 輸出 34（closed 29＋early_close 5）。

## P4 資料表＋隱性頁面

- **Migration** `news_digests`：
  - 欄位：`trading_date:date`（美東交易日）、`markdown:text`、`tickers:jsonb`、`generated_at:datetime`、`posted_at:datetime null`、`post_error:text null`
  - 索引：`generated_at`；`trading_date` 設 unique，確保同一交易日只產生一份（P6 冪等用）
- **路由**：巢狀在既有 watchlist 資源下，例如 `resources :news_digests, only: [:index, :show, :create]`，再加 member `post :publish`（action 本身在 P5 實作；P4 先只加路由）。實際寫法依 P0 查到的 watchlist 路由調整。
  - 最終路徑形如 `/watchlist/news_digests`。
- **頁面**（Phlex，沿用 watchlist 頁的版型元件）：
  - index：最近 30 筆，欄位為時間、代號、是否已推送。
  - show：Markdown 渲染結果。「推送到招財貓」按鈕在 P5 加入。
  - create：「立即產生」，呼叫 P2 service。執行時要顯示 loading，避免重複送出。
    - 不在爬取時段時，按鈕改為 disabled，並顯示「非爬取時段，下次可爬取：{美東時間}／{台北時間}」。後端也要擋，不能只靠前端。
    - 同一交易日已有快報時，改為顯示「查看今日快報」。
    - sidecar 頂層 status＝`error` 時不產生快報，在頁面上顯示錯誤原因（修補 03 A）。
    - 「立即產生」先套用既有的 `CdpPrecheckable`（`app/controllers/concerns/cdp_precheckable.rb`）。CDP 離線時直接擋下、不呼叫服務，頁面顯示「CDP 9222 不在線」。request spec 要涵蓋 CDP 離線的情況。（修補 04）
    - **同時寫入**（P4 r1 質詢 1，使用者裁示 r2 修正）：寫入一律走 `NewsDigest.create_or_fetch_today!(attrs, at:)`，回傳 `Outcome(digest, created)`。另一個寫入者（第二個分頁、P6 排程）在 service 執行期間先寫入時，回傳那一份；controller 導向它，提示「今日快報已產生」。P6 呼叫同一個方法，不另寫一份。
      - 只接住「trading_date 重複」：`RecordInvalid` 限 `e.record.errors.of_kind?(:trading_date, :taken)`，而且這是唯一一條錯誤；`RecordNotUnique` 限錯誤訊息含 `index_news_digests_on_trading_date`。其他驗證錯誤與其他 unique 違規（例如 `news_digests_pkey`）照樣丟出。
      - rescue 的位置：`create!` 包在 `transaction(requires_new: true)` 裡（外層已有 transaction 時是 savepoint），rescue 寫在方法層級、在這個 transaction 外面。PG 的語句失敗會中止所在的 transaction，savepoint 先回滾，rescue 裡重新查詢才不會丟 `PG::InFailedSqlTransaction`。
- **入口**：`/watchlist` 頁首加一顆小按鈕「📰 新聞快報」，連到 index。**不加 sidebar 項目。**

**驗證**：
- `bin/rails routes | grep news_digests` 顯示巢狀路徑。
- `grep -rl news_digest app/ | grep -iE 'sidebar|layout'` 無輸出，證明沒有加到 sidebar 或 layout。
- **request spec**（必交）：GET index 回 200；POST create 在爬取時段內會呼叫 service（stub sidecar）並 redirect 到 show；時段外（stub `MarketCalendar.crawl_allowed?` 為 false）不呼叫 service，並回傳提示；未登入時被擋；非 admin 登入回 404。
- **同時寫入**（P4 r2）：
  - request spec 兩例：stub service，並在 service 執行期間先寫入今日快報。一例走 `RecordInvalid` 分支；另一例 stub 掉 uniqueness 驗證，讓重複寫入真的打到 unique index，走 `RecordNotUnique` 分支。兩例都要導向今日快報（不是 500），而且資料表仍只有 1 筆。
  - model spec（`spec/models/news_digest_spec.rb`）直接呼叫 `create_or_fetch_today!`，兩個分支各自涵蓋：重複時回傳已存在的那份；重複之外還有其他錯誤時丟出；無關的驗證錯誤丟出；主鍵重複丟出 `RecordNotUnique`；呼叫端包在外層 transaction 裡時，rescue 後的重新查詢仍成功。
  - 突變測試：拿掉 `requires_new`、拿掉「唯一一條錯誤」、拿掉 index 名稱比對，各自要有對應案例轉紅。

## P5 Telegram 推送

- `app/services/telegram_service.rb`：**現有 `send_message` 不改**（到價通知仍用它）。新增 `send_message_detailed(text, disable_web_page_preview: true)`，同樣以 `parse_mode: "HTML"` POST `sendMessage`，回傳 `{ok: Boolean, message_id: Integer|nil, error: String|nil, delivery_unknown: Boolean}`。`delivery_unknown` 為 true 表示請求已送出但沒收到回應（`Net::ReadTimeout`、`Errno::ECONNRESET`、`EOFError`），訊息可能已送達；連線、TLS 交握、寫入階段的失敗與有收到 HTTP 回應的失敗都是 false（zhaocaimao_push_fix_spec.md P2 r2，質詢 3）。
- 頻道用 `TelegramService.new(chat_id: ENV.fetch("ZHAOCAIMAO_CHAT_ID"))`（頻道 id 或 `@頻道名`）。bot 必須是該頻道的管理員。
- 切段（≤ 3900 字）由新聞服務負責，逐段呼叫 `send_message_detailed`；任一段失敗即停止，並記錄 `post_error`。
- Markdown 轉成 Telegram HTML（`parse_mode: HTML`），規則：
  - 先對整行做 HTML escape，再轉換標記，順序不可顛倒；`href` 內的 `"` 要另外 escape。
  - 標題連結的文字：先把 P2 加的 `\[`、`\]`、`\\` 還原，再做 HTML escape（修補 04）。
  - `#`／`##` → `<b>`
  - `**[t](u)**` → `<b><a href="u">t</a></b>`
  - `>` 開頭 → `<i>`
  - `_文字_`（整行）→ `<i>`
  - `   - ` 子項 → `    • `
- 每段 ≤ 3900 字。`disable_web_page_preview: true`。訊息切段單位依序退回（zhaocaimao_push_fix_spec.md P1）：
  1. 代號區塊（代號標題＋其下全部新聞，含中間空行）整塊不超過上限 → 一則
  2. 區塊超過上限 → 在區塊內按段落切；第一則必含代號標題
  3. 單一段落仍超過上限 → 按行切
  任何一則訊息不得只含代號標題而無內容
- 成功時記錄 `posted_at`；失敗時記錄 `post_error`，頁面上要顯示失敗原因。
  - 頁面提示（`NewsDigestsController#publish`，2026-11-19 對照實際行為回填）：成功「已推送到招財貓（N 段）」；其他一律「未推送：<原因>」，原因即 `NewsDigestPublisher` 的 `error`：
    | 狀態 | 原因文案 | 呼叫 Telegram | 搶鎖 |
    |---|---|---|---|
    | `already_posted` | 已推送過 | 否 | 否 |
    | `not_configured` | `ZHAOCAIMAO_CHAT_ID 未設定，無法推送到招財貓頻道`；`TELEGRAM_BOT_TOKEN` 未設定時為 `TELEGRAM_BOT_TOKEN is not set，無法推送到招財貓頻道` | 否 | 否 |
    | `in_progress` | 推送進行中 | 否 | 搶不到 |
    | `failed` | `第 N/總段數 段起失敗（確定未送出｜結果不明，可能已送出），重推會從第 1 段重發：<Telegram 錯誤>` | 是 | 是 |
    | `lock_lost` | 推送鎖已被其他請求接手，本次結果未寫入（已送出的段落可能與對方重複） | 是 | 是（途中被接手） |
- 推送耗時 log（zhaocaimao_push_fix_spec.md P3）：發送前 info「推送開始 segments=N」，結束 info「推送結束 status=… elapsed_secs=… message_ids=[…]」（monotonic clock，秒，小數 3 位）；沒搶到鎖不記。
  - `message_ids`（P5 r1 問題 1(a)，2026-11-19 使用者附帶條件）：列出確定送出的各段 Telegram `message_id`，失敗或 `lock_lost` 時列出失敗前已送出的段（沒有就是 `[]`）。結果不明的段拿不到 id，以 `?` 佔位並註明段號，例如 `message_ids=[2705, ?] 第 2 段結果不明`，不得省略。log 只印 id，**不印 chat_id，也不印訊息內容**。
- **重複推送與連點**（2026-11-15 使用者裁示）：
  - 推送成功（`posted_at` 有值）後，show 頁不再顯示「推送到招財貓」，改顯示「已推送 MM/DD HH:MM」。後端 publish 也要拒絕執行，提示「已推送過」，不呼叫推送 service。用舊分頁或直接 POST 都不能重發。
  - 部分成功採簡單版：維持整份重發，不記錄段數。第 N 段失敗時，`post_error` 要寫明「第 N/總段數 段起失敗（確定未送出｜結果不明，可能已送出），重推會從第 1 段重發：<Telegram 錯誤>」，括號內依 `delivery_unknown` 區分，免得重推造成重複。發送迴圈以 `StandardError` 保底：TelegramService 沒接住的例外也轉成「結果不明」寫進 `post_error`，並以 `Rails.logger.error` 記下例外類別與 backtrace，publish 不回 500（P2 r2，質詢 3）。整份重發造成的重複推送列為已知限制，見 P6。
  - 防連點：前端按下後立即 disable（`submit-once`）。後端搶鎖**依 zhaocaimao_push_fix_spec.md P2**（質詢 2）：migration 新增 `news_digests.posting_started_at:datetime null`；以一句 SQL 搶鎖，`posting_started_at IS NULL` 或早於 `now() - NEWS_DIGEST_PUSH_STALE_SECS` 秒（過期鎖可接手並寫 warn log）時才更新，影響 1 筆才發送。`NEWS_DIGEST_PUSH_STALE_SECS` 預設 600，**已定案**：修正規格 P3 實測最長推送耗時 T = 1.559 秒，`max(600, 5 × T)` = 600；2026-11-19 正式首發 `elapsed_secs=1.974`（比 T 長 0.4 秒，`5 × 1.974 = 9.9`，結果仍是 600）。`.env` 沒有設定覆寫值，生效值就是 600。令牌取 `RETURNING` 回來的 DB 值；發送結束時，清鎖與寫入 `posted_at`／`post_error` 都要附「鎖還是自己那把」的條件（`posting_started_at = 令牌`），鎖已被接手就不清、不寫，回 `lock_lost`（質詢 1(b)）。搶鎖 SQL 另含 `posted_at IS NULL`：記憶體裡的 digest 過時（DB 已推送）時也搶不到。鎖過期被接手後的同時發送列為已知限制，見 P6。
  - `ZHAOCAIMAO_CHAT_ID` 未設定時，publish 明確報錯「ZHAOCAIMAO_CHAT_ID 未設定，無法推送到招財貓頻道」，不丟 500，也不搶佔。已於 2026-11-19 首發前設定為「歐歐是隻黑魯魯的發財貓」群組（`-1003595186894`，`.env.example` 有空值行）。

**驗證**：
- rspec：轉換結果與 fixture 一致（含 `&<>` escape、超長切段）。fixture 以 P2 空行版為準，並含標題 `Nvidia [NVDA] beats (again)`：轉成 Telegram HTML 後 `<a>` 的文字逐字等於原標題（修補 04）。
- `spec/services/telegram_service_spec.rb` 目前不存在。改動 TelegramService 之前，先替現有 `send_message` 補特性測試（成功回 true、HTTP 失敗回 false、`parse_mode: "HTML"`、使用 `chat_id:` 覆寫），在**未改動的程式碼**上跑綠並 commit；之後新增 `send_message_detailed`，同一支測試檔要全綠，並涵蓋新方法的成功／失敗。（修補 01、02）
- **request spec**（必交）：POST publish 會呼叫推送 service（stub Telegram）並寫入 `posted_at`；推送失敗時寫入 `post_error`，show 頁顯示失敗原因。
  - `posted_at` 已有值時 POST publish：推送 service 沒有被呼叫，提示「已推送過」。
  - `posting_started_at` 已有值（另一個請求正在推送）時 POST publish：推送 service 沒有被呼叫。
  - `ZHAOCAIMAO_CHAT_ID` 未設定：明確提示，不是 500，`posting_started_at` 維持 nil。
  - 第 2 段失敗：`post_error` 含「第 2/N 段起失敗（確定未送出），重推會從第 1 段重發」，`posting_started_at` 已清掉。
- show 頁出現「推送到招財貓」按鈕。
- 實際推送：**第一次真發之前要在對話中取得使用者同意**。發送後附上 Telegram API 回傳的 `message_id`，以及頻道畫面截圖。
  - **2026-11-19 經使用者裁示放寬**（P5 r1 問題 1(b)，選 b1）：首發（digest 5，11/19 21:49）當時的程式沒有記錄 `message_id`，事後無法取得；本次以「群組截圖＋伺服器 log＋DB」代替。缺的 id 證據由 P6 驗收「第一次實機排程推送，log 須含 message_ids，並與群組訊息對得上」補上。不另外真發補 id：發到私人對話只能證明程式會記 id（P3 已做過），證明不了首發那一次；等隔天的新快報則是為了補一項證據拖慢進度，兩者 P6 都會自然涵蓋。

## P6 pm2 排程（依美東時間、休市不爬）

- 新增 rake task `news_digest:run`，依序：
  1. `MarketCalendar.crawl_allowed?` 為 false → log「非爬取時段，略過」，exit 0，**不得啟動 sidecar**。時段起點即開盤前 `PRE_OPEN_MINUTES`（預設 90 分鐘，也就是 08:00 ET）。
  2. 該 `trading_date` 已有快報 → log「今日已產生，略過」，exit 0（冪等）。**手動產生但未推送的那天也不補推**（2026-11-20 使用者裁示）：手動產生的快報要不要推，由使用者自己決定。
  3. 產生快報並推送。成功時，log 是 P5 定案的 `推送結束 status=posted elapsed_secs=… message_ids=[…]`（由 `NewsDigestPublisher` 記錄，排程不另寫一行重複的 log；P5 r2 審查附註），排程另記一行「digest=N 已產生並推送」。推送失敗時，log「digest=N 推送失敗（status）：原因」並 exit 1。（原文「推送成功 message_id=…」已於 2026-11-20 改為上述格式。）
     - rake task 把 `Rails.logger` info 以上的訊息同步印到 stdout（每行開頭是台北時間），pm2 logs 才收得到 publisher 那一行。
     - 實作：`app/services/news_digest_scheduled_run.rb`（`NewsDigestScheduledRun`）＋`lib/tasks/news_digest.rake`＋`bin/news-digest-run.sh`。
     sidecar 頂層 status＝`error` 時，記 log（含錯誤原因）並 exit 1，不寫入 `news_digests`。該交易日因為沒有快報，下一次 15 分鐘觸發在爬取時段內會自然重試，不另寫重試邏輯。（修補 03 A）
     寫入用 P4 的 `NewsDigest.create_or_fetch_today!`。回傳 `created: false` 表示有人（例如手動按鈕）在本次跑 service 的期間先寫入了：log「今日已產生，略過」並 exit 0，不推送（推送交給先寫入的那一方）。
- **已知限制（P6 範圍，2026-11-19 使用者裁示由 P5 移入）**：排程會重用 P4 的 unique key（`trading_date`）與 P5 的搶鎖，下列情況在「排程＋手動按鈕」並存時更容易發生，P6 要逐條決定處理方式或維持並記錄理由。**2026-11-20 使用者裁示：三條都維持**，理由寫在各條最後的「維持理由」：
  1. **兩個產生請求撞在一起**（P4 r1 質詢 1 附帶）：兩個寫入者都已通過「今日已有」檢查時，兩邊都會跑完 service，也就是 MarketWatch sidecar 各爬一次（實測一次 20–28 秒，多佔一個 `ScraperSlots` 名額）。最後只寫入一份。service 只跑 sidecar，沒有呼叫 LLM 或其他付費 API。**維持理由**：多爬的那一次不花錢，只多佔一個 slot 約 20 秒。排程在呼叫 service 之前先查「今日已有快報」，只有手動與排程在同一個 20–28 秒內都通過這項檢查時才會發生。
  2. **部分段落失敗後重推**：第 N 段失敗時，重推會從第 1 段整份重發，第 1～N−1 段在群組裡會重複。目前一份 1 段（P3、首發實測），尚未發生；若排程推送或檔數調高後多段失敗變常見，改成接續發送（新增 `posted_segments`）。**維持理由**：目前每份只有 1 段，不會發生。排程推送失敗時 exit 1，但不自動重推：今日快報已經寫入，之後的觸發會落在「今日已有快報」而略過，所以重推只會發生在使用者手動按下時。
  3. **鎖過期被接手**（zhaocaimao_push_fix_spec.md P2 r2 使用者裁示）：持有者卡住超過 `NEWS_DIGEST_PUSH_STALE_SECS`（600 秒）後鎖被接手時，舊請求與新請求可能同時在發，同一份快報可能重複推送。令牌式寫入只保證結果不互相覆蓋，不能收回已送出的段落。正常推送 1.1–2.0 秒（P3 與首發實測），600 秒遠大於此，排程與手動同時按時才可能遇到。**維持理由**：排程只推送自己剛寫入（`created: true`）的那一份，不碰手動產生的快報。所以「排程推送」和「手動按推送」要撞在一起，使用者必須在排程產生後的 600 秒內手動按推送，而且排程的推送還卡住超過 600 秒才會接手。
- pm2 cron 觸發時段為台北時間 20:00–22:59，每 15 分鐘一次。是否真的執行，交給上面的美東時間判斷決定。
  - **cron 字串寫 UTC：`*/15 12-14 * * *`**（2026-11-20 更正）。原文 `*/15 20-22 * * *` 是把字串當台北時間寫，但本機 pm2 daemon 以 `TZ=UTC` 執行（`ecosystem.config.cjs` 其他 cron 也都寫 UTC），照抄會在台北 04:00–06:59 觸發。台北 20:00–22:59＝UTC 12:00–14:59。
  - pm2 `start`／`resurrect`（開機）時會立即跑一次。時段外只會記「非爬取時段，略過」，所以不需要另外防提早觸發。單次執行最長約 4 分鐘（sidecar 240 秒＋推送），短於 15 分鐘間隔，不會被下一次 `cron_restart` 中途砍掉。
  - 美東 08:00 換算台北時間：冬令 21:00，夏令 20:00。兩者都在使用者電腦開機時段（約 12:00–23:00）內。
  - 若目標時刻電腦未開機，之後的觸發只要仍在爬取時段內就會補跑。因為有冬令／夏令落差，cron 範圍要涵蓋到 22:59。
- 沿用既有 pm2 設定檔，不另開 systemd。

**驗證**：
- `pm2 list` 看得到該 job。
- `bundle exec rspec spec/tasks/news_digest_run_spec.rb` 全綠。用 `travel_to`，sidecar 與 Telegram 都 stub：
  - 休市日 → log「非爬取時段，略過」，sidecar 呼叫次數為 0
  - 交易日 07:59 ET → 略過，sidecar 呼叫次數為 0
  - 交易日 08:00 ET → 產生並推送
  - 同一交易日連跑兩次 → 第二次 log「今日已產生，略過」
- 實機：在爬取時段內等 pm2 自動觸發一次，`pm2 logs` 出現 `推送結束 status=posted … message_ids=[…]`（2026-11-20 由「推送成功 message_id=…」改為 P5 格式）。
  - **上線時機**（2026-11-20 使用者裁示）：等 P6 審查 PASS 之後，由使用者決定哪一天 `pm2 start` 這個 job 並做首次推送。審查前 job 不註冊進 pm2：cron app 跑完一次後狀態會顯示 stopped，但 cron 照樣會觸發（`iv-daily-snapshot` 等現有 job 都是這樣），所以一註冊就等於上線。`pm2 list` 看得到該 job 這一條驗證，也改在上線當天補做。
- **第一次實機排程推送，log 須含 message_ids，並與群組訊息對得上**（2026-11-19 使用者裁示；補 P5 首發缺的 `message_id` 證據）：附 `推送結束 status=posted … message_ids=[…]` 原文與群組截圖，逐段對照。

## P7 端對端驗收（核心用例：預設參數，不帶任何 override）

> 必須在爬取時段內執行：交易日，台北時間冬令 21:00 起、夏令 20:00 起。時段外跑出的結果不算數。
> 執行前先 `pm2 stop` 該 job，並確認當日沒有快報（否則按鈕會變成「查看今日快報」）。驗收完再 `pm2 start`。

1. 用 Playwright 開 `/watchlist`，記下 DOM 前 3 檔代號。
2. 在 `/watchlist` 點「📰 新聞快報」→「立即產生」。截圖，要能看到網址列。
3. 交叉比對：
   - show 頁的 3 個代號必須與步驟 1 相同，順序也相同。
   - 每檔新聞的標題必須能在對應 MarketWatch 報價頁的 DOM 找到。列出比對表：代號、標題、報價頁上是否存在。
   - 每篇時間都在 7 天內。
4. 按「推送到招財貓」，附頻道截圖。

**驗證**：上述 4 項證據齊全才能標 ✅。「有輸出」不等於「輸出正確」。

## 待辦（不在本規格範圍）
- `app/services/stock_price_checker.rb:36–43` `market_open?` 未排除美股假日，可改用 P3 的 `MarketCalendar.open_now?`。由使用者另行決定。
