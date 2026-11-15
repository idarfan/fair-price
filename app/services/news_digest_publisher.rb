# frozen_string_literal: true

# 招財貓新聞快報推送（watchlist-news-digest.md P5）：Markdown → Telegram HTML → 切段逐段送到招財貓頻道。
#
#   result = NewsDigestPublisher.new.call(digest)
#   result.status       # :posted｜:failed｜:already_posted｜:in_progress｜:not_configured
#   result.message_ids  # 成功送出的各段 message_id
#   result.error        # 失敗原因（也寫進 digest.post_error）
#
# 2026-11-15 使用者裁示：
#   - posted_at 有值 → 拒絕（不呼叫 Telegram）。
#   - 以一句 SQL 搶佔 posting_started_at（claim_lock），只有更新到 1 筆的請求才發送；結束（成功、失敗或例外）都清掉。
#     鎖超過 stale_secs 視為過期（程序在推送途中被砍），可接手並寫 warn log（zhaocaimao_push_fix_spec.md P2）。
#   - 部分成功採簡單版：整份重發，post_error 寫明「第 N/總段數 段起失敗，重推會從第 1 段重發」。
#   - ZHAOCAIMAO_CHAT_ID 未設定 → 明確報錯，不搶佔。
class NewsDigestPublisher
  CHAT_ID_ENV        = "ZHAOCAIMAO_CHAT_ID"
  STALE_SECS_ENV     = "NEWS_DIGEST_PUSH_STALE_SECS"
  # 未驗證的推估值：zhaocaimao_push_fix_spec.md P3 以實測最長推送耗時 T 取代為 max(600, 5 × T)。
  DEFAULT_STALE_SECS = 600

  # 一句 SQL 完成檢查＋上鎖（禁止先查再寫）。FROM 子查詢以 FOR UPDATE 取得舊值，RETURNING 才能回報接手的是哪一把舊鎖；
  # 同時搶的第二個請求會等第一個 commit，再依新的 posting_started_at 重新判斷，結果是 0 筆。
  # posted_at IS NULL：記憶體裡的 digest 過時（DB 已推送完成）時也搶不到。
  CLAIM_SQL = <<~SQL.squish
    UPDATE news_digests AS d
    SET posting_started_at = now()
    FROM (SELECT id, posting_started_at AS previous_started_at FROM news_digests WHERE id = :id FOR UPDATE) AS o
    WHERE d.id = o.id
      AND d.posted_at IS NULL
      AND (d.posting_started_at IS NULL OR d.posting_started_at < now() - make_interval(secs => :stale_secs))
    RETURNING o.previous_started_at
  SQL

  def self.stale_secs = Integer(ENV.fetch(STALE_SECS_ENV, DEFAULT_STALE_SECS))

  # 回傳 { acquired:, previous_started_at: }；previous_started_at 非 nil 表示接手了過期的鎖。
  def self.claim_lock(digest_id)
    secs = stale_secs
    rows = NewsDigest.connection.select_all(NewsDigest.sanitize_sql([ CLAIM_SQL, { id: digest_id, stale_secs: secs } ]))
    return { acquired: false, previous_started_at: nil } if rows.empty?

    previous = rows.first["previous_started_at"]
    previous = NewsDigest.type_for_attribute(:posting_started_at).deserialize(previous) if previous
    log_takeover(digest_id, previous, secs) if previous
    { acquired: true, previous_started_at: previous }
  end

  def self.log_takeover(digest_id, previous, secs)
    Rails.logger.warn("[NewsDigestPublisher] 接手過期的推送鎖 digest=#{digest_id} " \
                      "previous_posting_started_at=#{previous.iso8601(6)} stale_secs=#{secs}")
  end
  private_class_method :log_takeover

  Result = Data.define(:status, :message_ids, :error) do
    def posted? = status == :posted
  end

  def initialize(telegram: nil, now: -> { Time.current })
    @telegram = telegram
    @now      = now
  end

  def call(digest)
    @claimed = false
    return result(:already_posted, error: "已推送過") if digest.posted?

    config_error = configuration_error
    return result(:not_configured, error: config_error) if config_error
    return result(:in_progress, error: "推送進行中") unless claim(digest)

    send_all(digest)
  ensure
    release(digest)
  end

  private

  def claim(digest)
    @claimed = self.class.claim_lock(digest.id)[:acquired]
  end

  def release(digest)
    return unless @claimed

    NewsDigest.where(id: digest.id).update_all(posting_started_at: nil)
    digest.reload
  end

  def send_all(digest)
    segments = NewsDigestTelegramFormat.chunks(digest.markdown)
    sent = []
    segments.each_with_index do |segment, i|
      response = telegram.send_message_detailed(segment)
      return fail_at(digest, i + 1, segments.size, response[:error]) unless response[:ok]

      sent << response[:message_id]
    end
    NewsDigest.where(id: digest.id).update_all(posted_at: @now.call, post_error: nil)
    result(:posted, message_ids: sent)
  end

  def fail_at(digest, index, total, error)
    message = "第 #{index}/#{total} 段起失敗，重推會從第 1 段重發：#{error}"
    NewsDigest.where(id: digest.id).update_all(post_error: message)
    Rails.logger.error("[NewsDigestPublisher] digest=#{digest.id} #{message}")
    result(:failed, error: message)
  end

  # 未設定時回傳錯誤訊息（不搶佔、不丟 500）；設定齊全時建好 TelegramService 並回傳 nil。
  def configuration_error
    return nil if @telegram

    chat_id = ENV.fetch(CHAT_ID_ENV, nil)
    return "#{CHAT_ID_ENV} 未設定，無法推送到招財貓頻道" if chat_id.blank?

    @telegram = TelegramService.new(chat_id: chat_id)
    nil
  rescue RuntimeError => e # TelegramService：TELEGRAM_BOT_TOKEN is not set
    "#{e.message}，無法推送到招財貓頻道"
  end

  attr_reader :telegram

  def result(status, message_ids: [], error: nil) = Result.new(status: status, message_ids: message_ids, error: error)
end
