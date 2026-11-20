# frozen_string_literal: true

require "rails_helper"
require "rake"

# watchlist-news-digest.md P6：rake news_digest:run（pm2 每 15 分鐘觸發）。
# sidecar（MarketwatchQuoteNewsFetcher）與 Telegram 一律 stub；推送走真的 NewsDigestPublisher，
# 確認它的「推送結束 … message_ids=[…]」會出現在 stdout（pm2 logs 收的是 stdout）。
RSpec.describe "news_digest:run", type: :task do
  let(:task)     { Rake::Task["news_digest:run"] }
  let(:et)       { Time.find_zone("America/New_York") }
  let(:email)    { "digest-admin@example.com" }
  let(:fetcher)  { instance_double(MarketwatchQuoteNewsFetcher) }
  let(:telegram) { instance_double(TelegramService) }

  def payload(now)
    item = { "title" => "Nvidia [NVDA] beats (again)", "url" => "https://www.wsj.com/nvda",
             "ts" => ((now - 1.hour).to_f * 1000).to_i, "source" => "WSJ", "host" => "wsj.com" }
    { "status" => "success",
      "results" => { "TSM" => { "quote_url" => "https://www.marketwatch.com/investing/stock/tsm",
                                "items" => [ item ], "skipped" => 0 } } }
  end

  # 回傳 [stdout, 結束碼]；task 內 exit 1 會丟 SystemExit。
  def invoke
    original = $stdout
    $stdout  = StringIO.new
    status   = 0
    begin
      task.invoke
    rescue SystemExit => e
      status = e.status
    end
    [ $stdout.string, status ]
  ensure
    $stdout = original
    task.reenable
  end

  before do
    Rails.application.load_tasks unless Rake::Task.task_defined?("news_digest:run")
    task.reenable
    MarketHoliday.create!(date: Date.new(2026, 11, 26), name: "Thanksgiving Day", kind: "closed")
    create(:price_alert, user: create(:user, email: email), symbol: "TSM")
    stub_const("ENV", ENV.to_h.merge("NEWS_DIGEST_USER_EMAIL" => email, "ZHAOCAIMAO_CHAT_ID" => "-1009999999999"))
    allow(MarketwatchQuoteNewsFetcher).to receive(:new).and_return(fetcher)
    allow(fetcher).to receive(:call) { payload(Time.current) }
    allow(TelegramService).to receive(:new).and_return(telegram)
    allow(telegram).to receive(:send_message_detailed).and_return({ ok: true, message_id: 2705 })
  end

  it "休市日（感恩節）：非爬取時段，略過，不啟動 sidecar" do
    travel_to(et.parse("2026-11-26 10:00")) do
      out, status = invoke

      expect(out).to include("非爬取時段，略過")
      expect(status).to eq(0)
    end
    expect(fetcher).not_to have_received(:call)
    expect(NewsDigest.count).to eq(0)
  end

  it "交易日 07:59 ET：略過，不啟動 sidecar" do
    travel_to(et.parse("2026-11-30 07:59")) do
      out, status = invoke

      expect(out).to include("非爬取時段，略過")
      expect(status).to eq(0)
    end
    expect(fetcher).not_to have_received(:call)
  end

  it "交易日 08:00 ET：產生並推送，stdout 有推送結束與 message_ids" do
    travel_to(et.parse("2026-11-30 08:00")) do
      out, status = invoke

      expect(status).to eq(0)
      expect(out).to match(/推送結束 status=posted elapsed_secs=\d+\.\d{3} message_ids=\[2705\]/)
      expect(out).to include("已產生並推送")
      expect(out).not_to include("-1009999999999")
    end
    digest = NewsDigest.sole
    expect(digest.trading_date).to eq(Date.new(2026, 11, 30))
    expect(digest).to be_posted
    expect(fetcher).to have_received(:call).with(%w[TSM]).once
    expect(telegram).to have_received(:send_message_detailed).once
  end

  it "同一交易日連跑兩次：第二次今日已產生，略過，不再爬也不再推" do
    travel_to(et.parse("2026-11-30 08:00")) { invoke }
    travel_to(et.parse("2026-11-30 08:15")) do
      out, status = invoke

      expect(out).to include("今日已產生，略過")
      expect(status).to eq(0)
    end
    expect(fetcher).to have_received(:call).once
    expect(telegram).to have_received(:send_message_detailed).once
    expect(NewsDigest.count).to eq(1)
  end

  it "手動產生但未推送：排程不補推（2026-11-20 使用者裁示）" do
    travel_to(et.parse("2026-11-30 09:00")) do
      NewsDigest.create_or_fetch_today!({ markdown: "# 手動", tickers: %w[TSM], generated_at: Time.current })
      out, status = invoke

      expect(out).to include("今日已產生，略過")
      expect(status).to eq(0)
    end
    expect(fetcher).not_to have_received(:call)
    expect(telegram).not_to have_received(:send_message_detailed)
    expect(NewsDigest.sole).not_to be_posted
  end

  it "sidecar 頂層 error：記原因、exit 1、不寫入" do
    allow(fetcher).to receive(:call).and_return({ "status" => "error", "error" => "CDP 9222 不在線，未啟動新聞爬蟲" })
    travel_to(et.parse("2026-11-30 08:00")) do
      out, status = invoke

      expect(out).to include("未產生快報：").and include("CDP 9222 不在線")
      expect(status).to eq(1)
    end
    expect(NewsDigest.count).to eq(0)
    expect(telegram).not_to have_received(:send_message_detailed)
  end

  it "跑 service 期間別人先寫入（created: false）：今日已產生，略過，不推送" do
    allow(fetcher).to receive(:call) do
      NewsDigest.create_or_fetch_today!({ markdown: "# 手動", tickers: %w[TSM], generated_at: Time.current })
      payload(Time.current)
    end
    travel_to(et.parse("2026-11-30 08:00")) do
      out, status = invoke

      expect(out).to include("今日已產生，略過")
      expect(status).to eq(0)
    end
    expect(NewsDigest.sole.markdown).to eq("# 手動")
    expect(telegram).not_to have_received(:send_message_detailed)
  end

  it "推送失敗：exit 1，stdout 有推送失敗原因，快報保留未推送" do
    allow(telegram).to receive(:send_message_detailed)
      .and_return({ ok: false, message_id: nil, error: "Bad Request: chat not found" })
    travel_to(et.parse("2026-11-30 08:00")) do
      out, status = invoke

      expect(status).to eq(1)
      expect(out).to include("推送失敗（failed）").and include("chat not found")
    end
    expect(NewsDigest.sole).not_to be_posted
  end
end
