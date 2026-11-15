# frozen_string_literal: true

# 招財貓新聞快報內容（watchlist-news-digest.md P4 show）：Markdown 渲染結果。
# HTML 一律經 NewsDigestHtml（kramdown＋白名單 sanitizer）。「推送到招財貓」按鈕在 P5 加入。
class NewsDigests::ShowComponent < ApplicationComponent
  def initialize(digest:)
    @digest = digest
  end

  def view_template
    div(class: "space-y-5", data_news_digest_show: @digest.id) do
      render_header
      render_meta
      article(class: "news-digest-body bg-white rounded-xl border border-gray-100 shadow-sm p-5", data_news_digest_body: "") do
        raw(safe(NewsDigestHtml.call(@digest.markdown)))
      end
    end
  end

  private

  def render_header
    div(class: "flex items-center justify-between") do
      h1(class: "text-xl font-bold text-gray-900") do
        span(class: "mr-2") { plain("📰") }
        plain("新聞快報｜#{@digest.trading_date.iso8601}")
      end
      a(href: news_digests_path, class: "text-sm text-blue-600 hover:underline") { plain("← 快報清單") }
    end
  end

  def render_meta
    p(class: "text-sm text-gray-500", data_news_digest_meta: "") do
      plain("產生時間：#{@digest.generated_at.in_time_zone('Asia/Taipei').strftime('%Y-%m-%d %H:%M')} 台北")
      plain("｜代號：#{Array(@digest.tickers).join(', ')}")
      plain("｜#{posted_text}")
    end
    return if @digest.post_error.blank?

    p(class: "text-sm text-red-600", data_news_digest_post_error: "") { plain("推送失敗原因：#{@digest.post_error}") }
  end

  def posted_text
    return "已推送：#{@digest.posted_at.in_time_zone('Asia/Taipei').strftime('%m/%d %H:%M')}" if @digest.posted?

    "尚未推送"
  end
end
