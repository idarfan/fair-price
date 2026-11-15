# frozen_string_literal: true

# 招財貓新聞快報頁面（watchlist-news-digest.md P4）。隱性掛載在 /watchlist 底下，只開放 admin（非 admin 一律 404）。
#
# create（「立即產生」）依序擋下：
#   1. 不在爬取時段（MarketCalendar.crawl_allowed?，後端也擋，不只靠前端 disabled）
#   2. 今日（美東交易日）已有快報 → 導向該份
#   3. CDP 9222 不在線（CdpPrecheckable，修補 04）→ 不呼叫 service
#   4. service 回 error（修補 03 A）→ 不寫入，顯示原因
# 全部通過才寫入 news_digests 並導向 show。寫入用 NewsDigest.create_or_fetch_today!：
# 另一個請求在 service 執行期間先寫入時，導向那一份（不是 500）。
class NewsDigestsController < ApplicationController
  include CdpPrecheckable

  RECENT_LIMIT = 30
  CDP_OFFLINE  = "CDP 9222 不在線，未產生快報。#{CDP_OFFLINE_MESSAGE}".freeze

  before_action :require_admin!

  def index
    render NewsDigests::IndexComponent.new(
      digests: NewsDigest.recent.limit(RECENT_LIMIT),
      today_digest: NewsDigest.for_today,
      crawl_allowed: MarketCalendar.crawl_allowed?,
      next_window: MarketCalendar.next_crawl_window
    )
  end

  def show
    render NewsDigests::ShowComponent.new(digest: NewsDigest.find(params[:id]))
  end

  def create
    return redirect_to(news_digests_path, alert: not_crawlable_message) unless MarketCalendar.crawl_allowed?

    existing = NewsDigest.for_today
    return redirect_to(news_digest_path(existing), notice: "今日快報已產生") if existing
    return redirect_to(news_digests_path, alert: CDP_OFFLINE) unless cdp_online?

    generate
  end

  # 「推送到招財貓」（P5）：已推送／正在推送／未設定頻道都由 NewsDigestPublisher 擋下，不呼叫 Telegram。
  def publish
    digest = NewsDigest.find(params[:id])
    result = NewsDigestPublisher.new.call(digest)
    if result.posted?
      redirect_to news_digest_path(digest), notice: "已推送到招財貓（#{result.message_ids.size} 段）"
    else
      redirect_to news_digest_path(digest), alert: "未推送：#{result.error}"
    end
  end

  private

  def generate
    result = NewsDigestService.new.call
    return redirect_to(news_digests_path, alert: "未產生快報：#{result.error.presence || '未知錯誤'}") if result.error?

    # 兩個請求都通過 for_today 檢查、各自跑完 service 時，後寫入的那個會拿到先寫入的那份（P4 r1 質詢 1）
    outcome = NewsDigest.create_or_fetch_today!({ markdown: result.markdown, tickers: result.tickers,
                                                  generated_at: Time.current })
    redirect_to news_digest_path(outcome.digest), notice: outcome.created ? "已產生今日快報" : "今日快報已產生"
  end

  def not_crawlable_message
    window = MarketCalendar.next_crawl_window
    return "非爬取時段" unless window

    "非爬取時段，下次可爬取：#{window.strftime('%m/%d %H:%M')} 美東／" \
      "#{window.in_time_zone('Asia/Taipei').strftime('%m/%d %H:%M')} 台北"
  end

  def require_admin!
    head :not_found unless current_user&.admin?
  end
end
