# frozen_string_literal: true

# 招財貓新聞快報清單（watchlist-news-digest.md P4 index）：最近 30 筆＋「立即產生」。
# 按鈕三種狀態：今日已有 →「查看今日快報」；非爬取時段 → disabled＋下次可爬取時間；否則可送出（送出後鎖住防重送）。
class NewsDigests::IndexComponent < ApplicationComponent
  def initialize(digests:, today_digest:, crawl_allowed:, next_window:)
    @digests       = digests
    @today_digest  = today_digest
    @crawl_allowed = crawl_allowed
    @next_window   = next_window
  end

  def view_template
    div(class: "space-y-5", data_news_digests_index: "") do
      render_header
      render_action
      @digests.any? ? render_table : render_empty
    end
  end

  private

  def render_header
    div(class: "flex items-center justify-between") do
      div do
        h1(class: "text-xl font-bold text-gray-900") do
          span(class: "mr-2") { plain("📰") }
          plain("新聞快報")
        end
        p(class: "text-sm text-gray-400 mt-0.5") do
          plain("到價通知清單前 3 檔 × MarketWatch 相關新聞，產生後可推送到招財貓頻道")
        end
      end
      a(href: watchlist_alerts_path, class: "text-sm text-blue-600 hover:underline") { plain("← 回到價通知") }
    end
  end

  def render_action
    div(class: "bg-white rounded-xl border border-gray-100 shadow-sm p-5", data_news_digest_action: "") do
      if @today_digest
        a(href: news_digest_path(@today_digest), data_news_digest_today: "",
          class: "inline-block px-4 py-1.5 bg-emerald-600 text-white text-sm font-medium rounded-lg hover:bg-emerald-700") do
          plain("查看今日快報")
        end
      elsif @crawl_allowed
        render_generate_form
      else
        render_disabled
      end
    end
  end

  def render_generate_form
    form(action: news_digests_path, method: "post", data_behavior: "submit-once",
         data_submitting_text: "產生中…（約 20 秒，請勿重新整理）") do
      input(type: "hidden", name: "authenticity_token", value: helpers.form_authenticity_token)
      button(type: "submit", data_news_digest_generate: "",
             class: "px-4 py-1.5 bg-blue-600 text-white text-sm font-medium rounded-lg hover:bg-blue-700 " \
                    "disabled:opacity-60 disabled:cursor-wait") { plain("立即產生") }
    end
  end

  def render_disabled
    button(type: "button", disabled: true, data_news_digest_generate: "",
           class: "px-4 py-1.5 bg-gray-300 text-white text-sm font-medium rounded-lg cursor-not-allowed") { plain("立即產生") }
    p(class: "text-sm text-gray-500 mt-2", data_news_digest_next_window: "") { plain(next_window_text) }
  end

  def next_window_text
    return "非爬取時段" unless @next_window

    "非爬取時段，下次可爬取：#{@next_window.strftime('%m/%d %H:%M')} 美東／" \
      "#{@next_window.in_time_zone('Asia/Taipei').strftime('%m/%d %H:%M')} 台北"
  end

  def render_table
    div(class: "bg-white rounded-xl border border-gray-100 shadow-sm overflow-x-auto") do
      table(class: "w-full text-sm") do
        thead(class: "bg-gray-50 text-gray-500 text-xs") do
          tr do
            %w[時間（台北） 交易日（美東） 代號 推送].each { |h| th(class: "px-4 py-2 text-left font-medium") { plain(h) } }
          end
        end
        tbody { @digests.each { |digest| render_row(digest) } }
      end
    end
  end

  def render_row(digest)
    tr(class: "border-t border-gray-100", data_news_digest_row: digest.id) do
      td(class: "px-4 py-2") do
        a(href: news_digest_path(digest), class: "text-blue-600 hover:underline") do
          plain(digest.generated_at.in_time_zone("Asia/Taipei").strftime("%Y-%m-%d %H:%M"))
        end
      end
      td(class: "px-4 py-2 text-gray-600") { plain(digest.trading_date.iso8601) }
      td(class: "px-4 py-2 font-mono") { plain(Array(digest.tickers).join(", ")) }
      td(class: "px-4 py-2") { plain(posted_label(digest)) }
    end
  end

  def posted_label(digest)
    return "✅ 已推送" if digest.posted?
    return "⚠️ 推送失敗" if digest.post_error.present?

    "—"
  end

  def render_empty
    p(class: "text-gray-400 text-sm") { plain("尚未產生任何快報") }
  end
end
