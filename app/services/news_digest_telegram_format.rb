# frozen_string_literal: true

# 招財貓新聞快報 Markdown（NewsDigestService 產生的固定格式）→ Telegram HTML（parse_mode HTML）。
# watchlist-news-digest.md P5：
#   - 先對整行做 HTML escape，再轉換標記（順序不可顛倒）；href 另外 escape "。
#   - 標題連結文字先還原 P2 加的 \[ \] \\，再 HTML escape（修補 04）。
#   - # / ## → <b>；**[t](u)** → <b><a href="u">t</a></b>；> → <i>；整行 _文字_ → <i>；"   - " 子項 → "    • "。
#   - 每段 ≤ LIMIT 字，以段落（空行分隔）為單位切分；單一段落超過上限時改以行為單位切。
module NewsDigestTelegramFormat
  LIMIT = 3900

  HEADING   = /\A\#{1,2} (.+)\z/
  QUOTE     = /\A&gt; ?(.*)\z/
  ITALIC    = /\A_(.+)_\z/
  SUB_ITEM  = /\A {3}- (.*)\z/
  # 已 HTML escape 的行：「1. **[標題](網址)**」；標題允許 \[ \] \\ 跳脫
  LINK_ITEM = /\A(\d+\. )?\*\*\[((?:\\.|[^\]\\])*)\]\(([^)\s]*)\)\*\*\z/

  module_function

  def to_html(markdown)
    lines = markdown.to_s.split("\n", -1).map { |line| convert_line(line) }
    lines.join("\n")
  end

  # 切段單位依序退回（zhaocaimao_push_fix_spec.md P1）：
  #   1. 代號區塊（<b> 標題＋其下全部段落）不超過上限 → 整塊一則
  #   2. 區塊超過上限 → 區塊內按段落切；標題與第一個段落綁成同一塊，第一則必含標題
  #   3. 單一段落（含綁了標題的第一段）仍超過上限 → 按行切
  # 任何一則不得只含標題：標題永遠和內容在同一塊，pack 不會把它單獨併到前一則的尾巴。
  def chunks(markdown, limit: LIMIT)
    sections = group_sections(to_html(markdown).chomp.split("\n\n"))
    pack(sections.flat_map { |section| section_pieces(section, limit) }, "\n\n", limit)
  end

  def section_pieces(section, limit)
    return [ section ] if section.length <= limit

    head, *rest = section.split("\n\n")
    paragraphs  = rest.empty? ? [ head ] : [ "#{head}\n\n#{rest.first}", *rest.drop(1) ]
    paragraphs.flat_map { |para| para.length > limit ? split_lines(para, limit) : [ para ] }
  end

  # 以 <b> 開頭的段落（# / ## 標題）開新區塊；其餘段落（引言、新聞、免責聲明）接在前一個區塊後面。
  def group_sections(paragraphs)
    paragraphs.slice_before { |para| para.start_with?("<b>") }.map { |group| group.join("\n\n") }
  end

  def convert_line(line)
    escaped = escape_text(line)
    case escaped
    when LINK_ITEM then link_item(Regexp.last_match)
    when HEADING   then "<b>#{Regexp.last_match(1)}</b>"
    when QUOTE     then "<i>#{Regexp.last_match(1)}</i>"
    when ITALIC    then "<i>#{Regexp.last_match(1)}</i>"
    when SUB_ITEM  then "    • #{Regexp.last_match(1)}"
    else escaped
    end
  end

  # 標題：escape 前先還原跳脫——跳脫字元 \ [ ] 都不受 HTML escape 影響，所以在已 escape 的行上還原結果相同。
  def link_item(match)
    title = match[2].gsub(/\\([\\\[\]])/, '\1')
    href  = match[3].gsub('"', "&quot;")
    "#{match[1]}<b><a href=\"#{href}\">#{title}</a></b>"
  end

  def escape_text(text) = text.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")

  # 單一段落過長：以行為單位切，接回去用 "\n"。空行保留（"" 也是一行，不能被 each_slice 吃掉）。
  # 開頭是標題時，標題連同其後到第一個非空行綁成一行，避免標題單獨留在前一則尾端。
  def split_lines(paragraph, limit)
    lines = glue_heading(paragraph.split("\n", -1))
    pack(lines.flat_map { |line| line.empty? ? [ "" ] : line.chars.each_slice(limit).map(&:join) }, "\n", limit)
  end

  def glue_heading(lines)
    return lines unless lines.first&.match?(%r{\A<b>.*</b>\z})

    first_content = (1...lines.size).find { |i| !lines[i].empty? } || 0
    [ lines[0..first_content].join("\n"), *lines[(first_content + 1)..] ]
  end

  # 依序把 pieces 用 separator 接起來，每段不超過 limit。
  def pack(pieces, separator, limit)
    pieces.each_with_object([]) do |piece, out|
      if out.any? && (out.last.length + separator.length + piece.length) <= limit
        out[-1] = "#{out.last}#{separator}#{piece}"
      else
        out << piece
      end
    end
  end
end
