# frozen_string_literal: true

require "rails_helper"

# watchlist-news-digest.md 硬規則 2（修補 01、03）：Rails 呼叫 MarketWatch 新聞 sidecar。
# CDP 預檢 → ScraperSlots → TimedCapture（240 秒）→ stdout JSON → status 白名單。
RSpec.describe MarketwatchQuoteNewsFetcher do
  subject(:fetcher) { described_class.new }

  def captured(stdout:, success: true, stderr: "")
    TimedCapture::Result.new(stdout: stdout, stderr: stderr,
                             status: instance_double(Process::Status, success?: success), timed_out: false)
  end

  before { allow(fetcher).to receive(:cdp_available?).and_return(true) }

  it "以 python3＋腳本＋--tickers 執行、時限 240 秒、chdir Rails.root，並先取 ScraperSlots 名額" do
    expect(ScraperSlots).to receive(:with_slot).and_call_original
    expect(TimedCapture).to receive(:call)
      .with("python3", Rails.root.join("lib/marketwatch_scrapers/quote_news_scraper.py").to_s,
            "--tickers", "TSM,UMC", "--mode", "list", timeout: 240, chdir: Rails.root.to_s)
      .and_return(captured(stdout: '{"status":"success","results":{}}'))

    expect(fetcher.call(%w[TSM UMC])).to eq("status" => "success", "results" => {})
  end

  %w[success partial error].each do |status|
    it "status=#{status} 原樣回傳" do
      allow(TimedCapture).to receive(:call).and_return(captured(stdout: %({"status":"#{status}","results":{}})))

      expect(fetcher.call(%w[TSM])["status"]).to eq(status)
    end
  end

  it "CDP 9222 不在線：不啟動 sidecar，回 error" do
    allow(fetcher).to receive(:cdp_available?).and_return(false)
    expect(TimedCapture).not_to receive(:call)

    expect(fetcher.call(%w[TSM])).to include("status" => "error", "error" => a_string_including("CDP 9222 不在線"))
  end

  it "逾時：回 error" do
    allow(TimedCapture).to receive(:call)
      .and_return(TimedCapture::Result.new(stdout: "", stderr: "", status: nil, timed_out: true))

    expect(fetcher.call(%w[TSM])).to include("status" => "error", "error" => a_string_including("240"))
  end

  it "非 0 結束：回 error（帶 stderr）" do
    allow(TimedCapture).to receive(:call).and_return(captured(stdout: "", success: false, stderr: "Traceback boom"))

    expect(fetcher.call(%w[TSM])).to include("status" => "error", "error" => a_string_including("Traceback boom"))
  end

  it "stdout 不是 JSON：回 error" do
    allow(TimedCapture).to receive(:call).and_return(captured(stdout: "not json"))

    expect(fetcher.call(%w[TSM])).to include("status" => "error", "error" => a_string_including("JSON"))
  end

  it "白名單以外的 status：回 error，不當成成功" do
    allow(TimedCapture).to receive(:call).and_return(captured(stdout: '{"status":"weird","results":{}}'))

    expect(fetcher.call(%w[TSM])).to include("status" => "error", "error" => a_string_including("weird"))
  end
end
