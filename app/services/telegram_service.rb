# frozen_string_literal: true

# Sends HTML-formatted messages to a Telegram chat via Bot API.
# Requires TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID in environment.
class TelegramService
  BASE_URL = "https://api.telegram.org"

  def initialize(chat_id: nil)
    @token   = ENV.fetch("TELEGRAM_BOT_TOKEN", nil)
    @chat_id = chat_id || ENV.fetch("TELEGRAM_CHAT_ID", nil)
    raise "TELEGRAM_BOT_TOKEN is not set" if @token.blank?
    raise "TELEGRAM_CHAT_ID is not set"   if @chat_id.blank?
  end

  def send_message(text)
    response = HTTParty.post(
      "#{BASE_URL}/bot#{@token}/sendMessage",
      headers: { "Content-Type" => "application/json" },
      body:    { chat_id: @chat_id, text: text, parse_mode: "HTML" }.to_json,
      timeout: 10
    )
    unless response.success?
      Rails.logger.error("[TelegramService] Failed: #{response.body}")
    end
    response.success?
  rescue HTTParty::Error, Net::ReadTimeout, SocketError => e
    Rails.logger.error("[TelegramService] Request failed: #{e.message}")
    false
  end

  # 請求已送出、回應沒收到：Telegram 可能已經收到並發出訊息 → 結果不明（重推可能重複）。
  DELIVERY_UNKNOWN_ERRORS = [ Net::ReadTimeout, Errno::ECONNRESET, EOFError ].freeze
  # 連線／TLS 交握／寫入請求階段就失敗：Telegram 沒收到完整請求 → 確定未送出。
  NOT_DELIVERED_ERRORS = [ HTTParty::Error, Net::OpenTimeout, Net::WriteTimeout, SocketError,
                           Errno::ECONNREFUSED, Errno::EHOSTUNREACH, OpenSSL::SSL::SSLError ].freeze

  # 招財貓新聞快報用（watchlist-news-digest.md P5）：與 send_message 同樣 POST sendMessage（parse_mode HTML），
  # 但回傳 { ok:, message_id:, error:, delivery_unknown: }，讓呼叫端能記下 message_id 與失敗原因；
  # delivery_unknown 為 true 表示可能已送出（zhaocaimao_push_fix P2 r2，質詢 3）。send_message 不改（到價通知仍用它）。
  def send_message_detailed(text, disable_web_page_preview: true)
    response = HTTParty.post(
      "#{BASE_URL}/bot#{@token}/sendMessage",
      headers: { "Content-Type" => "application/json" },
      body:    { chat_id: @chat_id, text: text, parse_mode: "HTML",
                 disable_web_page_preview: disable_web_page_preview }.to_json,
      timeout: 10
    )
    detailed_result(response)
  rescue *DELIVERY_UNKNOWN_ERRORS => e
    request_error(e, delivery_unknown: true)
  rescue *NOT_DELIVERED_ERRORS => e
    request_error(e, delivery_unknown: false)
  end

  private

  def detailed_result(response)
    body = JSON.parse(response.body.to_s)
    if response.success? && body["ok"]
      return { ok: true, message_id: body.dig("result", "message_id"), error: nil, delivery_unknown: false }
    end

    failed(response, "HTTP #{response.code}：#{body['description']}")
  rescue JSON::ParserError
    failed(response, "HTTP #{response.code}")
  end

  # 有收到 HTTP 回應：Telegram 明確回覆失敗 → 結果確定（未送出）。
  def failed(response, error)
    Rails.logger.error("[TelegramService] Failed: #{response.body.to_s.first(500)}")
    { ok: false, message_id: nil, error: error, delivery_unknown: false }
  end

  def request_error(error, delivery_unknown:)
    Rails.logger.error("[TelegramService] Request failed（delivery_unknown=#{delivery_unknown}）: #{error.class}: #{error.message}")
    { ok: false, message_id: nil, error: "#{error.class}：#{error.message}", delivery_unknown: delivery_unknown }
  end
end
