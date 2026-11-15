"""
MarketWatch 報價頁「相關新聞」清單 scraper — CDP direct WebSocket（cdp_helper），不用 Playwright。

規格：watchlist-news-digest.md P1（含修補 01、03）。
- 只解析報價頁 DOM，不呼叫 MarketWatch／Dow Jones 任何內部 API，不開文章頁（硬規則 3、5）。
- 開自己的專屬分頁（cdp_helper.get_target），結束時只關自己開的分頁（close_owned_tabs，
  另有 atexit／SIGTERM 與追蹤檔清理，沿用 cdp_helper 的機制）。
  MarketWatch 不適用 cdp_helper.prepare_page（導航網址寫死為 Barchart），改用 get_target＋activate_target＋cdp_navigate。
- 每檔回傳頁面上全部有時間戳的卡片（以 URL 去重），不在這裡選稿。

用法：
    python3 lib/marketwatch_scrapers/quote_news_scraper.py --tickers TSM,UMC,SQQQ --mode list

輸出（stdout 只有一個 JSON）：
    {"status": "success"|"partial"|"error", "elapsed_s": 13.9,
     "results": {"TSM": {"quote_url": "...", "items": [{"title","url","ts","source","host"}],
                         "skipped": 0, "elapsed_s": 4.8},
                 "XXX": {"error": "not_found", "elapsed_s": 8.0}},
     "error": "..."}   # 只在 status=error 時出現
    status（修補 03 A）：代號結果帶 error 鍵＝失敗（not_found、time_budget_exceeded、抓取例外）；
      items 為空不算失敗。全部無失敗 success；至少一檔成功且至少一檔失敗 partial；
      CDP 連不上或全部失敗 error（全部失敗時 error＝"all tickers failed"）。
    一律 exit 0（由 Rails 依 status 判斷），參數錯誤才 exit 2。

時限（修補 03 B；數值為推估值，未驗證）：
- 整批 TOTAL_BUDGET_S＝200 秒（比 Rails TimedCapture 240 秒短），用完時目前與之後的代號標
  time_budget_exceeded，照樣輸出 JSON——已抓到的代號不會因外層硬砍而遺失。
- 每次 cdp_eval 的 timeout＝min(剩餘時間, 5 秒)；cdp_navigate 本身沒有 timeout 參數，
  以 asyncio.wait_for 包 min(剩餘時間, 30 秒)（不修改共用的 cdp_helper）。
- 依清單順序逐檔處理、不平行，時限用完時被犧牲的是排序較後的代號。

2026-11-15 實測（cdp_helper 自開分頁）：
- stock/tsm 約 4.7 秒出現卡片；stock/sqqq 會自動轉到 fund/sqqq → quote_url 取導航後的實際網址。
- 每頁約 16 張無 data-timestamp 的卡片，皆為 dianomi 贊助廣告位（無標題、無連結）→ 不列入，計入 skipped。
- 不存在的代號：stock／fund 轉到 /search?q=…；etf 停在原網址、標題「Page Not Found - MarketWatch」
  → 兩種都判定該類型不存在，直接試下一個類型。
- 來源：Dow Jones 卡片在 .article__author（「BY THE WALL STREET JOURNAL」），Other Sources 卡片在
  .article__provider（「on Motley Fool」）；部分 marketwatch.com 通訊稿兩者皆無 → 空字串，由 P2 以 host 補位。
"""
import argparse
import asyncio
import json
import re
import sys
import time
from pathlib import Path
from urllib.parse import urlsplit

# 引用既有的 cdp_helper，不複製（修補 01）。
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "barchart_scrapers"))
from cdp_helper import activate_target, cdp_eval, cdp_navigate, close_owned_tabs, get_target  # noqa: E402

QUOTE_KINDS = ("stock", "fund", "etf")
QUOTE_URL = "https://www.marketwatch.com/investing/{kind}/{ticker}"

