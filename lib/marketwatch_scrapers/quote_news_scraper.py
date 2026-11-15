"""
MarketWatch 報價頁「相關新聞」清單 scraper — CDP direct WebSocket（cdp_helper），不用 Playwright。

規格：watchlist-news-digest.md P1（含修補 01）。
- 只解析報價頁 DOM，不呼叫 MarketWatch／Dow Jones 任何內部 API，不開文章頁（硬規則 3、5）。
- 開自己的專屬分頁（cdp_helper.get_target），結束時只關自己開的分頁（close_owned_tabs，
  另有 atexit／SIGTERM 與追蹤檔清理，沿用 cdp_helper 的機制）。
- 每檔回傳頁面上全部有時間戳的卡片（以 URL 去重），不在這裡選稿。

用法：
    python3 lib/marketwatch_scrapers/quote_news_scraper.py --tickers TSM,UMC,SQQQ --mode list

輸出（stdout 只有一個 JSON）：
    {"status": "success"|"partial"|"error",
     "results": {"TSM": {"quote_url": "...", "items": [{"title","url","ts","source","host"}], "skipped": 0},
                 "XXX": {"error": "not_found"}}}
    status：全部代號成功 success；有代號 error 為 partial；CDP 連不上為 error（附 error 欄）。
    一律 exit 0（由 Rails 依 status 判斷），參數錯誤才 exit 2。

2026-11-15 實測（cdp_helper 自開分頁）：
- stock/tsm 約 4.7 秒出現 43 張卡片，皆有 data-timestamp。
- stock/sqqq 會自動轉到 fund/sqqq → quote_url 取導航後的實際網址。
- fund/sqqq 56 張卡片只有 40 張有 data-timestamp → 沒時間戳的不列入，計入 skipped。
- 不存在的代號：stock／fund 會轉到 /search?q=…；etf 停在原網址、標題「Page Not Found - MarketWatch」
  → 兩種都判定該類型不存在，直接試下一個類型（不白等 CARDS_WAIT_S）。
- 來源文字形如「BY THE WALL STREET JOURNAL」→ 去掉開頭的 by／on 不分大小寫。
"""
import argparse
import asyncio
import json
import sys
import time
from pathlib import Path
from urllib.parse import urlsplit

# 引用既有的 cdp_helper，不複製（修補 01）。
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "barchart_scrapers"))
from cdp_helper import activate_target, cdp_eval, cdp_navigate, close_owned_tabs, get_target  # noqa: E402

QUOTE_KINDS = ("stock", "fund", "etf")
QUOTE_URL = "https://www.marketwatch.com/investing/{kind}/{ticker}"

CARDS_WAIT_S = 20        # 每個類型最多等卡片出現的秒數（實測 TSM 4.7 秒）
POLL_INTERVAL_S = 1.0
SETTLE_AFTER_FIRST_S = 1.5   # 第一次看到卡片後再等一下，讓後續區塊補齊

# 回傳 {state, href, items, skipped}。state：cards（有卡片）／search（被導到搜尋＝不存在）／
# missing（停在原網址但標題 Page Not Found，實測 etf/zzzzq）／empty（尚無卡片）。
EXTRACT_JS = r"""
(() => {
  const href = location.href;
  if (location.pathname.startsWith('/search')) return {state: 'search', href, items: [], skipped: 0};
  if (document.title.startsWith('Page Not Found')) return {state: 'missing', href, items: [], skipped: 0};
  const cards = [...document.querySelectorAll('div.element--article')];
  if (cards.length === 0) return {state: 'empty', href, items: [], skipped: 0};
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
    const author = ((card.querySelector('.article__author') || {}).innerText || '').trim();
    items.push({title, url, ts, source: author.replace(/^(by|on)\s+/i, '').trim(), host: ''});
  }
  return {state: 'cards', href, items, skipped};
})()
"""


def host_of(url):
    host = urlsplit(url).hostname or ""
    return host[4:] if host.startswith("www.") else host


async def read_page(ws_url, target_id):
    """等卡片出現或被導到搜尋頁；回傳最後一次讀到的結果。"""
    deadline = time.monotonic() + CARDS_WAIT_S
    result = {"state": "empty", "href": "", "items": [], "skipped": 0}
    while time.monotonic() < deadline:
        result = await cdp_eval(ws_url, EXTRACT_JS, target_id=target_id)
        if result["state"] in ("search", "missing"):
            return result
        if result["state"] == "cards":
            await asyncio.sleep(SETTLE_AFTER_FIRST_S)
            again = await cdp_eval(ws_url, EXTRACT_JS, target_id=target_id)
            return again if len(again.get("items", [])) >= len(result["items"]) else result
        await asyncio.sleep(POLL_INTERVAL_S)
    return result


async def scrape_ticker(ticker, ws_url, target_id):
    for kind in QUOTE_KINDS:
        await cdp_navigate(ws_url, QUOTE_URL.format(kind=kind, ticker=ticker.lower()), settle_ms=1000)
        await activate_target(target_id)
        page = await read_page(ws_url, target_id)
        if page["state"] == "cards":
            items = [{**item, "host": host_of(item["url"])} for item in page["items"]]
            return {"quote_url": page["href"].split("?")[0], "items": items, "skipped": page["skipped"]}
    return {"error": "not_found"}


async def run(tickers):
    target_id, ws_url = get_target(",".join(tickers), "marketwatch_quote_news")
    if not target_id:
        return {"status": "error", "error": "CDP 9222 不在線或無法開新分頁", "results": {}}
    try:
        await activate_target(target_id)
        await asyncio.sleep(1.5)
        results = {}
        for ticker in tickers:
            try:
                results[ticker] = await scrape_ticker(ticker, ws_url, target_id)
            except Exception as e:  # noqa: BLE001 — 單一代號失敗不影響其他代號
                results[ticker] = {"error": f"{type(e).__name__}: {e}"}
        status = "partial" if any("error" in r for r in results.values()) else "success"
        return {"status": status, "results": results}
    finally:
        close_owned_tabs()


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
