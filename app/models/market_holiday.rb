# frozen_string_literal: true

# NYSE 休市日（closed）與提早收盤日（early_close，close_time 為美東時間）。
# 資料來源與更新方式見 db/seeds/market_holidays.rb；判斷邏輯在 MarketCalendar。
class MarketHoliday < ApplicationRecord
  KINDS = %w[closed early_close].freeze

  validates :date, presence: true, uniqueness: true
  validates :name, presence: true
  validates :kind, inclusion: { in: KINDS }
  validates :close_time, format: { with: /\A\d{2}:\d{2}\z/ }, if: -> { kind == "early_close" }

  scope :in_year, ->(year) { where(date: Date.new(year, 1, 1)..Date.new(year, 12, 31)) }

  def early_close? = kind == "early_close"
end
