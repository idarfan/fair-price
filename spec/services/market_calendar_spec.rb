# frozen_string_literal: true

require "rails_helper"

# watchlist-news-digest.md P3：美股交易日曆＋爬取時段判斷。一律以美東時間（America/New_York）判斷。
RSpec.describe MarketCalendar do
  let(:et)        { Time.find_zone!("America/New_York") }
  let(:state_dir) { Pathname.new(Dir.mktmpdir("market_calendar_state")) }
  let(:telegram)  { instance_double(TelegramService, send_message: true) }

  def at(*args) = et.local(*args)

  # seed 檔最後會 puts 一行摘要；測試時吞掉輸出
  def load_seed = expect { load Rails.root.join("db/seeds/market_holidays.rb") }.to output(/market_holidays/).to_stdout

  before do
    load_seed
    stub_const("MarketCalendar::STATE_DIR", state_dir)
    allow(TelegramService).to receive(:new).and_return(telegram)
  end

  after { FileUtils.rm_rf(state_dir) }

  it "seed：34 筆（closed 29＋early_close 5），重跑不重複" do
    load_seed

    expect(MarketHoliday.count).to eq(34)
    expect(MarketHoliday.where(kind: "closed").count).to eq(29)
    expect(MarketHoliday.where(kind: "early_close").pluck(:close_time).uniq).to eq([ "13:00" ])
  end

  describe ".open_now?" do
    it "2026-11-26 10:00 ET → false（感恩節）" do
      expect(described_class.open_now?(at(2026, 11, 26, 10, 0))).to be(false)
    end

    it "2026-11-27 12:59 ET → true；13:00 ET → false（提早收盤）" do
      expect(described_class.open_now?(at(2026, 11, 27, 12, 59))).to be(true)
      expect(described_class.open_now?(at(2026, 11, 27, 13, 0))).to be(false)
    end

    it "2026-11-28 → false（週六）" do
      expect(described_class.open_now?(at(2026, 11, 28, 11, 0))).to be(false)
    end

    it "2026-11-30 09:29 ET → false；09:30 ET → true" do
      expect(described_class.open_now?(at(2026, 11, 30, 9, 29))).to be(false)
      expect(described_class.open_now?(at(2026, 11, 30, 9, 30))).to be(true)
    end

    it "夏令時間：2027-03-15（EDT）10:00 ET → true，台北時間顯示為 22:00" do
      moment = at(2027, 3, 15, 10, 0)

      expect(described_class.open_now?(moment)).to be(true)
      expect(moment.in_time_zone("Asia/Taipei").strftime("%H:%M")).to eq("22:00")
    end

    it "台北時間傳入也以美東換算：台北 2026-11-30 22:30（冬令）＝美東 09:30 → true" do
      expect(described_class.open_now?(Time.find_zone!("Asia/Taipei").local(2026, 11, 30, 22, 30))).to be(true)
    end
  end

  describe ".crawl_allowed?" do
    it "2026-11-30 07:59 ET → false；08:00 ET → true（開盤前 90 分鐘）" do
      expect(described_class.crawl_allowed?(at(2026, 11, 30, 7, 59))).to be(false)
      expect(described_class.crawl_allowed?(at(2026, 11, 30, 8, 0))).to be(true)
    end

    it "2026-11-27 12:59 ET → true；13:00 ET → false（提早收盤）" do
      expect(described_class.crawl_allowed?(at(2026, 11, 27, 12, 59))).to be(true)
      expect(described_class.crawl_allowed?(at(2026, 11, 27, 13, 0))).to be(false)
    end

    it "2026-11-26 08:30 ET → false（休市日）" do
      expect(described_class.crawl_allowed?(at(2026, 11, 26, 8, 30))).to be(false)
    end

    it "NEWS_DIGEST_PRE_OPEN_MINUTES 可覆寫：設 30 時 08:59 → false、09:00 → true" do
      stub_const("ENV", ENV.to_h.merge("NEWS_DIGEST_PRE_OPEN_MINUTES" => "30"))

      expect(described_class.crawl_allowed?(at(2026, 11, 30, 8, 59))).to be(false)
      expect(described_class.crawl_allowed?(at(2026, 11, 30, 9, 0))).to be(true)
    end
  end

  describe ".session" do
    it "一般交易日 09:30–16:00；提早收盤日 09:30–13:00；休市日 nil" do
      expect(described_class.session(Date.new(2026, 11, 30)).map { |t| t.strftime("%H:%M") }).to eq(%w[09:30 16:00])
      expect(described_class.session(Date.new(2026, 11, 27)).map { |t| t.strftime("%H:%M") }).to eq(%w[09:30 13:00])
      expect(described_class.session(Date.new(2026, 11, 26))).to be_nil
    end
  end

  describe ".next_crawl_window" do
    it "感恩節前一晚 → 跳過感恩節，回 11/27 08:00 ET" do
      expect(described_class.next_crawl_window(at(2026, 11, 25, 20, 0))).to eq(at(2026, 11, 27, 8, 0))
    end

    it "週六 → 下週一 08:00 ET" do
      expect(described_class.next_crawl_window(at(2026, 11, 28, 12, 0))).to eq(at(2026, 11, 30, 8, 0))
    end

    it "爬取時段內 → 回該時段的起點" do
      expect(described_class.next_crawl_window(at(2026, 11, 30, 10, 0))).to eq(at(2026, 11, 30, 8, 0))
    end
  end

  describe "資料過期警示" do
    it "查詢 2029 年任一日 → false，並記 warning、經 Telegram 通知 admin" do
      allow(Rails.logger).to receive(:warn)

      expect(described_class.crawl_allowed?(at(2029, 3, 5, 10, 0))).to be(false)
      expect(described_class.trading_day?(Date.new(2029, 3, 5))).to be(false)
      expect(Rails.logger).to have_received(:warn).with(/2029/).at_least(:once)
      expect(telegram).to have_received(:send_message).with(a_string_including("2029"))
    end

    it "連續兩次查詢 2029 年，Telegram 只被呼叫 1 次（檔案旗標，跨程序保留）" do
      described_class.trading_day?(Date.new(2029, 3, 5))
      described_class.trading_day?(Date.new(2029, 7, 9))

      expect(telegram).to have_received(:send_message).once
      expect(state_dir.join("market_calendar_stale_alert_2029")).to exist
    end

    it "旗標目錄不存在時自動建立" do
      FileUtils.rm_rf(state_dir)
      described_class.trading_day?(Date.new(2029, 3, 5))

      expect(state_dir.join("market_calendar_stale_alert_2029")).to exist
    end

    it "Telegram 發送失敗（例如沒有設定 token）也不中斷判斷，仍回 false；不建正式旗標，寫 .last_attempt" do
      allow(TelegramService).to receive(:new).and_raise(RuntimeError, "TELEGRAM_BOT_TOKEN is not set")

      expect(described_class.trading_day?(Date.new(2029, 3, 5))).to be(false)
      expect(state_dir.join("market_calendar_stale_alert_2029")).not_to exist
      expect(state_dir.join("market_calendar_stale_alert_2029.last_attempt")).to exist
    end

    # P3 審查質詢 1：使用者裁示 (b)＋失敗退避——成功才建正式旗標，失敗後 1 小時內不重送。
    context "發送失敗後的退避" do
      let(:failed_at) { Time.zone.parse("2026-11-15 14:00") }

      before { allow(telegram).to receive(:send_message).and_return(false) }

      it "send_message 回 false：不建正式旗標，.last_attempt 記下嘗試時刻" do
        travel_to(failed_at) { described_class.trading_day?(Date.new(2029, 3, 5)) }

        expect(state_dir.join("market_calendar_stale_alert_2029")).not_to exist
        expect(Time.zone.parse(state_dir.join("market_calendar_stale_alert_2029.last_attempt").read)).to eq(failed_at)
      end

      it "失敗後 59 分鐘再查不重送（只記 log），61 分鐘再查會重送" do
        allow(Rails.logger).to receive(:info)
        travel_to(failed_at) { described_class.trading_day?(Date.new(2029, 3, 5)) }
        travel_to(failed_at + 59.minutes) { described_class.trading_day?(Date.new(2029, 3, 5)) }

        expect(telegram).to have_received(:send_message).once
        expect(Rails.logger).to have_received(:info).with(/未滿 1 小時/)

        travel_to(failed_at + 61.minutes) { described_class.trading_day?(Date.new(2029, 3, 5)) }
        expect(telegram).to have_received(:send_message).twice
      end

      it "重送成功：建立正式旗標並刪除 .last_attempt，之後不再發送" do
        travel_to(failed_at) { described_class.trading_day?(Date.new(2029, 3, 5)) }
        allow(telegram).to receive(:send_message).and_return(true)
        travel_to(failed_at + 61.minutes) { described_class.trading_day?(Date.new(2029, 3, 5)) }
        travel_to(failed_at + 3.hours) { described_class.trading_day?(Date.new(2029, 3, 5)) }

        expect(state_dir.join("market_calendar_stale_alert_2029")).to exist
        expect(state_dir.join("market_calendar_stale_alert_2029.last_attempt")).not_to exist
        expect(telegram).to have_received(:send_message).twice
      end
    end
  end
end
