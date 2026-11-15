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

  # 招財貓新聞快報用（watchlist-news-digest.md P5）：與 send_message 同樣 POST sendMessage（parse_mode HTML），
  # 但回傳 { ok:, message_id:, error: }，讓呼叫端能記下 message_id 與失敗原因。send_message 不改（到價通知仍用它）。
  def send_message_detailed(text, disable_web_page_preview: true)
    response = HTTParty.post(
      "#{BASE_URL}/bot#{@token}/sendMessage",
      headers: { "Content-Type" => "application/json" },
      body:    { chat_id: @chat_id, text: text, parse_mode: "HTML",
                 disable_web_page_preview: disable_web_page_preview }.to_json,
      timeout: 10
    )
    detailed_result(response)
  rescue HTTParty::Error, Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED => e
    Rails.logger.error("[TelegramService] Request failed: #{e.class}: #{e.message}")
    { ok: false, message_id: nil, error: "#{e.class}：#{e.message}" }
  end

  private

  def detailed_result(response)
    body = JSON.parse(response.body.to_s)
    return { ok: true, message_id: body.dig("result", "message_id"), error: nil } if response.success? && body["ok"]

    failed(response, "HTTP #{response.code}：#{body['description']}")
  rescue JSON::ParserError
    failed(response, "HTTP #{response.code}")
  end

  def failed(response, error)
    Rails.logger.error("[TelegramService] Failed: #{response.body.to_s.first(500)}")
    { ok: false, message_id: nil, error: error }
  end
end
