# frozen_string_literal: true

# 招財貓新聞快報內容（watchlist-news-digest.md P4 show）：Markdown 渲染結果。
# HTML 一律經 NewsDigestHtml（kramdown＋白名單 sanitizer）。「推送到招財貓」按鈕（P5）。
class NewsDigests::ShowComponent < ApplicationComponent
  def initialize(digest:)
    @digest = digest
  end

  def view_template
    div(class: "space-y-5", data_news_digest_show: @digest.id) do
      render_header
      render_meta
      render_publish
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

  # 推送成功後不再顯示按鈕（後端 publish 也會拒絕）；未推送或上次失敗時可按，送出後立即鎖住（submit-once）。
  def render_publish
    div(data_news_digest_publish_area: "") do
      if @digest.posted?
        span(class: "inline-block px-3 py-1 bg-emerald-50 text-emerald-700 text-sm rounded-lg", data_news_digest_posted: "") do
          plain("已推送 #{@digest.posted_at.in_time_zone('Asia/Taipei').strftime('%m/%d %H:%M')}")
        end
      else
        render_publish_form
      end
    end
  end

  def render_publish_form
    form(action: publish_news_digest_path(@digest), method: "post", data_behavior: "submit-once",
         data_submitting_text: "推送中…（請勿重新整理）") do
      input(type: "hidden", name: "authenticity_token", value: helpers.form_authenticity_token)
      button(type: "submit", data_news_digest_publish: "",
             class: "px-4 py-1.5 bg-orange-500 text-white text-sm font-medium rounded-lg hover:bg-orange-600 " \
                    "disabled:opacity-60 disabled:cursor-wait") { plain("推送到招財貓") }
    end
  end

  def posted_text
    return "已推送：#{@digest.posted_at.in_time_zone('Asia/Taipei').strftime('%m/%d %H:%M')}" if @digest.posted?

    "尚未推送"
  end
end
