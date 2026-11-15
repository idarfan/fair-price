# frozen_string_literal: true

# 招財貓新聞快報：讀 admin 到價通知清單前 N 檔 → MarketWatch 報價頁新聞 → 選稿 → Markdown。
# watchlist-news-digest.md P2（含修補 01、03）。
#
#   result = NewsDigestService.new.call
#   result.status   # "success"｜"partial"｜"error"
#   result.markdown # error 時為 nil（不產生快報）
#   result.error    # error 時的原因（P4 顯示、P6 記 log）
#
# 「現在」由 now: 注入；sidecar 由 fetcher: 注入（測試 stub）。
class NewsDigestService
  DEFAULT_USER_EMAIL = "mr.idarfan@gmail.com"
  DOW_JONES_HOSTS    = %w[marketwatch.com wsj.com barrons.com investors.com].freeze
  TIME_ZONE          = "Asia/Taipei"
  NO_NEWS            = "近期無相關新聞"
  TIMED_OUT          = "⚠️ 逾時未取得"
  FETCH_FAILED       = "⚠️ 抓取失敗"
  DISCLAIMER         = "_僅供參考，不構成投資建議_"

  Result = Data.define(:status, :markdown, :tickers, :error) do
    def error? = status == "error"
  end

  def initialize(now: Time.current, n: 3, per: 3, days: 7, fetcher: MarketwatchQuoteNewsFetcher.new,
                 user_email: ENV.fetch("NEWS_DIGEST_USER_EMAIL", DEFAULT_USER_EMAIL))
    @now        = now
    @n          = n
    @per        = per
    @days       = days
    @fetcher    = fetcher
    @user_email = user_email
  end

  # 依拖曳排序（position, id）取前 N 檔；同代號去重後再取；不分監控中／已觸發。
  def tickers
    user = User.find_by(email: @user_email)
    return [] unless user

    user.price_alerts.order(:position, :id).pluck(:symbol).uniq.first(@n)
  end

  def call
    return failure([], "找不到新聞快報使用者（#{@user_email}）") unless User.exists?(email: @user_email)

    symbols = tickers
    return failure(symbols, "到價通知清單沒有任何代號") if symbols.empty?

    data = @fetcher.call(symbols)
    return failure(symbols, data["error"].presence || "新聞爬蟲回傳 error") if data["status"] == "error"

    Result.new(status: data["status"], markdown: build_markdown(symbols, data["results"] || {}), tickers: symbols, error: nil)
  end

  private

  def failure(symbols, message) = Result.new(status: "error", markdown: nil, tickers: symbols, error: message)

  def build_markdown(symbols, results)
    blocks = [
      "# 🐱 招財貓新聞快報｜#{@now.in_time_zone(TIME_ZONE).strftime('%Y-%m-%d %H:%M')}",
      "> 來源：到價通知清單前 #{symbols.size} 檔 × MarketWatch 相關新聞（台北時間）",
      *symbols.map { |sym| ticker_section(sym, results[sym]) },
      DISCLAIMER
    ]
    # 區塊之間空一行（修補 04 核准的固定格式）：不空行時 kramdown 會把 > 之後的 ## 起全部吞進引言。
    "#{blocks.join("\n\n")}\n"
  end

  def ticker_section(symbol, result)
    body = if result.nil? || result.key?("error")
             result && result["error"] == "time_budget_exceeded" ? TIMED_OUT : FETCH_FAILED
    else
             news_lines(select(result["items"] || []))
    end
    "## #{symbol}\n\n#{body}"
  end

  def news_lines(items)
    return NO_NEWS if items.empty?

    items.each_with_index.map do |item, i|
      "#{i + 1}. **[#{escape_title(item['title'])}](#{escape_url(item['url'])})**\n   - #{source_of(item)}｜#{format_time(item['ts'])}"
    end.join("\n")
  end

  # 1. 丟棄早於 now − days 的文章；同 URL 去重。
  # 2. Dow Jones 網域新到舊在前，其他來源新到舊在後，取前 per 篇；不足照實列出、不補舊聞。
  def select(items)
    cutoff_ms = ((@now - @days.days).to_f * 1000).to_i
    fresh     = items.select { |i| i["ts"].to_i >= cutoff_ms }.uniq { |i| i["url"] }
    dow_jones, others = fresh.partition { |i| dow_jones?(i["host"]) }
    (newest_first(dow_jones) + newest_first(others)).first(@per)
  end

  def newest_first(items) = items.sort_by { |i| -i["ts"].to_i }

  def dow_jones?(host)
    h = host.to_s.delete_prefix("www.")
    DOW_JONES_HOSTS.any? { |d| h == d || h.end_with?(".#{d}") }
  end

  # 修補 04：標題含 ] 時 [標題](url) 會斷掉 → \ [ ] 前面各加 \（渲染後仍是原字）；P5 轉 Telegram 時再還原。
  def escape_title(title) = title.to_s.gsub(/[\\\[\]]/) { |c| "\\#{c}" }

  # 修補 04：網址含 ) 會提前結束連結 → ( ) 改成 %28 %29。
  def escape_url(url) = url.to_s.gsub("(", "%28").gsub(")", "%29")

  # 修補 03 C：source 為空時以 host 補位（去掉 www.）。
  def source_of(item) = item["source"].presence || item["host"].to_s.delete_prefix("www.")

  def format_time(ts_ms) = Time.zone.at(ts_ms.to_i / 1000).in_time_zone(TIME_ZONE).strftime("%m/%d %H:%M")
end
