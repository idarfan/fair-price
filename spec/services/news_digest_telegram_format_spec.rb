# frozen_string_literal: true

require "rails_helper"

# watchlist-news-digest.md P5：快報 Markdown → Telegram HTML（parse_mode HTML）＋ 每段 ≤ 3900 字切段。
RSpec.describe NewsDigestTelegramFormat do
  let(:markdown) { file_fixture("news_digest/digest.md").read }
  let(:expected) { file_fixture("news_digest/digest.telegram.html").read }

  describe ".to_html" do
    it "轉換結果與 fixture 逐字相同（含 &<> escape、href 的 \" escape、子項 •）" do
      expect(described_class.to_html(markdown)).to eq(expected)
    end

    it "標題 `Nvidia [NVDA] beats (again)`：<a> 的文字逐字等於原標題（修補 04），href 括號維持 %28 %29" do
      link = Nokogiri::HTML.fragment(described_class.to_html(markdown)).at_css("a")

      expect(link.text).to eq("Nvidia [NVDA] beats (again)")
      expect(link["href"]).to eq("https://www.wsj.com/articles/nvda%28q3%29")
    end

    it "用 NewsDigestService 實際產生的 Markdown 轉換：標題含 ] 與 \\ 時，<a> 文字逐字等於原標題" do
      title = 'Fed [FOMC] says "hold" \\ 50% <odds>'
      item  = { "title" => title, "url" => "https://www.wsj.com/a(b)", "ts" => (Time.current.to_f * 1000).to_i,
                "source" => "WSJ", "host" => "wsj.com" }
      fetcher = instance_double(MarketwatchQuoteNewsFetcher,
                                call: { "status" => "success", "results" => { "TSM" => { "items" => [ item ] } } })
      user = create(:user, email: "fmt@example.com")
      create(:price_alert, user: user, symbol: "TSM")
      md = NewsDigestService.new(fetcher: fetcher, user_email: user.email).call.markdown

      link = Nokogiri::HTML.fragment(described_class.to_html(md)).at_css("a")
      expect(link.text).to eq(title)
      expect(link["href"]).to eq("https://www.wsj.com/a%28b%29")
    end

    it "先 HTML escape 再轉標記：內文的 <b> 不會變成粗體" do
      html = described_class.to_html("## <b>X</b> & Y\n\n純文字 <i>不是斜體</i>\n")

      expect(html).to eq("<b>&lt;b&gt;X&lt;/b&gt; &amp; Y</b>\n\n純文字 &lt;i&gt;不是斜體&lt;/i&gt;\n")
    end
  end

  # zhaocaimao_push_fix_spec.md P1：切段單位依序退回 代號區塊 → 段落 → 行；任何一則不得只含代號標題。
  describe ".chunks" do
    def news_item(i, width = 20) = "#{i}. **[#{'新聞標題' * width} #{i}](https://www.wsj.com/#{i})**\n   - WSJ｜11/16 20:01"

    # 標題落單：整則只有標題，或標題是該則的最後一行（內容跑到下一則）
    def expect_no_orphan_heading(chunks)
      chunks.each do |chunk|
        expect(chunk).not_to match(%r{\A<b>[^\n]*</b>\z}), "整則只有標題：#{chunk.first(80)}"
        expect(chunk.split("\n").last).not_to match(%r{\A<b>.*</b>\z}), "標題落在一則的結尾：#{chunk.last(80)}"
      end
    end

    it "未超過上限：只有一段，內容等於 to_html" do
      chunks = described_class.chunks(markdown)

      expect(chunks).to eq([ expected.chomp ])
      expect_no_orphan_heading(chunks)
    end

    it "test_block_fits：代號區塊不超過上限 → 該區塊整塊在同一則，不被拆開" do
      blocks = (1..3).map { |t| "## T#{t}\n\n#{(1..3).map { |i| news_item(i, 5) }.join("\n")}" }
      md     = "#{blocks.join("\n\n")}\n"
      limit  = described_class.to_html("#{blocks.first}\n").chomp.length + 10 # 一則只放得下一個區塊

      chunks = described_class.chunks(md, limit: limit)

      expect(chunks).to eq(blocks.map { |b| described_class.to_html("#{b}\n").chomp })
      expect_no_orphan_heading(chunks)
    end

    it "test_block_falls_back_to_paragraphs：區塊超長 → 區塊內按段落切，第 1 則開頭是代號標題，每則 ≤ 上限" do
      paragraphs = (1..6).map { |i| news_item(i) }
      md         = "## NVDA\n\n#{paragraphs.join("\n\n")}\n"
      limit      = 600

      chunks = described_class.chunks(md, limit: limit)

      expect(chunks.size).to be > 1
      expect(chunks.first).to start_with("<b>NVDA</b>\n\n1. ")
      expect(chunks).to all(satisfy { |c| c.length <= limit })
      expect(chunks.join("\n\n")).to eq(described_class.to_html(md).chomp)
      expect_no_orphan_heading(chunks)
    end

    it "區塊超長且前一則尾端剛好只放得下標題：標題不會被併到前一則的尾巴而與內容分開" do
      block_a = "## A\n\n#{news_item(1, 95)}"
      md      = "#{block_a}\n\n## B\n\n#{(1..6).map { |i| news_item(i) }.join("\n\n")}\n"
      # 前一則（區塊 A）之後只剩放得下「\n\n<b>B</b>」的空間，放不下 B 的第一則新聞
      limit   = described_class.to_html("#{block_a}\n").chomp.length + "\n\n<b>B</b>".length + 5

      chunks = described_class.chunks(md, limit: limit)

      b_chunk = chunks.find { |c| c.include?("<b>B</b>") }
      expect(b_chunk).to include("<b>B</b>\n\n1. ")
      expect_no_orphan_heading(chunks)
    end

    it "test_paragraph_falls_back_to_lines：單一段落超長 → 按行切，每則 ≤ 上限，依序以換行拼回等於原文" do
      md    = "## 長段落\n#{(1..200).map { |i| "第 #{i} 行，#{'內容' * 15}" }.join("\n")}\n"
      limit = 500

      chunks = described_class.chunks(md, limit: limit)

      expect(chunks.size).to be > 1
      expect(chunks.first).to start_with("<b>長段落</b>\n第 1 行")
      expect(chunks).to all(satisfy { |c| c.length <= limit })
      expect(chunks.join("\n")).to eq(described_class.to_html(md).chomp)
      expect_no_orphan_heading(chunks)
    end

    it "標題綁著的第一段要按行切、且第一行很長：標題仍與第一行同一則" do
      long_para = (1..5).map { |i| "第 #{i} 行，#{'內容' * 100}" }.join("\n")
      md        = "## H\n\n#{long_para}\n"
      limit     = 260 # 放得下「標題＋空行」與一行，放不下兩行

      chunks = described_class.chunks(md, limit: limit)

      expect(chunks.first).to start_with("<b>H</b>\n\n第 1 行")
      expect(chunks).to all(satisfy { |c| c.length <= limit })
      expect_no_orphan_heading(chunks)
    end

    it "整份快報（40 個代號）超過 3900：每則 ≤ 3900，拼回等於原文，沒有落單標題" do
      md = "# 🐱 招財貓新聞快報\n\n#{(1..40).map { |t| "## T#{t}\n\n#{news_item(1)}" }.join("\n\n")}\n\n_僅供參考，不構成投資建議_\n"

      chunks = described_class.chunks(md)

      expect(chunks.size).to be > 1
      expect(chunks).to all(satisfy { |c| c.length <= described_class::LIMIT })
      expect(chunks.join("\n\n")).to eq(described_class.to_html(md).chomp)
      expect_no_orphan_heading(chunks)
    end
  end
end
