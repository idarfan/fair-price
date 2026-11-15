# frozen_string_literal: true

# 快報 Markdown → 頁面用的安全 HTML（watchlist-news-digest.md P4 show 頁）。
#
# 新聞標題來自外部網站，kramdown 預設會讓原始 HTML 直接通過（例如標題裡的 <script>），
# 所以渲染後一律經白名單 sanitizer，只留快報格式用得到的標籤；連結另開分頁並加 rel="noopener noreferrer"。
# 渲染方式與 MarkdownRendering#render_gfm 相同（kramdown GFM），但不套 LLM 專用的前處理。
class NewsDigestHtml
  ALLOWED_TAGS       = %w[h1 h2 h3 p blockquote ol ul li a strong em br].freeze
  ALLOWED_ATTRIBUTES = %w[href].freeze

  def self.call(markdown) = new.call(markdown)

  def call(markdown)
    html = Kramdown::Document.new(markdown.to_s, input: "GFM").to_html
    safe = Rails::HTML5::SafeListSanitizer.new.sanitize(html, tags: ALLOWED_TAGS, attributes: ALLOWED_ATTRIBUTES)
    fragment = Nokogiri::HTML5.fragment(safe)
    fragment.css("a[href]").each do |link|
      link["target"] = "_blank"
      link["rel"]    = "noopener noreferrer"
    end
    fragment.to_html
  end
end
