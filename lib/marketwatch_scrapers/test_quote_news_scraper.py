"""
Unit tests for quote_news_scraper.py（watchlist-news-digest.md P1，含修補 03）。

不連瀏覽器：cdp_helper 以 stub 取代，cdp_eval 回傳預先排好的頁面狀態（JS 端只回原始文字，
來源判斷、status 判定、時限都在 Python，所以都能在這裡測）。
涵蓋：
  - 來源：author 優先、只有 provider 也有來源、by／on 前綴不分大小寫、兩者皆無為空字串
  - 類型嘗試：stock 有卡片；stock → search → fund
  - status（修補 03 A）：全部成功 success；一檔成功一檔失敗 partial；全部 not_found → error＋all tickers failed；
    全部 items 為空 → success；一檔成功一檔逾時 → partial
  - 時限（修補 03 B）：eval 一直逾時 → 在總時限內結束，剩下的代號標 time_budget_exceeded；
    cdp_eval 帶入的 timeout 不超過 5 秒；耗時欄位存在
  - get_target 開不了分頁 → status=error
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


def raw(title="TSMC Approves Up to $1 Billion Investment Plan", url="https://www.wsj.com/tech/ai/x-3e4b",
        ts=1794374940000, author="BY THE WALL STREET JOURNAL", provider=""):
    """JS 回傳的原始卡片（來源尚未判斷）。"""
    return {"title": title, "url": url, "ts": ts, "author": author, "provider": provider}


def cards(href, items, skipped=0):
    return {"state": "cards", "href": href, "items": items, "skipped": skipped}


def state(name, href="https://www.marketwatch.com/search?q=x"):
    return {"state": name, "href": href, "items": [], "skipped": 0}


class ScraperTestCase(unittest.TestCase):
    def setUp(self):
        scraper.SETTLE_AFTER_FIRST_S = 0
        scraper.WAKE_DELAY_S = 0
        scraper.POLL_INTERVAL_S = 0
        scraper.TOTAL_BUDGET_S = 200
        scraper.get_target = MagicMock(return_value=("tab-1", "ws://fake"))
        scraper.close_owned_tabs = MagicMock()
        scraper.cdp_navigate = AsyncMock(return_value=None)
        scraper.activate_target = AsyncMock(return_value=None)

    def run_with_pages(self, tickers, pages):
        """pages：依 cdp_eval 呼叫順序回傳的頁面狀態（例外物件會被拋出）。"""
        scraper.cdp_eval = AsyncMock(side_effect=pages)
        return asyncio.run(scraper.run(tickers))


class TestSource(unittest.TestCase):
    def test_author_preferred_and_prefix_stripped(self):
        self.assertEqual(scraper.source_of("BY THE WALL STREET JOURNAL", "on Something"), "THE WALL STREET JOURNAL")

    def test_provider_used_when_no_author(self):
        self.assertEqual(scraper.source_of("", "on Motley Fool"), "Motley Fool")
        self.assertEqual(scraper.source_of("  ", "ON GURUFOCUS.COM"), "GURUFOCUS.COM")

    def test_both_missing_is_empty(self):
        self.assertEqual(scraper.source_of("", ""), "")
        self.assertEqual(scraper.source_of(None, None), "")

    def test_only_leading_by_on_is_stripped(self):
        self.assertEqual(scraper.source_of("Bloomberg", ""), "Bloomberg")
        self.assertEqual(scraper.source_of("by Online Desk", ""), "Online Desk")


class TestFound(ScraperTestCase):
    def test_stock_page_with_cards(self):
        page = cards("https://www.marketwatch.com/investing/stock/tsm?mod=x",
                     [raw(), raw(url="https://www.fool.com/a", author="", provider="on Motley Fool")], skipped=17)
        out = self.run_with_pages(["TSM"], [page, page])

        self.assertEqual(out["status"], "success")
        tsm = out["results"]["TSM"]
        self.assertEqual(tsm["quote_url"], "https://www.marketwatch.com/investing/stock/tsm")
        self.assertEqual(tsm["skipped"], 17)
        self.assertEqual([i["source"] for i in tsm["items"]], ["THE WALL STREET JOURNAL", "Motley Fool"])
        self.assertEqual([i["host"] for i in tsm["items"]], ["wsj.com", "fool.com"])
        self.assertEqual(set(tsm["items"][0]), {"title", "url", "ts", "source", "host"})
        self.assertIn("elapsed_s", tsm)
        self.assertIn("elapsed_s", out)
        scraper.close_owned_tabs.assert_called_once()

    def test_falls_through_search_to_fund(self):
        fund = cards("https://www.marketwatch.com/investing/fund/sqqq", [raw()])
        out = self.run_with_pages(["SQQQ"], [state("search"), fund, fund])

        self.assertEqual(out["results"]["SQQQ"]["quote_url"], "https://www.marketwatch.com/investing/fund/sqqq")
        urls = [c.args[1] for c in scraper.cdp_navigate.call_args_list]
        self.assertEqual(urls, ["https://www.marketwatch.com/investing/stock/sqqq",
                                "https://www.marketwatch.com/investing/fund/sqqq"])

    def test_eval_timeout_is_capped_at_5_seconds(self):
        page = cards("https://www.marketwatch.com/investing/stock/tsm", [raw()])
        self.run_with_pages(["TSM"], [page, page])

        timeouts = [c.kwargs["timeout"] for c in scraper.cdp_eval.call_args_list]
        self.assertTrue(timeouts and all(0 < t <= 5 for t in timeouts), timeouts)


class TestStatus(ScraperTestCase):
    def test_one_ok_one_failed_is_partial(self):
        page = cards("https://www.marketwatch.com/investing/stock/tsm", [raw()])
        out = self.run_with_pages(["UMC", "TSM"], [RuntimeError("boom"), page, page])

        self.assertEqual(out["status"], "partial")
        self.assertEqual(out["results"]["UMC"]["error"], "RuntimeError: boom")
        self.assertEqual(len(out["results"]["TSM"]["items"]), 1)
        self.assertNotIn("error", out)

    def test_all_not_found_is_error(self):
        pages = [state("search"), state("search"), state("missing")] * 2
        out = self.run_with_pages(["ZZZZQ", "YYYYQ"], pages)

        self.assertEqual(out["status"], "error")
        self.assertEqual(out["error"], "all tickers failed")
        self.assertEqual(out["results"]["ZZZZQ"]["error"], "not_found")
        self.assertEqual(out["results"]["YYYYQ"]["error"], "not_found")

    def test_all_empty_items_is_success(self):
        empty = cards("https://www.marketwatch.com/investing/stock/tsm", [], skipped=16)
        out = self.run_with_pages(["TSM"], [empty, empty])

        self.assertEqual(out["status"], "success")
        self.assertEqual(out["results"]["TSM"]["items"], [])

    def test_compute_status_rules(self):
        ok, bad = {"items": []}, {"error": "not_found"}
        self.assertEqual(scraper.compute_status({"A": ok, "B": ok}), ("success", None))
        self.assertEqual(scraper.compute_status({"A": ok, "B": {"error": "time_budget_exceeded"}}), ("partial", None))
        self.assertEqual(scraper.compute_status({"A": bad, "B": bad}), ("error", "all tickers failed"))


class TestTimeBudget(ScraperTestCase):
    def test_hung_eval_stops_within_budget_and_marks_rest(self):
        scraper.TOTAL_BUDGET_S = 0.3

        async def hang(*_args, **_kwargs):
            await asyncio.sleep(10)

        scraper.cdp_eval = AsyncMock(side_effect=hang)
        loop_start = asyncio.new_event_loop()
        try:
            t0 = loop_start.time()
            out = loop_start.run_until_complete(scraper.run(["TSM", "UMC", "SQQQ"]))
            took = loop_start.time() - t0
        finally:
            loop_start.close()

        self.assertLess(took, 2.0)
        self.assertEqual(out["status"], "error")
        self.assertEqual({t: r["error"] for t, r in out["results"].items()},
                         {"TSM": "time_budget_exceeded", "UMC": "time_budget_exceeded", "SQQQ": "time_budget_exceeded"})
        scraper.close_owned_tabs.assert_called_once()

    def test_budget_exhausted_after_first_ticker_is_partial(self):
        page = cards("https://www.marketwatch.com/investing/stock/tsm", [raw()])
        scraper.TOTAL_BUDGET_S = 0.3
        calls = {"n": 0}

        async def first_ok_then_hang(*_args, **_kwargs):
            calls["n"] += 1
            if calls["n"] <= 2:
                return page
            await asyncio.sleep(10)

        scraper.cdp_eval = AsyncMock(side_effect=first_ok_then_hang)
        out = asyncio.run(scraper.run(["TSM", "UMC"]))

        self.assertEqual(out["status"], "partial")
        self.assertEqual(len(out["results"]["TSM"]["items"]), 1)
        self.assertEqual(out["results"]["UMC"]["error"], "time_budget_exceeded")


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
