# frozen_string_literal: true

require "rails_helper"

# watchlist-news-digest.md P5：推送到招財貓頻道（含 2026-11-15 使用者裁示：已推送拒絕、條件更新搶佔、部分失敗訊息、未設定明確報錯）。
RSpec.describe NewsDigestPublisher do
  let(:now)      { Time.zone.local(2026, 11, 16, 21, 10) }
  let(:telegram) { instance_double(TelegramService) }
  let(:short_md) { file_fixture("news_digest/digest.md").read }
  let(:long_md) do
    sections = (1..40).map { |i| "## T#{i}\n\n1. **[#{'新聞標題' * 20} #{i}](https://www.wsj.com/#{i})**\n   - WSJ｜11/16 20:01" }
    "# 🐱 招財貓新聞快報\n\n#{sections.join("\n\n")}\n\n_僅供參考，不構成投資建議_\n"
  end

  def digest_with(markdown, **attrs)
    NewsDigest.create!(trading_date: Date.new(2026, 11, 16), markdown: markdown, tickers: [ "NVDA" ], generated_at: now, **attrs)
  end

  def publisher = described_class.new(telegram: telegram, now: -> { now })

  # zhaocaimao_push_fix_spec.md P3：推送開始與結束各記一筆 info log，耗時單位秒，用來實測決定 stale_secs。
  describe "推送耗時 log" do
    before { allow(Rails.logger).to receive(:info) }

    it "成功：開始記段數，結束記 status=posted、elapsed_secs（秒，小數 3 位）與 message_ids" do
      digest = digest_with(short_md)
      allow(telegram).to receive(:send_message_detailed).and_return({ ok: true, message_id: 2705, error: nil })

      publisher.call(digest)

      expect(Rails.logger).to have_received(:info).with("[NewsDigestPublisher] digest=#{digest.id} 推送開始 segments=1")
      expect(Rails.logger).to have_received(:info).with(
        a_string_matching(/\A\[NewsDigestPublisher\] digest=#{digest.id} 推送結束 status=posted elapsed_secs=\d+\.\d{3} message_ids=\[2705\]\z/)
      )
    end

    # watchlist-news-digest P5 r1 問題 1(a)，使用者附帶條件：log 只印 message_ids，不印 chat_id 與訊息內容。
    it "log 不含 chat_id 與訊息內容" do
      digest = digest_with(short_md)
      segment = NewsDigestTelegramFormat.chunks(short_md).first
      allow(telegram).to receive(:send_message_detailed).and_return({ ok: true, message_id: 2705, error: nil })

      stub_const("ENV", ENV.to_h.merge("ZHAOCAIMAO_CHAT_ID" => "-1009999999999"))

      publisher.call(digest)

      expect(Rails.logger).not_to have_received(:info).with(a_string_including("-1009999999999"))
      expect(Rails.logger).not_to have_received(:info).with(a_string_including(segment.lines.first.strip))
    end

    it "失敗：結束 log 記 status=failed、elapsed_secs 與已送出的 message_ids（沒有送出任何段 → []）" do
      digest = digest_with(short_md)
      allow(telegram).to receive(:send_message_detailed).and_return({ ok: false, message_id: nil, error: "HTTP 400：x" })

      publisher.call(digest)

      expect(Rails.logger).to have_received(:info)
        .with(a_string_matching(/推送結束 status=failed elapsed_secs=\d+\.\d{3} message_ids=\[\]\z/))
    end

    it "第 2 段確定未送出：message_ids 只列第 1 段的 id" do
      digest = digest_with(long_md)
      allow(telegram).to receive(:send_message_detailed)
        .and_return({ ok: true, message_id: 2705, error: nil }, { ok: false, message_id: nil, error: "HTTP 400：x" })

      publisher.call(digest)

      expect(Rails.logger).to have_received(:info)
        .with(a_string_matching(/推送結束 status=failed elapsed_secs=\d+\.\d{3} message_ids=\[2705\]\z/))
    end

    # 使用者附帶條件：結果不明的段落拿不到 id，不能省略，否則看起來像只發了一段。
    it "第 2 段逾時結果不明：message_ids 以 ? 標出該段，並註明第 2 段結果不明" do
      digest = digest_with(long_md)
      allow(telegram).to receive(:send_message_detailed).and_return(
        { ok: true, message_id: 2705, error: nil },
        { ok: false, message_id: nil, error: "Net::ReadTimeout：Net::ReadTimeout", delivery_unknown: true }
      )

      result = publisher.call(digest)

      expect(result.message_ids).to eq([ 2705 ])
      expect(Rails.logger).to have_received(:info).with(
        a_string_matching(/推送結束 status=failed elapsed_secs=\d+\.\d{3} message_ids=\[2705, \?\] 第 2 段結果不明\z/)
      )
    end

    it "沒搶到鎖：不記推送開始／結束（沒有發送）" do
      digest = digest_with(short_md, posted_at: now)

      publisher.call(digest)

      expect(Rails.logger).not_to have_received(:info).with(a_string_including("推送開始"))
    end
  end

  it "成功：逐段送出（parse_mode HTML 由 TelegramService 負責），記 posted_at、清 post_error、清 posting_started_at" do
    digest = digest_with(long_md, post_error: "上次失敗")
    segments = NewsDigestTelegramFormat.chunks(long_md)
    allow(telegram).to receive(:send_message_detailed) { { ok: true, message_id: rand(1000), error: nil } }

    result = publisher.call(digest)

    expect(segments.size).to be > 1
    expect(telegram).to have_received(:send_message_detailed).exactly(segments.size).times
    segments.each { |s| expect(telegram).to have_received(:send_message_detailed).with(s) }
    expect(result.status).to eq(:posted)
    expect(result.message_ids.size).to eq(segments.size)
    digest.reload
    expect(digest.posted_at).to eq(now)
    expect(digest.post_error).to be_nil
    expect(digest.posting_started_at).to be_nil
  end

  it "第 2 段失敗：停止、不送後續段，post_error 寫明第 2/N 段起失敗與重發提示，posted_at 為 nil，posting_started_at 已清" do
    digest = digest_with(long_md)
    total = NewsDigestTelegramFormat.chunks(long_md).size
    allow(telegram).to receive(:send_message_detailed)
      .and_return({ ok: true, message_id: 1, error: nil }, { ok: false, message_id: nil, error: "HTTP 400：Bad Request" })

    result = publisher.call(digest)

    expect(telegram).to have_received(:send_message_detailed).twice
    expect(result.status).to eq(:failed)
    digest.reload
    expect(digest.post_error).to eq("第 2/#{total} 段起失敗（確定未送出），重推會從第 1 段重發：HTTP 400：Bad Request")
    expect(digest.posted_at).to be_nil
    expect(digest.posting_started_at).to be_nil
  end

  it "posted_at 已有值：不呼叫 Telegram，回 already_posted" do
    digest = digest_with(short_md, posted_at: now - 1.hour)
    allow(telegram).to receive(:send_message_detailed)

    expect(publisher.call(digest).status).to eq(:already_posted)
    expect(telegram).not_to have_received(:send_message_detailed)
  end

  # zhaocaimao_push_fix_spec.md P2：一句 SQL 完成檢查＋上鎖；鎖超過 stale_secs 視為過期可接手。
  # 時間一律以資料庫 now() 為準（transactional test 內 now() 固定為交易開始時間）。
  describe "推送鎖（原子搶鎖＋失效接手）" do
    let(:stale_secs) { described_class.stale_secs }

    def db_now = NewsDigest.connection.select_value("SELECT now()")

    def set_lock_age(digest, seconds)
      NewsDigest.where(id: digest.id).update_all([ "posting_started_at = now() - make_interval(secs => ?)", seconds ])
    end

    it "stale_secs 預設 600（P3 實測 T=1.559 秒，max(600, 5×T)），可由 NEWS_DIGEST_PUSH_STALE_SECS 覆寫" do
      expect(described_class::DEFAULT_STALE_SECS).to eq(600)
      stub_const("ENV", ENV.to_h.merge("NEWS_DIGEST_PUSH_STALE_SECS" => "900"))
      expect(described_class.stale_secs).to eq(900)
    end

    it "test_lock_blocks_concurrent：同一筆連搶兩次，第二次影響筆數是 0" do
      digest = digest_with(short_md)

      expect(described_class.claim_lock(digest.id)).to include(acquired: true, previous_started_at: nil)
      expect(described_class.claim_lock(digest.id)).to eq(acquired: false, previous_started_at: nil, token: nil)
    end

    it "令牌是 DB 實際存下的值（微秒）：寫入後立刻用令牌清鎖成功（P2 r2 使用者附帶條件）" do
      digest = digest_with(short_md)

      token = described_class.claim_lock(digest.id)[:token]

      expect(token).to eq(digest.reload.posting_started_at)
      expect(token.nsec % 1000).to eq(0) # 微秒精度，沒有奈秒尾數
      expect(NewsDigest.where(id: digest.id, posting_started_at: token).update_all(posting_started_at: nil)).to eq(1)
      expect(digest.reload.posting_started_at).to be_nil
    end

    # 質詢 1(b)：A 的鎖過期被 B 接手後，A 結束時不清 B 的鎖、也不蓋掉結果。
    def taken_over_during_send(digest, response)
      allow(telegram).to receive(:send_message_detailed) do
        NewsDigest.where(id: digest.id).update_all(posting_started_at: Time.zone.local(2026, 11, 16, 21, 30, 0, 123_456))
        response
      end
    end

    it "A 發送途中鎖被 B 接手、A 發送成功：A 不寫 posted_at、不清 B 的鎖，回 lock_lost" do
      digest = digest_with(short_md)
      taken_over_during_send(digest, { ok: true, message_id: 1, error: nil })

      result = publisher.call(digest)

      expect(result.status).to eq(:lock_lost)
      digest.reload
      expect(digest.posted_at).to be_nil
      expect(digest.posting_started_at).to eq(Time.zone.local(2026, 11, 16, 21, 30, 0, 123_456))
    end

    it "A 發送途中鎖被 B 接手、A 發送失敗：A 不寫 post_error、不清 B 的鎖" do
      digest = digest_with(short_md)
      taken_over_during_send(digest, { ok: false, message_id: nil, error: "HTTP 400：x", delivery_unknown: false })

      expect(publisher.call(digest).status).to eq(:lock_lost)
      digest.reload
      expect(digest.post_error).to be_nil
      expect(digest.posting_started_at).to eq(Time.zone.local(2026, 11, 16, 21, 30, 0, 123_456))
    end

    it "test_lock_takeover_when_stale：posting_started_at = now() − (stale_secs + 1) → 搶鎖成功，寫 warn log（含舊值與 stale_secs）" do
      digest = digest_with(short_md)
      set_lock_age(digest, stale_secs + 1)
      old = digest.reload.posting_started_at
      allow(Rails.logger).to receive(:warn)

      claim = described_class.claim_lock(digest.id)

      expect(claim[:acquired]).to be(true)
      expect(claim[:previous_started_at]).to be_within(0.001).of(old)
      expect(digest.reload.posting_started_at).to be_within(0.001).of(db_now)
      expect(Rails.logger).to have_received(:warn)
        .with(a_string_including("接手過期的推送鎖", "digest=#{digest.id}", "previous_posting_started_at=#{old.iso8601(6)}",
                                 "stale_secs=#{stale_secs}"))
    end

    it "test_lock_not_taken_when_fresh：posting_started_at = now() − (stale_secs − 60) → 搶鎖失敗，鎖不變" do
      digest = digest_with(short_md)
      set_lock_age(digest, stale_secs - 60)
      before = digest.reload.posting_started_at

      expect(described_class.claim_lock(digest.id)[:acquired]).to be(false)
      expect(digest.reload.posting_started_at).to eq(before)
    end

    it "test_lock_cleared_on_exception：發送時拋出例外 → 保底轉成失敗（結果不明），記類別與 backtrace，posting_started_at 是 NULL" do
      digest = digest_with(short_md)
      allow(telegram).to receive(:send_message_detailed).and_raise(Errno::ECONNRESET, "peer reset")
      allow(Rails.logger).to receive(:error)

      result = publisher.call(digest)

      expect(result.status).to eq(:failed)
      digest.reload
      expect(digest.post_error)
        .to eq("第 1/1 段起失敗（結果不明，可能已送出），重推會從第 1 段重發：Errno::ECONNRESET：Connection reset by peer - peer reset")
      expect(digest.posting_started_at).to be_nil
      expect(Rails.logger).to have_received(:error)
        .with(a_string_matching(/發送時發生非預期例外 Errno::ECONNRESET: .*peer reset\n.*news_digest_publisher_spec\.rb/m))
    end

    it "發送迴圈之外（迴圈開始前）丟出例外：例外照樣往上丟，posting_started_at 仍由 ensure 清掉" do
      digest = digest_with(short_md)
      allow(NewsDigestTelegramFormat).to receive(:chunks).and_raise(ArgumentError, "format boom")
      allow(telegram).to receive(:send_message_detailed)

      expect { publisher.call(digest) }.to raise_error(ArgumentError, "format boom")
      expect(telegram).not_to have_received(:send_message_detailed)
      expect(digest.reload.posting_started_at).to be_nil
    end

    it "TelegramService 回報 delivery_unknown（讀取逾時）：post_error 標明「結果不明，可能已送出」" do
      digest = digest_with(short_md)
      allow(telegram).to receive(:send_message_detailed)
        .and_return({ ok: false, message_id: nil, error: "Net::ReadTimeout：Net::ReadTimeout", delivery_unknown: true })

      publisher.call(digest)

      expect(digest.reload.post_error)
        .to eq("第 1/1 段起失敗（結果不明，可能已送出），重推會從第 1 段重發：Net::ReadTimeout：Net::ReadTimeout")
    end

    it "未過期的鎖（另一個請求正在推送）：call 不呼叫 Telegram，提示「推送進行中」，不清掉對方的鎖" do
      digest = digest_with(short_md)
      set_lock_age(digest, 5)
      before = digest.reload.posting_started_at
      allow(telegram).to receive(:send_message_detailed).and_return({ ok: true, message_id: 1, error: nil })

      result = publisher.call(digest)

      expect(result.status).to eq(:in_progress)
      expect(result.error).to eq("推送進行中")
      expect(telegram).not_to have_received(:send_message_detailed)
      expect(digest.reload.posting_started_at).to eq(before)
    end

    it "過期的鎖：call 接手並送出，結束後清掉鎖" do
      digest = digest_with(short_md)
      set_lock_age(digest, stale_secs + 1)
      allow(telegram).to receive(:send_message_detailed).and_return({ ok: true, message_id: 1, error: nil })

      expect(publisher.call(digest).status).to eq(:posted)
      expect(digest.reload.posting_started_at).to be_nil
    end
  end

  it "記憶體裡的 digest 過時（DB 已被另一個請求推送完成）：條件更新搶不到，不呼叫 Telegram" do
    digest = digest_with(short_md)
    NewsDigest.where(id: digest.id).update_all(posted_at: now - 1.minute)
    allow(telegram).to receive(:send_message_detailed)

    expect(publisher.call(digest).status).to eq(:in_progress)
    expect(telegram).not_to have_received(:send_message_detailed)
  end

  describe "設定未齊全（不注入 telegram，走 ENV）" do
    it "ZHAOCAIMAO_CHAT_ID 未設定：回 not_configured 與明確訊息，不搶佔、不發送" do
      stub_const("ENV", ENV.to_h.merge("ZHAOCAIMAO_CHAT_ID" => "", "TELEGRAM_BOT_TOKEN" => "1:T"))
      digest = digest_with(short_md)

      result = described_class.new(now: -> { now }).call(digest)

      expect(result.status).to eq(:not_configured)
      expect(result.error).to eq("ZHAOCAIMAO_CHAT_ID 未設定，無法推送到招財貓頻道")
      expect(digest.reload.posting_started_at).to be_nil
      expect(WebMock).not_to have_requested(:post, %r{api\.telegram\.org})
    end

    it "TELEGRAM_BOT_TOKEN 未設定：回 not_configured，不丟例外" do
      stub_const("ENV", ENV.to_h.merge("ZHAOCAIMAO_CHAT_ID" => "@zhaocaimao", "TELEGRAM_BOT_TOKEN" => ""))

      result = described_class.new(now: -> { now }).call(digest_with(short_md))

      expect(result.status).to eq(:not_configured)
      expect(result.error).to eq("TELEGRAM_BOT_TOKEN is not set，無法推送到招財貓頻道")
    end

    it "設定齊全：chat_id 用 ZHAOCAIMAO_CHAT_ID，真的打 Telegram sendMessage（WebMock）" do
      stub_const("ENV", ENV.to_h.merge("ZHAOCAIMAO_CHAT_ID" => "@zhaocaimao", "TELEGRAM_BOT_TOKEN" => "1:T"))
      stub_request(:post, "https://api.telegram.org/bot1:T/sendMessage")
        .to_return(status: 200, body: { ok: true, result: { message_id: 99 } }.to_json)

      result = described_class.new(now: -> { now }).call(digest_with(short_md))

      expect(result.message_ids).to eq([ 99 ])
      expect(WebMock).to have_requested(:post, "https://api.telegram.org/bot1:T/sendMessage")
        .with(body: hash_including("chat_id" => "@zhaocaimao", "parse_mode" => "HTML", "disable_web_page_preview" => true))
    end
  end
end
