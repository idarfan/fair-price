# frozen_string_literal: true

# 招財貓新聞快報每日排程（watchlist-news-digest.md P6）：`rake news_digest:run`，pm2 每 15 分鐘觸發。
#
#   1. 不在爬取時段（MarketCalendar.crawl_allowed?）→ 略過，不啟動 sidecar
#   2. 今日（美東交易日）已有快報 → 略過（冪等）。手動產生但未推送的也不補推（2026-11-20 使用者裁示）。
#   3. 產生 → 寫入（NewsDigest.create_or_fetch_today!；別人在本次跑 service 期間先寫入 → 略過、不推送）→ 推送
#
# 回傳 Result(exit_code, message)。推送細節（耗時、message_ids）由 NewsDigestPublisher 自己記 log，這裡不重複。
class NewsDigestScheduledRun
  TAG     = "[news_digest:run]"
  SKIPPED_OUTSIDE = "非爬取時段，略過"
  SKIPPED_EXISTS  = "今日已產生，略過"

  Result = Data.define(:exit_code, :message)

  def initialize(at: Time.current, service: nil, publisher: nil)
    @at        = at
    @service   = service
    @publisher = publisher
  end

  def call
    return finish(0, SKIPPED_OUTSIDE) unless MarketCalendar.crawl_allowed?(@at)
    return finish(0, SKIPPED_EXISTS) if NewsDigest.for_today(@at)

    generated = (@service || NewsDigestService.new(now: @at)).call
    return finish(1, "未產生快報：#{generated.error.presence || '未知錯誤'}") if generated.error?

    outcome = NewsDigest.create_or_fetch_today!(
      { markdown: generated.markdown, tickers: generated.tickers, generated_at: Time.current }, at: @at
    )
    return finish(0, SKIPPED_EXISTS) unless outcome.created

    publish(outcome.digest)
  end

  private

  def publish(digest)
    pushed = (@publisher || NewsDigestPublisher.new).call(digest)
    return finish(0, "digest=#{digest.id} 已產生並推送") if pushed.posted?

    finish(1, "digest=#{digest.id} 推送失敗（#{pushed.status}）：#{pushed.error}")
  end

  def finish(exit_code, message)
    exit_code.zero? ? Rails.logger.info("#{TAG} #{message}") : Rails.logger.error("#{TAG} #{message}")
    Result.new(exit_code: exit_code, message: message)
  end
end
