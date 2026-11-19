# frozen_string_literal: true

# 招財貓新聞快報推送（watchlist-news-digest.md P5）：Markdown → Telegram HTML → 切段逐段送到招財貓頻道。
#
#   result = NewsDigestPublisher.new.call(digest)
#   result.status       # :posted｜:failed｜:already_posted｜:in_progress｜:not_configured｜:lock_lost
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
  # zhaocaimao_push_fix_spec.md P3 實測（2026-11-15，3 檔真實內容 1 段，私人對話真發 3 次）：
  # 整段耗時 1.559／1.227／1.221 秒，T = 1.559 → max(600, 5 × T) = max(600, 7.8) = 600。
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
    RETURNING o.previous_started_at, d.posting_started_at AS token
  SQL

  def self.stale_secs = Integer(ENV.fetch(STALE_SECS_ENV, DEFAULT_STALE_SECS))

  # 回傳 { acquired:, previous_started_at:, token: }；previous_started_at 非 nil 表示接手了過期的鎖。
  # token 是 RETURNING 取回的「DB 實際存下的」posting_started_at（微秒精度），release 與寫入結果時用它確認鎖還是自己的。
  # 不能拿 Ruby 端的 Time.current 當令牌：DB 存的是 SQL now()，兩者是不同的時間，比對不到、鎖就清不掉。
  # （ActiveRecord 寫入與查詢條件兩端都會把 Time 截成微秒，精度本身不是問題；P2 r2 審查附註更正。）
  def self.claim_lock(digest_id)
    secs = stale_secs
    rows = NewsDigest.connection.select_all(NewsDigest.sanitize_sql([ CLAIM_SQL, { id: digest_id, stale_secs: secs } ]))
    return { acquired: false, previous_started_at: nil, token: nil } if rows.empty?

    previous = deserialize_time(rows.first["previous_started_at"])
    log_takeover(digest_id, previous, secs) if previous
    { acquired: true, previous_started_at: previous, token: deserialize_time(rows.first["token"]) }
  end

  def self.deserialize_time(value) = value && NewsDigest.type_for_attribute(:posting_started_at).deserialize(value)
  private_class_method :deserialize_time

  def self.log_takeover(digest_id, previous, secs)
    Rails.logger.warn("[NewsDigestPublisher] 接手過期的推送鎖 digest=#{digest_id} " \
                      "previous_posting_started_at=#{previous.iso8601(6)} stale_secs=#{secs}")
  end
  private_class_method :log_takeover

  # message_ids：確定送出的各段 id（失敗或 lock_lost 時是失敗前已送出的段）。
  # unknown_segment：結果不明（可能已送出、拿不到 id）的段號，沒有則為 nil。
  Result = Data.define(:status, :message_ids, :error, :unknown_segment) do
    def posted? = status == :posted
  end

  def initialize(telegram: nil, now: -> { Time.current })
    @telegram = telegram
    @now      = now
  end

  def call(digest)
    @token = nil
    return result(:already_posted, error: "已推送過") if digest.posted?

    config_error = configuration_error
    return result(:not_configured, error: config_error) if config_error
    return result(:in_progress, error: "推送進行中") unless claim(digest)

    timed(digest) { send_all(digest) }
  ensure
    release(digest)
  end

  private

  def claim(digest)
    @token = self.class.claim_lock(digest.id)[:token]
  end

  # 鎖還是自己那把（posting_started_at 等於令牌）的那一列；鎖過期被接手後，這個 scope 是空的。
  def owned(digest) = NewsDigest.where(id: digest.id, posting_started_at: @token)

  # 只清自己的鎖（質詢 1(b)）：鎖已被接手時不清，避免把新持有者的鎖清掉。
  def release(digest)
    return unless @token

    cleared = owned(digest).update_all(posting_started_at: nil)
    Rails.logger.warn("[NewsDigestPublisher] digest=#{digest.id} 推送鎖已被其他請求接手，不清除") if cleared.zero?
    digest.reload
  end

  # 推送耗時（zhaocaimao_push_fix_spec.md P3）：實測最長耗時 T 決定 stale_secs = max(600, 5 × T)。
  # 用 monotonic clock，不受系統時間調整影響。例外往上丟時不記結束（ensure 仍會清鎖）。
  # message_ids 讓推送可與群組訊息對照（watchlist-news-digest P5 r1 問題 1(a)）；只印 id，不印 chat_id 與內容。
  def timed(digest)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    outcome = yield
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    Rails.logger.info("[NewsDigestPublisher] digest=#{digest.id} 推送結束 status=#{outcome.status} " \
                      "elapsed_secs=#{format('%.3f', elapsed)} #{message_ids_log(outcome)}")
    outcome
  end

  # 結果不明的段落拿不到 id，以 ? 佔位並註明段號，免得看起來像少發一段。
  def message_ids_log(outcome)
    ids  = outcome.message_ids.map(&:to_s)
    ids += [ "?" ] if outcome.unknown_segment
    text = "message_ids=[#{ids.join(', ')}]"
    outcome.unknown_segment ? "#{text} 第 #{outcome.unknown_segment} 段結果不明" : text
  end

  def send_all(digest)
    segments = NewsDigestTelegramFormat.chunks(digest.markdown)
    Rails.logger.info("[NewsDigestPublisher] digest=#{digest.id} 推送開始 segments=#{segments.size}")
    sent = []
    segments.each_with_index do |segment, i|
      response = send_segment(digest, segment)
      return fail_at(digest, i + 1, segments.size, response, sent) unless response[:ok]

      sent << response[:message_id]
    end
    return lock_lost(digest, sent) if owned(digest).update_all(posted_at: @now.call, post_error: nil).zero?

    result(:posted, message_ids: sent)
  end

  # 保底（質詢 3）：TelegramService 沒接住的例外也轉成失敗，記類別與 backtrace，不讓 publish 變成 500。
  # 不知道例外發生在送出前或後 → 視為結果不明。
  def send_segment(digest, segment)
    telegram.send_message_detailed(segment)
  rescue StandardError => e
    Rails.logger.error("[NewsDigestPublisher] digest=#{digest.id} 發送時發生非預期例外 #{e.class}: #{e.message}\n" \
                       "#{Array(e.backtrace).first(20).join("\n")}")
    { ok: false, message_id: nil, error: "#{e.class}：#{e.message}", delivery_unknown: true }
  end

  def fail_at(digest, index, total, response, sent)
    unknown = response[:delivery_unknown] ? index : nil
    outcome = unknown ? "結果不明，可能已送出" : "確定未送出"
    message = "第 #{index}/#{total} 段起失敗（#{outcome}），重推會從第 1 段重發：#{response[:error]}"
    Rails.logger.error("[NewsDigestPublisher] digest=#{digest.id} #{message}")
    return lock_lost(digest, sent, unknown) if owned(digest).update_all(post_error: message).zero?

    result(:failed, message_ids: sent, error: message, unknown_segment: unknown)
  end

  # 鎖過期被接手：本次結果不寫入，免得蓋掉新持有者的結果。已送出的段落無法收回（見規格 P6 已知限制）。
  def lock_lost(digest, sent, unknown = nil)
    message = "推送鎖已被其他請求接手，本次結果未寫入（已送出的段落可能與對方重複）"
    Rails.logger.warn("[NewsDigestPublisher] digest=#{digest.id} #{message}")
    result(:lock_lost, message_ids: sent, error: message, unknown_segment: unknown)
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

  def result(status, message_ids: [], error: nil, unknown_segment: nil)
    Result.new(status: status, message_ids: message_ids, error: error, unknown_segment: unknown_segment)
  end
end
