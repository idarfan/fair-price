# frozen_string_literal: true

require "rails_helper"

# watchlist-news-digest.md P2：讀 admin 到價通知清單前 N 檔 → 選稿 → Markdown。
# sidecar（MarketwatchQuoteNewsFetcher）一律 stub；「現在」固定。
RSpec.describe NewsDigestService do
  let(:now)     { Time.zone.parse("2026-11-12 09:00") }                       # 台北 2026-11-12 09:00
  let(:email)   { "digest-admin@example.com" }
  let(:user)    { create(:user, email: email) }
  let(:fetcher) { instance_double(MarketwatchQuoteNewsFetcher) }

  def service(**opts) = described_class.new(now: now, fetcher: fetcher, user_email: email, **opts)

  def alerts(*symbols)
    symbols.each_with_index { |sym, i| create(:price_alert, user: user, symbol: sym).update_column(:position, i) }
  end

  # ts 以「現在」往前推的小時數表示
  def item(title, host:, hours_ago:, source: "SRC", url: nil)
    { "title" => title, "url" => url || "https://www.#{host}/#{title.parameterize}",
      "ts" => ((now - hours_ago.hours).to_f * 1000).to_i, "source" => source, "host" => host }
  end

  # payload("TSM" => ok(...)) 不加大括號時，Ruby 3 會把字串鍵收進 **rest；加大括號則走 results。
  def payload(results = nil, status: "success", **rest) = { "status" => status, "results" => results || rest }

  def ok(*items) = { "quote_url" => "https://www.marketwatch.com/investing/stock/x", "items" => items, "skipped" => 0 }

  def section(markdown, ticker)
    markdown[/^## #{ticker}\n(.*?)(?=^## |^_僅供參考)/m, 1].to_s
  end

  describe "#tickers" do
    it "依 position 取前 N 檔，同代號去重後再取，已觸發（active=false）也列入" do
      alerts("TSM", "TSM", "UMC", "SQQQ", "PK")
      user.price_alerts.find_by(symbol: "SQQQ").update!(active: false, triggered_at: now)

      expect(service.tickers).to eq(%w[TSM UMC SQQQ])
      expect(service(n: 2).tickers).to eq(%w[TSM UMC])
    end

    it "只讀指定 email 的使用者，不混入別人的清單" do
      alerts("TSM")
      create(:price_alert, user: create(:user), symbol: "NVDA").update_column(:position, -1)

      expect(service.tickers).to eq(%w[TSM])
    end
  end

  describe "#call" do
    before { alerts("TSM", "UMC", "SQQQ") }

    it "Markdown 固定格式：標題列、來源說明、每檔章節、免責聲明" do
      allow(fetcher).to receive(:call).with(%w[TSM UMC SQQQ]).and_return(payload(
        "TSM" => ok(item("A", host: "wsj.com", hours_ago: 1)),
        "UMC" => ok(item("B", host: "fool.com", hours_ago: 2)),
        "SQQQ" => ok(item("C", host: "zacks.com", hours_ago: 3))
      ))
      result = service.call

      expect(result.status).to eq("success")
      expect(result.tickers).to eq(%w[TSM UMC SQQQ])
      lines = result.markdown.lines.map(&:chomp).reject(&:empty?)
      expect(lines.first).to eq("# 🐱 招財貓新聞快報｜2026-11-12 09:00")
      expect(lines[1]).to eq("> 來源：到價通知清單前 3 檔 × MarketWatch 相關新聞（台北時間）")
      expect(lines.grep(/^## /)).to eq([ "## TSM", "## UMC", "## SQQQ" ])
      expect(lines.last).to eq("_僅供參考，不構成投資建議_")
    end

    it "過期文章（早於 now − days）被丟棄，不補舊聞" do
      allow(fetcher).to receive(:call).and_return(payload(
        "TSM" => ok(item("Fresh", host: "wsj.com", hours_ago: 24 * 6), item("Stale", host: "wsj.com", hours_ago: 24 * 8)),
        "UMC" => ok, "SQQQ" => ok
      ))
      tsm = section(service.call.markdown, "TSM")

      expect(tsm).to include("Fresh")
      expect(tsm).not_to include("Stale")
    end

    it "Dow Jones 網域優先（各自新到舊），取前 per 篇" do
      allow(fetcher).to receive(:call).and_return(payload(
        "TSM" => ok(item("Other newest", host: "tipranks.com", hours_ago: 1),
                    item("WSJ older", host: "wsj.com", hours_ago: 30),
                    item("Barrons newer", host: "barrons.com", hours_ago: 5),
                    item("Other older", host: "fool.com", hours_ago: 10)),
        "UMC" => ok, "SQQQ" => ok
      ))
      titles = section(service.call.markdown, "TSM").scan(/\*\*\[(.+?)\]/).flatten

      expect(titles).to eq([ "Barrons newer", "WSJ older", "Other newest" ])
    end

    it "同 URL 去重" do
      dup = item("Same", host: "wsj.com", hours_ago: 2, url: "https://www.wsj.com/same")
      allow(fetcher).to receive(:call).and_return(payload("TSM" => ok(dup, dup.merge("title" => "Same again")), "UMC" => ok, "SQQQ" => ok))

      expect(section(service.call.markdown, "TSM").scan("https://www.wsj.com/same").size).to eq(1)
    end

    it "不足 per 篇照實列出；0 篇顯示「近期無相關新聞」" do
      allow(fetcher).to receive(:call).and_return(payload(
        "TSM" => ok(item("Only one", host: "wsj.com", hours_ago: 1)), "UMC" => ok, "SQQQ" => ok
      ))
      md = service.call.markdown

      expect(section(md, "TSM").scan(/^\d+\. /).size).to eq(1)
      expect(section(md, "UMC").strip).to eq("近期無相關新聞")
    end

    it "時區：ts=1794374940000 顯示為台北 11/11 13:29；source 空白以 host 補位（去 www.）" do
      allow(fetcher).to receive(:call).and_return(payload(
        "TSM" => ok({ "title" => "TSMC Approves", "url" => "https://www.wsj.com/x", "ts" => 1794374940000,
                      "source" => "", "host" => "www.tipranks.com" }),
        "UMC" => ok, "SQQQ" => ok
      ))

      expect(section(service.call.markdown, "TSM")).to include("   - tipranks.com｜11/11 13:29")
    end

    it "標題與 sidecar 回傳逐字相同；每則只有「標題連結」與「來源｜時間」兩行" do
      title = "Individual investors are shifting from ‘buying dips’ to ‘selling rips’ — a very long headline that must not be truncated or translated"
      allow(fetcher).to receive(:call).and_return(payload(
        "TSM" => ok(item(title, host: "marketwatch.com", hours_ago: 1, source: "JOSEPH ADINOLFI", url: "https://www.marketwatch.com/story/x")),
        "UMC" => ok, "SQQQ" => ok
      ))
      body = section(service.call.markdown, "TSM").lines.map(&:chomp).reject(&:empty?)

      expect(body).to eq([ "1. **[#{title}](https://www.marketwatch.com/story/x)**",
                          "   - JOSEPH ADINOLFI｜#{(now - 1.hour).in_time_zone('Asia/Taipei').strftime('%m/%d %H:%M')}" ])
    end

    it "partial：單一代號 error 時其他代號照常輸出，失敗代號依類型標示" do
      allow(fetcher).to receive(:call).and_return(payload(
        { "TSM" => ok(item("Works", host: "wsj.com", hours_ago: 1)),
          "UMC" => { "error" => "time_budget_exceeded" },
          "SQQQ" => { "error" => "not_found" } }, status: "partial"
      ))
      result = service.call

      expect(result.status).to eq("partial")
      expect(section(result.markdown, "TSM")).to include("Works")
      expect(section(result.markdown, "UMC").strip).to eq("⚠️ 逾時未取得")
      expect(section(result.markdown, "SQQQ").strip).to eq("⚠️ 抓取失敗")
    end

    # 修補 04：區塊之間空一行，kramdown（與 MarkdownRendering 相同的 GFM 輸入）渲染結構正確。
    it "kramdown 渲染：blockquote 只含來源說明那一行，h2 數量等於代號數" do
      allow(fetcher).to receive(:call).and_return(payload(
        "TSM" => ok(item("A", host: "wsj.com", hours_ago: 1)), "UMC" => ok, "SQQQ" => { "error" => "not_found" }
      ))
      html = Nokogiri::HTML(Kramdown::Document.new(service.call.markdown, input: "GFM").to_html)

      quotes = html.css("blockquote")
      expect(quotes.size).to eq(1)
      expect(quotes.first.text.strip).to eq("來源：到價通知清單前 3 檔 × MarketWatch 相關新聞（台北時間）")
      expect(html.css("h2").map(&:text)).to eq(%w[TSM UMC SQQQ])
    end

    it "每檔段落：## 代號與內容之間空一行（核准的固定格式）" do
      allow(fetcher).to receive(:call).and_return(payload("TSM" => ok(item("A", host: "wsj.com", hours_ago: 1)), "UMC" => ok, "SQQQ" => ok))

      expect(service.call.markdown).to include("## TSM\n\n1. **[A](").and include("## UMC\n\n近期無相關新聞")
    end

    it "標題含 [ ] ( )、網址含 ( )：跳脫後 kramdown 渲染的 <a> 文字逐字等於原標題，href 的括號編碼" do
      title = "Nvidia [NVDA] beats (again)"
      url   = "https://www.wsj.com/articles/nvidia_(earnings)"
      allow(fetcher).to receive(:call).and_return(payload(
        "TSM" => ok(item(title, host: "wsj.com", hours_ago: 1, url: url)), "UMC" => ok, "SQQQ" => ok
      ))
      markdown = service.call.markdown
      link = Nokogiri::HTML(Kramdown::Document.new(markdown, input: "GFM").to_html).at_css("h2 + ol a")

      expect(markdown).to include('**[Nvidia \[NVDA\] beats (again)](https://www.wsj.com/articles/nvidia_%28earnings%29)**')
      expect(link.text).to eq(title)
      expect(link["href"]).to eq("https://www.wsj.com/articles/nvidia_%28earnings%29")
    end

    it "標題含反斜線：跳脫後渲染仍逐字相同" do
      title = 'Odd \ slash [x]'
      allow(fetcher).to receive(:call).and_return(payload("TSM" => ok(item(title, host: "wsj.com", hours_ago: 1, url: "https://www.wsj.com/a")), "UMC" => ok, "SQQQ" => ok))
      link = Nokogiri::HTML(Kramdown::Document.new(service.call.markdown, input: "GFM").to_html).at_css("h2 + ol a")

      expect(link.text).to eq(title)
    end

    it "sidecar 回 error：不產生 Markdown，回傳錯誤原因" do
      allow(fetcher).to receive(:call).and_return({ "status" => "error", "error" => "all tickers failed", "results" => {} })
      result = service.call

      expect(result.status).to eq("error")
      expect(result.markdown).to be_nil
      expect(result.error).to eq("all tickers failed")
    end
  end

  it "找不到指定 email 的使用者：回 error，不呼叫 sidecar" do
    allow(fetcher).to receive(:call)
    result = described_class.new(now: now, fetcher: fetcher, user_email: "nobody@example.com").call

    expect(result.status).to eq("error")
    expect(result.error).to include("nobody@example.com")
    expect(fetcher).not_to have_received(:call)
  end

  it "清單是空的：回 error，不呼叫 sidecar" do
    user
    allow(fetcher).to receive(:call)
    result = service.call

    expect(result.status).to eq("error")
    expect(fetcher).not_to have_received(:call)
  end
end
