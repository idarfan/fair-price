# frozen_string_literal: true

# 美股交易日曆與爬取時段判斷（watchlist-news-digest.md P3）。
#
# 一律以 America/New_York 判斷；夏令時間交給 ActiveSupport 處理，不寫死 UTC 偏移。
#   trading_day?(date)      週一到週五，且不在 closed 名單
#   session(date)           [開盤, 收盤]（美東 Time）；收盤 16:00，early_close 日依 close_time；非交易日 nil
#   open_now?(at)           交易日且在 [開盤, 收盤)
#   crawl_allowed?(at)      交易日且在 [開盤 − PRE_OPEN_MINUTES, 收盤)；PRE_OPEN_MINUTES 預設 90，
#                           ENV NEWS_DIGEST_PRE_OPEN_MINUTES 可覆寫
#   next_crawl_window(at)   at 落在爬取時段內 → 該時段起點；否則下一個時段起點（供頁面顯示）
#
# 資料過期：查詢年份在 market_holidays 沒有任何資料時，記 warning 並經 TelegramService 通知 admin，
# 每個年份成功通知一次（發送成功才建檔案旗標 tmp/state/market_calendar_stale_alert_{year}；失敗時寫
# .last_attempt，1 小時內不重送——P3 質詢 1 裁示）。旗標跨程序保留；
# development 的 Rails.cache 是 memory_store，pm2 每次新程序會記不住——修補 01）。此時一律判斷為不開市。
# 每年 12 月要人工更新 db/seeds/market_holidays.rb 的下一年度資料。
class MarketCalendar
  ZONE           = "America/New_York"
  OPEN_TIME      = "09:30"
  CLOSE_TIME     = "16:00"
  STATE_DIR      = Rails.root.join("tmp/state")
  SEARCH_DAYS    = 15 # next_crawl_window 往後找的天數（長假＋週末也不會超過）
  STALE_ALERT_RETRY = 1.hour # 過期通知發送失敗後，距上次嘗試未滿這段時間不重送

  class << self
    def pre_open_minutes = Integer(ENV.fetch("NEWS_DIGEST_PRE_OPEN_MINUTES", "90"))

    def trading_day?(date)
      return false if stale_year?(date.year)
      return false if date.saturday? || date.sunday?

      !MarketHoliday.exists?(date: date, kind: "closed")
    end

    def session(date)
      return nil unless trading_day?(date)

      holiday = MarketHoliday.find_by(date: date, kind: "early_close")
      [ et_time(date, OPEN_TIME), et_time(date, holiday&.close_time || CLOSE_TIME) ]
    end

    def open_now?(at = Time.current)
      open, close = session(et_date(at))
      return false unless open

      et = at.in_time_zone(ZONE)
      et >= open && et < close
    end

    def crawl_allowed?(at = Time.current)
      window = crawl_window(et_date(at))
      return false unless window

      et = at.in_time_zone(ZONE)
      et >= window.first && et < window.last
    end

    def next_crawl_window(at = Time.current)
      et = at.in_time_zone(ZONE)
      (0..SEARCH_DAYS).each do |offset|
        window = crawl_window(et.to_date + offset)
        next unless window
        return window.first if et < window.last
      end
      nil
    end

    private

    def crawl_window(date)
      open, close = session(date)
      return nil unless open

      [ open - pre_open_minutes.minutes, close ]
    end

    def et_date(at) = at.in_time_zone(ZONE).to_date

    def et_time(date, hhmm)
      hour, min = hhmm.split(":").map(&:to_i)
      Time.find_zone!(ZONE).local(date.year, date.month, date.day, hour, min)
    end

    def stale_year?(year)
      return false if MarketHoliday.in_year(year).exists?

      Rails.logger.warn("[MarketCalendar] market_holidays 沒有 #{year} 年資料，一律判斷為不開市（請更新 db/seeds/market_holidays.rb）")
      alert_stale_year(year)
      true
    end

    # P3 審查質詢 1（使用者裁示 (b)＋退避）：發送成功才建正式旗標；失敗時寫 .last_attempt（內容為嘗試時刻），
    # 距上次嘗試未滿 STALE_ALERT_RETRY 不重送、只記 log。
    def alert_stale_year(year)
      flag    = STATE_DIR.join("market_calendar_stale_alert_#{year}")
      attempt = STATE_DIR.join("market_calendar_stale_alert_#{year}.last_attempt")
      return if flag.exist?
      return if recently_attempted?(attempt, year)

      FileUtils.mkdir_p(STATE_DIR)
      if send_stale_alert(year)
        FileUtils.touch(flag)
        FileUtils.rm_f(attempt)
      else
        attempt.write(Time.current.iso8601)
      end
    end

    def recently_attempted?(attempt, year)
      return false unless attempt.exist?

      last = Time.zone.parse(attempt.read.to_s.strip)
      return false if last.nil? || Time.current - last >= STALE_ALERT_RETRY

      Rails.logger.info("[MarketCalendar] #{year} 年過期通知上次失敗於 #{last.iso8601}，未滿 1 小時，這次不重送")
      true
    rescue ArgumentError
      false # 內容壞掉就當作沒有嘗試過，照常重送
    end

    def send_stale_alert(year)
      ok = TelegramService.new.send_message(
        "⚠️ <b>美股交易日曆過期</b>\nmarket_holidays 沒有 #{year} 年資料，新聞快報一律判斷為不開市、不爬取。\n" \
        "請依 NYSE 官方頁更新 db/seeds/market_holidays.rb 後執行 bin/rails runner db/seeds/market_holidays.rb"
      )
      Rails.logger.error("[MarketCalendar] #{year} 年過期通知發送失敗（Telegram 回傳失敗），1 小時後再試") unless ok
      ok
    rescue StandardError => e
      Rails.logger.error("[MarketCalendar] #{year} 年過期通知發送失敗：#{e.class}: #{e.message}，1 小時後再試")
      false
    end
  end
end