TOTAL_BUDGET_S = 200       # 整批時限（推估值，未驗證）
EVAL_TIMEOUT_S = 5         # 單次 cdp_eval 上限（推估值，未驗證）
NAV_TIMEOUT_S = 30         # 單次 cdp_navigate 上限（cdp_helper 內部本來就是 30 秒）
CARDS_WAIT_S = 20          # 每個類型最多等卡片出現的秒數（實測 TSM 4.7 秒）
POLL_INTERVAL_S = 1.0
SETTLE_AFTER_FIRST_S = 1.5  # 第一次看到卡片後再等一下，讓後續區塊補齊
WAKE_DELAY_S = 1.5         # 喚醒新分頁後等 Chrome 恢復 JS 引擎（同 cdp_helper.prepare_page）

SOURCE_PREFIX = re.compile(r"^(by|on)\s+", re.IGNORECASE)

# 回傳 {state, href, items, skipped}。items 只帶原始文字（author、provider），來源判斷在 Python。
# state：cards（有卡片）／search（被導到搜尋＝不存在）／missing（停在原網址但標題 Page Not Found）／empty（尚無卡片）。
EXTRACT_JS = r"""
(() => {
  const href = location.href;
  if (location.pathname.startsWith('/search')) return {state: 'search', href, items: [], skipped: 0};
  if (document.title.startsWith('Page Not Found')) return {state: 'missing', href, items: [], skipped: 0};
  const cards = [...document.querySelectorAll('div.element--article')];
  if (cards.length === 0) return {state: 'empty', href, items: [], skipped: 0};
  const text = (card, sel) => ((card.querySelector(sel) || {}).innerText || '').trim();
  const seen = new Set();
  const items = [];
  let skipped = 0;
  for (const card of cards) {
    const a = card.querySelector('.article__headline a');
    const ts = parseInt(card.dataset.timestamp || '0', 10);
    const url = a && a.href ? a.href.split('?')[0] : '';
    const title = a ? (a.innerText || a.textContent || '').trim() : '';
    if (!url || !title || !(ts > 0)) { skipped += 1; continue; }
    if (seen.has(url)) continue;
    seen.add(url);
    items.push({title, url, ts, author: text(card, '.article__author'), provider: text(card, '.article__provider')});
  }
  return {state: 'cards', href, items, skipped};
})()
"""


class BudgetExceeded(Exception):
    """整批時限用完。"""


class Budget:
    def __init__(self, seconds):
        self.deadline = time.monotonic() + seconds

    def remaining(self):
        return self.deadline - time.monotonic()

    async def run(self, coro_factory, cap):
        """在 min(剩餘時間, cap) 內執行；時限用完拋 BudgetExceeded，cap 到了但整批還有時間則拋 TimeoutError。"""
        limit = min(cap, self.remaining())
        if limit <= 0:
            raise BudgetExceeded
        try:
            return await asyncio.wait_for(coro_factory(limit), timeout=limit)
        except TimeoutError:
            if self.remaining() <= 0:
                raise BudgetExceeded from None
            raise


def source_of(author, provider):
    """author 優先，否則 provider；去掉開頭的 by／on（不分大小寫）。兩者皆無為空字串（P2 以 host 補位）。"""
    for text in (author, provider):
        cleaned = SOURCE_PREFIX.sub("", (text or "").strip()).strip()
        if cleaned:
            return cleaned
    return ""


def host_of(url):
    host = urlsplit(url).hostname or ""
    return host[4:] if host.startswith("www.") else host


def compute_status(results):
    """修補 03 A：回傳 (status, error)。results 為空時視為全部失敗。"""
    failed = [t for t, r in results.items() if "error" in r]
    if results and not failed:
        return "success", None
    if len(failed) < len(results):
        return "partial", None
    return "error", "all tickers failed"


async def evaluate(budget, ws_url, target_id):
    return await budget.run(
        lambda limit: cdp_eval(ws_url, EXTRACT_JS, timeout=min(EVAL_TIMEOUT_S, limit), target_id=target_id),
        EVAL_TIMEOUT_S * 2 + 3,  # attempts=2 加上重新喚醒分頁的時間
    )


