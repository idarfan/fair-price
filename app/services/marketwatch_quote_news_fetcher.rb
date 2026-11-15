# frozen_string_literal: true

# 呼叫 MarketWatch 報價頁新聞 sidecar（lib/marketwatch_scrapers/quote_news_scraper.py）。
# watchlist-news-digest.md 硬規則 2（修補 01、03），呼叫模式比照 BarchartScraperService#run_scraper：
#   CDP 9222 預檢 → ScraperSlots 全站名額 → TimedCapture（240 秒，sidecar 自己 200 秒收尾，這裡是安全網）
#   → stdout JSON → status 白名單（success／partial／error，其餘一律當 error，不當成成功）。
#
# 回傳 sidecar 的 JSON（字串鍵）。任何失敗都包成 {"status" => "error", "error" => 原因, "results" => {}}，
# 由呼叫端（NewsDigestService）決定不產生快報。
class MarketwatchQuoteNewsFetcher
  SCRIPT     = Rails.root.join("lib/marketwatch_scrapers/quote_news_scraper.py")
  CDP_URL    = "http://127.0.0.1:9222"
  TIMEOUT_S  = 240
  STATUSES   = %w[success partial error].freeze

  def call(tickers)
    return failure("CDP 9222 不在線，未啟動新聞爬蟲") unless cdp_available?

    cmd    = [ "python3", SCRIPT.to_s, "--tickers", tickers.join(","), "--mode", "list" ]
    result = ScraperSlots.with_slot { TimedCapture.call(*cmd, timeout: TIMEOUT_S, chdir: Rails.root.to_s) }
    parse(result)
  end

  private

  def parse(result)
    return failure("新聞爬蟲超過 #{TIMEOUT_S} 秒沒有結束，已強制中止") if result.timed_out
    return failure("新聞爬蟲異常結束：#{result.stderr.to_s.strip.first(500)}") unless result.status.success?

    data = JSON.parse(result.stdout)
    return failure("新聞爬蟲回傳非預期的 status：#{data["status"].inspect}") unless STATUSES.include?(data["status"])

    data
  rescue JSON::ParserError => e
    Rails.logger.error("[MarketwatchQuoteNewsFetcher] JSON parse error: #{e.message}\nstdout=#{result.stdout.to_s.first(500)}")
    failure("新聞爬蟲輸出不是 JSON：#{e.message.first(200)}")
  end

  def failure(message)
    Rails.logger.error("[MarketwatchQuoteNewsFetcher] #{message}")
    { "status" => "error", "error" => message, "results" => {} }
  end

  # 與 BarchartScraperService#cdp_available?（:551–557）相同的判斷：GET /json/version，2xx 才往下。
  def cdp_available?
    Net::HTTP.get_response(URI.parse("#{CDP_URL}/json/version")).is_a?(Net::HTTPSuccess)
  rescue StandardError => e
    Rails.logger.warn("[MarketwatchQuoteNewsFetcher] CDP 9222 不在線：#{e.class}: #{e.message}")
    false
  end
end
