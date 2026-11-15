# frozen_string_literal: true

# 美股交易日曆種子資料（watchlist-news-digest.md P3）。
#
# ⚠️ 每年 12 月要人工更新下一年度的資料（照抄 NYSE 官方頁，不得自行推算）。
#    查詢年份在表中沒有任何資料時，MarketCalendar 一律判斷為不開市並通知 admin（每年一次）。
#
# 來源：NYSE 官方頁 https://www.nyse.com/markets/hours-calendars（2026-11-12 擷取），日期照規格表照抄。
# 名稱為各日對應的 NYSE 假日名稱（規格只列日期）。
# 可重跑：以 date 做 upsert。
#
# 執行：bin/rails runner db/seeds/market_holidays.rb

closed = {
  "2026-01-01" => "New Year's Day",
  "2026-01-19" => "Martin Luther King, Jr. Day",
  "2026-02-16" => "Washington's Birthday",
  "2026-04-03" => "Good Friday",
  "2026-05-25" => "Memorial Day",
  "2026-06-19" => "Juneteenth National Independence Day",
  "2026-07-03" => "Independence Day (observed)",
  "2026-09-07" => "Labor Day",
  "2026-11-26" => "Thanksgiving Day",
  "2026-12-25" => "Christmas Day",
  "2027-01-01" => "New Year's Day",
  "2027-01-18" => "Martin Luther King, Jr. Day",
  "2027-02-15" => "Washington's Birthday",
  "2027-03-26" => "Good Friday",
  "2027-05-31" => "Memorial Day",
  "2027-06-18" => "Juneteenth National Independence Day (observed)",
  "2027-07-05" => "Independence Day (observed)",
  "2027-09-06" => "Labor Day",
  "2027-11-25" => "Thanksgiving Day",
  "2027-12-24" => "Christmas Day (observed)",
  # 2028-01-01 為週六，不放假。
  "2028-01-17" => "Martin Luther King, Jr. Day",
  "2028-02-21" => "Washington's Birthday",
  "2028-04-14" => "Good Friday",
  "2028-05-29" => "Memorial Day",
  "2028-06-19" => "Juneteenth National Independence Day",
  "2028-07-04" => "Independence Day",
  "2028-09-04" => "Labor Day",
  "2028-11-23" => "Thanksgiving Day",
  "2028-12-25" => "Christmas Day"
}.freeze

# 提早收盤（13:00 ET）
early_close = {
  "2026-11-27" => "Day after Thanksgiving",
  "2026-12-24" => "Christmas Eve",
  "2027-11-26" => "Day after Thanksgiving",
  "2028-07-03" => "Independence Day eve",
  "2028-11-24" => "Day after Thanksgiving"
}.freeze

now  = Time.current
rows = closed.map { |date, name| { date: Date.parse(date), name: name, kind: "closed", close_time: nil } } +
       early_close.map { |date, name| { date: Date.parse(date), name: name, kind: "early_close", close_time: "13:00" } }
rows = rows.map { |row| row.merge(created_at: now, updated_at: now) }

MarketHoliday.upsert_all(rows, unique_by: :date, update_only: %i[name kind close_time])
puts "market_holidays：upsert #{rows.size} 筆（closed #{closed.size}＋early_close #{early_close.size}）；表內共 #{MarketHoliday.count} 筆"
