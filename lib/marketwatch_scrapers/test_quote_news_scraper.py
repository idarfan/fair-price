"""
Unit tests for quote_news_scraper.py（watchlist-news-digest.md P1）。

不連瀏覽器：cdp_helper 以 stub 取代，cdp_eval 回傳預先排好的頁面狀態。
涵蓋：
  - stock 頁有卡片：quote_url 取導航後網址、host 去掉 www.
  - stock → search（不存在）→ fund 有卡片：依序嘗試類型
  - 三種類型都不存在（search／Page Not Found）→ {"error": "not_found"}，整體 status=partial
  - 單一代號例外：只影響該代號
  - get_target 開不了分頁 → status=error，且一定呼叫 close_owned_tabs 之外不留分頁
  - main 遇到例外仍輸出單一 JSON、exit 0；參數錯誤 exit 2
"""
import asyncio
import importlib.util
import json
import sys
import types
import unittest
from io import StringIO
from pathlib import Path
from unittest.mock import AsyncMock, MagicMock


def _load_scraper():
    stub = types.ModuleType("cdp_helper")
    for name in ("cdp_eval", "cdp_navigate", "activate_target"):
        setattr(stub, name, AsyncMock())
    stub.get_target = MagicMock(return_value=("tab-1", "ws://fake"))
    stub.close_owned_tabs = MagicMock()
    sys.modules["cdp_helper"] = stub

    path = Path(__file__).with_name("quote_news_scraper.py")
    spec = importlib.util.spec_from_file_location("quote_news_scraper", path)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["quote_news_scraper"] = mod
    spec.loader.exec_module(mod)
    return mod


scraper = _load_scraper()


def cards(href, items, skipped=0):
    return {"state": "cards", "href": href, "items": items, "skipped": skipped}


def state(name, href):
    return {"state": name, "href": href, "items": [], "skipped": 0}


ITEM = {"title": "TSMC Approves Up to $1 Billion Investment Plan", "url": "https://www.wsj.com/tech/ai/x-3e4b",
        "ts": 1794374940000, "source": "THE WALL STREET JOURNAL", "host": ""}


class ScraperTestCase(unittest.TestCase):
    def setUp(self):
        scraper.SETTLE_AFTER_FIRST_S = 0
        scraper.POLL_INTERVAL_S = 0
        scraper.get_target = MagicMock(return_value=("tab-1", "ws://fake"))
        scraper.close_owned_tabs = MagicMock()
        scraper.cdp_navigate = AsyncMock(return_value=None)
        scraper.activate_target = AsyncMock(return_value=None)

    def run_with_pages(self, tickers, pages):
        """pages：依 cdp_eval 呼叫順序回傳的頁面狀態。"""
        scraper.cdp_eval = AsyncMock(side_effect=pages)
        return asyncio.run(scraper.run(tickers))


class TestFound(ScraperTestCase):
    def test_stock_page_with_cards(self):
        page = cards("https://www.marketwatch.com/investing/stock/tsm?mod=x", [ITEM], skipped=17)
        out = self.run_with_pages(["TSM"], [page, page])

        self.assertEqual(out["status"], "success")
        tsm = out["results"]["TSM"]
        self.assertEqual(tsm["quote_url"], "https://www.marketwatch.com/investing/stock/tsm")
        self.assertEqual(tsm["skipped"], 17)
        self.assertEqual(tsm["items"][0]["host"], "wsj.com")
        self.assertEqual(tsm["items"][0]["title"], ITEM["title"])
        scraper.close_owned_tabs.assert_called_once()

    def test_falls_through_search_to_fund(self):
        fund = cards("https://www.marketwatch.com/investing/fund/sqqq", [ITEM])
        out = self.run_with_pages(["SQQQ"], [state("search", "https://www.marketwatch.com/search?q=sqqq"), fund, fund])

        self.assertEqual(out["results"]["SQQQ"]["quote_url"], "https://www.marketwatch.com/investing/fund/sqqq")
        urls = [c.args[1] for c in scraper.cdp_navigate.call_args_list]
        self.assertEqual(urls, ["https://www.marketwatch.com/investing/stock/sqqq",
                                "https://www.marketwatch.com/investing/fund/sqqq"])


class TestNotFound(ScraperTestCase):
    def test_all_kinds_missing_returns_not_found(self):
        pages = [state("search", "s"), state("search", "s"), state("missing", "https://www.marketwatch.com/investing/etf/zzzzq")]
        out = self.run_with_pages(["ZZZZQ"], pages)

        self.assertEqual(out, {"status": "partial", "results": {"ZZZZQ": {"error": "not_found"}}})

    def test_one_ticker_exception_does_not_affect_others(self):
        page = cards("https://www.marketwatch.com/investing/stock/tsm", [ITEM])
        out = self.run_with_pages(["UMC", "TSM"], [RuntimeError("boom"), page, page])

        self.assertEqual(out["status"], "partial")
        self.assertEqual(out["results"]["UMC"], {"error": "RuntimeError: boom"})
        self.assertEqual(len(out["results"]["TSM"]["items"]), 1)


class TestCdpUnavailable(ScraperTestCase):
    def test_no_tab_returns_error_status(self):
        scraper.get_target = MagicMock(return_value=(None, None))
        out = asyncio.run(scraper.run(["TSM"]))

        self.assertEqual(out["status"], "error")
        self.assertIn("9222", out["error"])
        self.assertEqual(out["results"], {})


class TestMain(ScraperTestCase):
    def capture(self, argv):
        buf, old = StringIO(), sys.stdout
        sys.stdout = buf
        try:
            code = scraper.main(argv)
        finally:
            sys.stdout = old
        return code, buf.getvalue()

    def test_exception_still_prints_single_json_and_exit_0(self):
        scraper.get_target = MagicMock(side_effect=OSError("connection refused"))
        code, out = self.capture(["--tickers", "TSM"])

        self.assertEqual(code, 0)
        self.assertEqual(len(out.strip().splitlines()), 1)
        self.assertEqual(json.loads(out)["status"], "error")

    def test_empty_tickers_exits_2(self):
        with self.assertRaises(SystemExit) as ctx:
            scraper.parse_args(["--tickers", " , "])
        self.assertEqual(ctx.exception.code, 2)

    def test_tickers_are_upcased_and_trimmed(self):
        self.assertEqual(scraper.parse_args(["--tickers", " tsm, umc ,SQQQ"]), ["TSM", "UMC", "SQQQ"])


if __name__ == "__main__":
    unittest.main()
