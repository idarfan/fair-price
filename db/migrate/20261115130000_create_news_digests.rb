# frozen_string_literal: true

# 招財貓新聞快報（watchlist-news-digest.md P4）：每個美東交易日一份。
# trading_date unique：同一交易日只產生一份（P6 冪等）。
class CreateNewsDigests < ActiveRecord::Migration[8.1]
  def change
    create_table :news_digests do |t|
      t.date     :trading_date, null: false   # 美東交易日
      t.text     :markdown,     null: false
      t.jsonb    :tickers,      null: false, default: []
      t.datetime :generated_at, null: false
      t.datetime :posted_at
      t.text     :post_error
      t.timestamps
    end
    add_index :news_digests, :generated_at
    add_index :news_digests, :trading_date, unique: true
  end
end