async def read_page(budget, ws_url, target_id):
    """等卡片出現或判定不存在；回傳最後一次讀到的結果。"""
    kind_deadline = time.monotonic() + CARDS_WAIT_S
    result = {"state": "empty", "href": "", "items": [], "skipped": 0}
    while time.monotonic() < kind_deadline:
        result = await evaluate(budget, ws_url, target_id)
        if result["state"] in ("search", "missing"):
            return result
        if result["state"] == "cards":
            await asyncio.sleep(SETTLE_AFTER_FIRST_S)
            again = await evaluate(budget, ws_url, target_id)
            return again if len(again.get("items", [])) >= len(result["items"]) else result
        await asyncio.sleep(POLL_INTERVAL_S)
    return result


async def scrape_ticker(budget, ticker, ws_url, target_id):
    for kind in QUOTE_KINDS:
        url = QUOTE_URL.format(kind=kind, ticker=ticker.lower())
        await budget.run(lambda _limit: cdp_navigate(ws_url, url, settle_ms=1000), NAV_TIMEOUT_S)
        await budget.run(lambda _limit: activate_target(target_id), EVAL_TIMEOUT_S * 2)
        page = await read_page(budget, ws_url, target_id)
        if page["state"] == "cards":
            items = [{"title": i["title"], "url": i["url"], "ts": i["ts"],
                      "source": source_of(i.get("author"), i.get("provider")), "host": host_of(i["url"])}
                     for i in page["items"]]
            return {"quote_url": page["href"].split("?")[0], "items": items, "skipped": page["skipped"]}
    return {"error": "not_found"}


async def scrape_all(budget, tickers, ws_url, target_id):
    results = {}
    for ticker in tickers:  # 依清單順序逐檔，不平行（修補 03 B2）
        started = time.monotonic()
        try:
            if budget.remaining() <= 0:
                raise BudgetExceeded
            result = await scrape_ticker(budget, ticker, ws_url, target_id)
        except BudgetExceeded:
            result = {"error": "time_budget_exceeded"}
        except Exception as e:  # noqa: BLE001 — 單一代號失敗不影響其他代號
            result = {"error": f"{type(e).__name__}: {e}"}
        results[ticker] = {**result, "elapsed_s": round(time.monotonic() - started, 1)}
    return results


async def run(tickers):
    started = time.monotonic()
    budget = Budget(TOTAL_BUDGET_S)
    target_id, ws_url = get_target(",".join(tickers), "marketwatch_quote_news")
    if not target_id:
        return {"status": "error", "error": "CDP 9222 不在線或無法開新分頁", "results": {},
                "elapsed_s": round(time.monotonic() - started, 1)}
    try:
        try:
            await budget.run(lambda _limit: activate_target(target_id), EVAL_TIMEOUT_S * 2)
            await asyncio.sleep(min(WAKE_DELAY_S, max(budget.remaining(), 0)))
        except BudgetExceeded:
            pass  # 由逐檔處理標 time_budget_exceeded
        results = await scrape_all(budget, tickers, ws_url, target_id)
    finally:
        close_owned_tabs()
    status, error = compute_status(results)
    payload = {"status": status, "results": results, "elapsed_s": round(time.monotonic() - started, 1)}
    if error:
        payload["error"] = error
    return payload


def parse_args(argv):
    parser = argparse.ArgumentParser(description="MarketWatch 報價頁相關新聞清單")
    parser.add_argument("--tickers", required=True, help="逗號分隔，例如 TSM,UMC,SQQQ")
    parser.add_argument("--mode", choices=["list"], default="list")
    args = parser.parse_args(argv)
    tickers = [t.strip().upper() for t in args.tickers.split(",") if t.strip()]
    if not tickers:
        parser.error("--tickers 不得為空")
    return tickers


def main(argv=None):
    tickers = parse_args(sys.argv[1:] if argv is None else argv)
    try:
        payload = asyncio.run(run(tickers))
    except Exception as e:  # noqa: BLE001 — CDP 連線層級的錯誤一律回 JSON，由 Rails 判斷
        payload = {"status": "error", "error": f"{type(e).__name__}: {e}", "results": {}}
    print(json.dumps(payload, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
