# frozen_string_literal: true

require "rails_helper"

# watchlist-news-digest.md P5（修補 01、02）：改動 TelegramService 之前，先替現有 send_message 補特性測試，
# 在未改動的程式碼上跑綠並 commit。到價通知仍用 send_message，行為不得改變。
RSpec.describe TelegramService do
  let(:token)    { "123456:TEST-TOKEN" }
  let(:endpoint) { "https://api.telegram.org/bot#{token}/sendMessage" }

  before do
    stub_const("ENV", ENV.to_h.merge("TELEGRAM_BOT_TOKEN" => token, "TELEGRAM_CHAT_ID" => "-100111"))
  end

  describe "#initialize" do
    it "TELEGRAM_BOT_TOKEN 未設定：丟出例外" do
      stub_const("ENV", ENV.to_h.merge("TELEGRAM_BOT_TOKEN" => ""))

      expect { described_class.new }.to raise_error(RuntimeError, "TELEGRAM_BOT_TOKEN is not set")
    end

    it "TELEGRAM_CHAT_ID 未設定且沒有傳 chat_id：丟出例外" do
      stub_const("ENV", ENV.to_h.merge("TELEGRAM_CHAT_ID" => ""))

      expect { described_class.new }.to raise_error(RuntimeError, "TELEGRAM_CHAT_ID is not set")
    end
  end

  describe "#send_message（特性測試：現有行為）" do
    it "成功：回傳 true；以 JSON POST sendMessage，parse_mode 為 HTML，chat_id 取自 TELEGRAM_CHAT_ID" do
      stub_request(:post, endpoint).to_return(status: 200, body: { ok: true, result: { message_id: 7 } }.to_json)

      expect(described_class.new.send_message("<b>hi</b>")).to be(true)
      expect(WebMock).to have_requested(:post, endpoint)
        .with(headers: { "Content-Type" => "application/json" },
              body: { chat_id: "-100111", text: "<b>hi</b>", parse_mode: "HTML" }.to_json).once
    end

    it "chat_id: 覆寫 TELEGRAM_CHAT_ID" do
      stub_request(:post, endpoint).to_return(status: 200, body: { ok: true }.to_json)

      described_class.new(chat_id: "@zhaocaimao").send_message("x")

      expect(WebMock).to have_requested(:post, endpoint).with(body: hash_including("chat_id" => "@zhaocaimao"))
    end

    it "HTTP 失敗（400）：回傳 false，不丟例外，記 error log" do
      stub_request(:post, endpoint).to_return(status: 400, body: { ok: false, description: "Bad Request" }.to_json)
      allow(Rails.logger).to receive(:error)

      expect(described_class.new.send_message("x")).to be(false)
      expect(Rails.logger).to have_received(:error).with(/\[TelegramService\] Failed: .*Bad Request/)
    end

    it "逾時（Net::ReadTimeout）：回傳 false，不丟例外" do
      stub_request(:post, endpoint).to_raise(Net::ReadTimeout)

      expect(described_class.new.send_message("x")).to be(false)
    end

    it "DNS 失敗（SocketError）：回傳 false，不丟例外" do
      stub_request(:post, endpoint).to_raise(SocketError)

      expect(described_class.new.send_message("x")).to be(false)
    end
  end

  describe "#send_message_detailed（P5 新增）" do
    it "成功：回傳 ok true 與 message_id；parse_mode HTML、預設關閉連結預覽" do
      stub_request(:post, endpoint).to_return(status: 200, body: { ok: true, result: { message_id: 42 } }.to_json)

      result = described_class.new(chat_id: "@zhaocaimao").send_message_detailed("<b>hi</b>")

      expect(result).to eq(ok: true, message_id: 42, error: nil, delivery_unknown: false)
      expect(WebMock).to have_requested(:post, endpoint)
        .with(body: { chat_id: "@zhaocaimao", text: "<b>hi</b>", parse_mode: "HTML",
                      disable_web_page_preview: true }.to_json).once
    end

    it "disable_web_page_preview: false 可覆寫" do
      stub_request(:post, endpoint).to_return(status: 200, body: { ok: true, result: { message_id: 1 } }.to_json)

      described_class.new.send_message_detailed("x", disable_web_page_preview: false)

      expect(WebMock).to have_requested(:post, endpoint).with(body: hash_including("disable_web_page_preview" => false))
    end

    it "HTTP 失敗：ok false，error 帶 Telegram 的 description 與狀態碼" do
      stub_request(:post, endpoint)
        .to_return(status: 400, body: { ok: false, description: "Bad Request: can't parse entities" }.to_json)

      result = described_class.new.send_message_detailed("x")

      expect(result).to eq(ok: false, message_id: nil, error: "HTTP 400：Bad Request: can't parse entities",
                           delivery_unknown: false)
    end

    it "回應不是 JSON：ok false，error 帶狀態碼（有收到回應 → 確定結果，不是不明）" do
      stub_request(:post, endpoint).to_return(status: 502, body: "<html>Bad Gateway</html>")

      expect(described_class.new.send_message_detailed("x"))
        .to eq(ok: false, message_id: nil, error: "HTTP 502", delivery_unknown: false)
    end

    # 質詢 3：送出後才斷線／讀取逾時，Telegram 可能已收到 → 結果不明；連線前就失敗 → 確定未送出。
    [ Net::ReadTimeout, Errno::ECONNRESET, EOFError ].each do |error_class|
      it "#{error_class}（請求可能已送達）：ok false，delivery_unknown true，不丟例外" do
        stub_request(:post, endpoint).to_raise(error_class)

        result = described_class.new.send_message_detailed("x")

        expect(result).to include(ok: false, message_id: nil, delivery_unknown: true)
        expect(result[:error]).to start_with(error_class.name)
      end
    end

    [ Net::OpenTimeout, Net::WriteTimeout, SocketError, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError ].each do |error_class|
      it "#{error_class}（請求沒有送達）：ok false，delivery_unknown false，不丟例外" do
        stub_request(:post, endpoint).to_raise(error_class)

        result = described_class.new.send_message_detailed("x")

        expect(result).to include(ok: false, message_id: nil, delivery_unknown: false)
        expect(result[:error]).to start_with(error_class.name)
      end
    end
  end
end
