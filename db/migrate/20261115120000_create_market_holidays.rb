# frozen_string_literal: true

# 美股交易日曆（watchlist-news-digest.md P3）：NYSE 休市日與提早收盤日。
# 資料由 db/seeds/market_holidays.rb 以 date upsert，每年 12 月人工更新下一年度。
class CreateMarketHolidays < ActiveRecord::Migration[8.1]
  def change
    create_table :market_holidays do |t|
      t.date   :date,       null: false
      t.string :name,       null: false
      t.string :kind,       null: false   # closed／early_close
      t.string :close_time                # early_close 時的收盤時間（美東，"13:00"）
      t.timestamps
    end
    add_index :market_holidays, :date, unique: true
    add_check_constraint :market_holidays, "kind IN ('closed', 'early_close')", name: "market_holidays_kind"
  end
end
