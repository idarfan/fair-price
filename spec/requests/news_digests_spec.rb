# frozen_string_literal: true

require "rails_helper"

# watchlist-news-digest.md P4（硬規則 6：request spec 必交，涵蓋 route → controller → service）。
# sidecar 只 stub 最底層的 MarketwatchQuoteNewsFetcher#call，NewsDigestService 照真的跑。
RSpec.describe "招財貓新聞快報 /watchlist/news_digests", type: :request do
  let(:admin_email) { "digest-admin@example.com" }
  let(:admin) do
    create(:user, email: admin_email, admin: true, status: :enabled, totp_enabled: true,
                  totp_secret: AuthHelpers::DEFAULT_TOTP_SECRET)
  end
  let(:fetched) do
    { "status" => "success", "results" => {
      "TSM" => { "quote_url" => "https://www.marketwatch.com/investing/stock/tsm", "skipped" => 0,
                 "items" => [ { "title" => "TSMC Approves Up to $1 Billion Investment Plan", "url" => "https://www.wsj.com/x",
                                "ts" => (Time.current.to_f * 1000).to_i, "source" => "THE WALL STREET JOURNAL", "host" => "wsj.com" } ] }
    } }
  end

  def sign_in_admin = sign_in_and_pass_totp!(user: admin)

  before do
    stub_const("ENV", ENV.to_h.merge("NEWS_DIGEST_USER_EMAIL" => admin_email))
    create(:price_alert, user: admin, symbol: "TSM")
  end

  describe "/watchlist 頁首入口（隱性掛載）" do
    it "admin：頁首有「📰 新聞快報」，連到 /watchlist/news_digests", :skip_auto_auth do
      sign_in_and_pass_totp!(user: admin)
      get "/watchlist"

      link = Nokogiri::HTML(response.body).at_css("a[data-news-digest-entry]")
      expect(link.text).to eq("📰 新聞快報")
      expect(link["href"]).to eq("/watchlist/news_digests")
    end

    it "非 admin：看不到入口（點了也只會 404）" do
      get "/watchlist"

      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML(response.body).at_css("a[data-news-digest-entry]")).to be_nil
    end
  end

  describe "權限" do
    it "未登入：被擋（不回 200）", :skip_auto_auth do
      get "/watchlist/news_digests"

      expect(response).not_to have_http_status(:ok)
      expect(response.body).not_to include("新聞快報")
    end

    it "非 admin 登入：index、show、create 都回 404，且不呼叫 service" do
      digest = NewsDigest.create!(trading_date: Date.new(2026, 11, 12), markdown: "# x", tickers: [ "TSM" ], generated_at: Time.current)
      expect(NewsDigestService).not_to receive(:new)

      get "/watchlist/news_digests"
      expect(response).to have_http_status(:not_found)
      get "/watchlist/news_digests/#{digest.id}"
      expect(response).to have_http_status(:not_found)
      post "/watchlist/news_digests"
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "admin", :skip_auto_auth do
    before { sign_in_admin }

    describe "GET index" do
      it "回 200；爬取時段內顯示可送出的「立即產生」（送出後鎖住）" do
        allow(MarketCalendar).to receive(:crawl_allowed?).and_return(true)
        get "/watchlist/news_digests"

        expect(response).to have_http_status(:ok)
        page = Nokogiri::HTML(response.body)
        form = page.at_css('form[action="/watchlist/news_digests"][data-behavior="submit-once"]')
        expect(form).to be_present
        expect(form.at_css("button[data-news-digest-generate]")["disabled"]).to be_nil
      end

      it "非爬取時段：按鈕 disabled，顯示下次可爬取的美東／台北時間" do
        allow(MarketCalendar).to receive_messages(crawl_allowed?: false,
                                                  next_crawl_window: Time.find_zone!("America/New_York").local(2026, 11, 30, 8, 0))
        get "/watchlist/news_digests"

        page = Nokogiri::HTML(response.body)
        expect(page.at_css("button[data-news-digest-generate]")["disabled"]).to be_present
        expect(page.at_css("[data-news-digest-next-window]").text)
          .to eq("非爬取時段，下次可爬取：11/30 08:00 美東／11/30 21:00 台北")
      end

      it "今日已有快報：顯示「查看今日快報」" do
        today = NewsDigest.create!(trading_date: NewsDigest.current_trading_date, markdown: "# x", tickers: [ "TSM" ],
                                   generated_at: Time.current)
        get "/watchlist/news_digests"

        link = Nokogiri::HTML(response.body).at_css("a[data-news-digest-today]")
        expect(link.text).to eq("查看今日快報")
        expect(link["href"]).to eq("/watchlist/news_digests/#{today.id}")
      end
    end

    describe "GET show" do
      it "回 200，渲染 Markdown；標題裡的 HTML 會被 sanitizer 移除" do
        digest = NewsDigest.create!(trading_date: Date.new(2026, 11, 12), tickers: [ "TSM" ], generated_at: Time.current,
                                    markdown: "# 🐱 招財貓新聞快報\n\n## TSM\n\n1. **[Evil <script>alert(1)</script> title](https://www.wsj.com/x)**\n   - WSJ｜11/11 13:29\n")
        get "/watchlist/news_digests/#{digest.id}"

        expect(response).to have_http_status(:ok)
        body = Nokogiri::HTML(response.body).at_css("[data-news-digest-body]")
        expect(body.at_css("h2").text).to eq("TSM")
        expect(body.to_html).not_to include("<script")
        link = body.at_css("a")
        expect(link["href"]).to eq("https://www.wsj.com/x")
        expect(link["rel"]).to eq("noopener noreferrer")
      end
    end

    describe "POST publish（P5）" do
      let(:tg_url) { "https://api.telegram.org/bot1:T/sendMessage" }
      let(:digest) do
        NewsDigest.create!(trading_date: Date.new(2026, 11, 16), tickers: [ "TSM" ], generated_at: Time.current,
                           markdown: file_fixture("news_digest/digest.md").read)
      end

      before { stub_const("ENV", ENV.to_h.merge("NEWS_DIGEST_USER_EMAIL" => admin_email, "ZHAOCAIMAO_CHAT_ID" => "@zhaocaimao", "TELEGRAM_BOT_TOKEN" => "1:T")) }

      it "未推送：show 頁有「推送到招財貓」（submit-once）；POST 後送出 Telegram、寫入 posted_at，show 改顯示「已推送」" do
        stub_request(:post, tg_url).to_return(status: 200, body: { ok: true, result: { message_id: 5 } }.to_json)
        get "/watchlist/news_digests/#{digest.id}"
        form = Nokogiri::HTML(response.body).at_css(%(form[action="/watchlist/news_digests/#{digest.id}/publish"][data-behavior="submit-once"]))
        expect(form.at_css("button[data-news-digest-publish]").text).to eq("推送到招財貓")

        post "/watchlist/news_digests/#{digest.id}/publish"

        expect(response).to redirect_to("/watchlist/news_digests/#{digest.id}")
        expect(flash[:notice]).to eq("已推送到招財貓（1 段）")
        expect(WebMock).to have_requested(:post, tg_url).with(body: hash_including("chat_id" => "@zhaocaimao")).once
        expect(digest.reload.posted_at).to be_present
        follow_redirect!
        page = Nokogiri::HTML(response.body)
        expect(page.at_css("button[data-news-digest-publish]")).to be_nil
        expect(page.at_css("[data-news-digest-posted]").text).to start_with("已推送 ")
      end

      it "posted_at 已有值（舊分頁或直接 POST）：不呼叫 Telegram，提示「已推送過」" do
        digest.update!(posted_at: 1.hour.ago)

        post "/watchlist/news_digests/#{digest.id}/publish"

        expect(WebMock).not_to have_requested(:post, %r{api\.telegram\.org})
        expect(flash[:alert]).to eq("未推送：已推送過")
      end

      it "另一個請求正在推送（posting_started_at 有值）：不呼叫 Telegram" do
        digest.update!(posting_started_at: 3.seconds.ago)

        post "/watchlist/news_digests/#{digest.id}/publish"

        expect(WebMock).not_to have_requested(:post, %r{api\.telegram\.org})
        expect(flash[:alert]).to eq("未推送：推送進行中")
      end

      it "ZHAOCAIMAO_CHAT_ID 未設定：明確提示（不是 500），不搶佔、不呼叫 Telegram" do
        stub_const("ENV", ENV.to_h.merge("ZHAOCAIMAO_CHAT_ID" => ""))

        post "/watchlist/news_digests/#{digest.id}/publish"

        expect(response).to redirect_to("/watchlist/news_digests/#{digest.id}")
        expect(flash[:alert]).to eq("未推送：ZHAOCAIMAO_CHAT_ID 未設定，無法推送到招財貓頻道")
        expect(digest.reload.posting_started_at).to be_nil
        expect(WebMock).not_to have_requested(:post, %r{api\.telegram\.org})
      end

      it "推送失敗：寫入 post_error，show 頁顯示失敗原因，按鈕仍在（可重推）" do
        stub_request(:post, tg_url).to_return(status: 400, body: { ok: false, description: "Bad Request: chat not found" }.to_json)

        post "/watchlist/news_digests/#{digest.id}/publish"
        follow_redirect!

        page = Nokogiri::HTML(response.body)
        expect(page.at_css("[data-news-digest-post-error]").text)
          .to eq("推送失敗原因：第 1/1 段起失敗（確定未送出），重推會從第 1 段重發：HTTP 400：Bad Request: chat not found")
        expect(page.at_css("button[data-news-digest-publish]")).to be_present
        expect(digest.reload.posted_at).to be_nil
      end
    end

    describe "POST create" do
      before { allow(MarketCalendar).to receive(:crawl_allowed?).and_return(true) }

      it "爬取時段內、CDP 在線：呼叫 service（sidecar stub）、寫入 news_digests 並導向 show" do
        allow_any_instance_of(NewsDigestsController).to receive(:cdp_online?).and_return(true)
        expect_any_instance_of(MarketwatchQuoteNewsFetcher).to receive(:call).with([ "TSM" ]).and_return(fetched)

        expect { post "/watchlist/news_digests" }.to change(NewsDigest, :count).by(1)

        digest = NewsDigest.last
        expect(response).to redirect_to("/watchlist/news_digests/#{digest.id}")
        expect(digest.trading_date).to eq(NewsDigest.current_trading_date)
        expect(digest.tickers).to eq([ "TSM" ])
        expect(digest.markdown).to include("## TSM", "TSMC Approves Up to $1 Billion Investment Plan")
      end

      it "非爬取時段：不呼叫 service，導回 index 並提示" do
        allow(MarketCalendar).to receive(:crawl_allowed?).and_return(false)
        expect(NewsDigestService).not_to receive(:new)

        expect { post "/watchlist/news_digests" }.not_to change(NewsDigest, :count)
        expect(response).to redirect_to("/watchlist/news_digests")
        expect(flash[:alert]).to start_with("非爬取時段")
      end

      it "CDP 9222 不在線（CdpPrecheckable）：直接擋下、不呼叫 service，顯示「CDP 9222 不在線」" do
        allow_any_instance_of(NewsDigestsController).to receive(:cdp_online?).and_return(false)
        expect(NewsDigestService).not_to receive(:new)

        expect { post "/watchlist/news_digests" }.not_to change(NewsDigest, :count)
        expect(response).to redirect_to("/watchlist/news_digests")
        expect(flash[:alert]).to include("CDP 9222 不在線")
      end

      it "今日已有快報：不呼叫 service，導向該份" do
        today = NewsDigest.create!(trading_date: NewsDigest.current_trading_date, markdown: "# x", tickers: [ "TSM" ],
                                   generated_at: Time.current)
        expect(NewsDigestService).not_to receive(:new)

        post "/watchlist/news_digests"
        expect(response).to redirect_to("/watchlist/news_digests/#{today.id}")
      end

      it "sidecar 回 error（修補 03 A）：不寫入，導回 index 並顯示原因" do
        allow_any_instance_of(NewsDigestsController).to receive(:cdp_online?).and_return(true)
        allow_any_instance_of(MarketwatchQuoteNewsFetcher).to receive(:call)
          .and_return("status" => "error", "error" => "all tickers failed", "results" => {})

        expect { post "/watchlist/news_digests" }.not_to change(NewsDigest, :count)
        expect(response).to redirect_to("/watchlist/news_digests")
        expect(flash[:alert]).to eq("未產生快報：all tickers failed")
      end

      # 兩個請求撞在一起（P4 r1 質詢 1）：另一個請求在本請求跑 service 的這 ~20 秒內先寫入了今日快報
      def write_today_during_service
        allow_any_instance_of(NewsDigestsController).to receive(:cdp_online?).and_return(true)
        allow_any_instance_of(MarketwatchQuoteNewsFetcher).to receive(:call) do
          NewsDigest.create!(trading_date: NewsDigest.current_trading_date, markdown: "# 另一個請求",
                             tickers: [ "TSM" ], generated_at: Time.current)
          fetched
        end
      end

      it "撞在一起：service 執行期間對方先寫入（RecordInvalid 分支）→ 導向今日快報，不是 500，仍只有 1 筆" do
        write_today_during_service

        post "/watchlist/news_digests"

        today = NewsDigest.for_today
        expect(response).to redirect_to("/watchlist/news_digests/#{today.id}")
        expect(flash[:notice]).to eq("今日快報已產生")
        expect(NewsDigest.count).to eq(1)
        expect(today.markdown).to eq("# 另一個請求")
      end

      it "撞在一起：驗證之後、INSERT 之前對方寫入（RecordNotUnique 分支）→ 導向今日快報，仍只有 1 筆" do
        allow_any_instance_of(ActiveRecord::Validations::UniquenessValidator).to receive(:validate_each)
        write_today_during_service

        post "/watchlist/news_digests"

        expect(response).to redirect_to("/watchlist/news_digests/#{NewsDigest.for_today.id}")
        expect(flash[:notice]).to eq("今日快報已產生")
        expect(NewsDigest.count).to eq(1)
      end
    end
  end
end
