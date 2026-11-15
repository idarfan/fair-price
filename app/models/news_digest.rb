# frozen_string_literal: true

# 招財貓新聞快報（watchlist-news-digest.md P4）。一個美東交易日一份；推送結果記在 posted_at／post_error（P5）。
class NewsDigest < ApplicationRecord
  validates :trading_date, presence: true, uniqueness: true
  validates :markdown, :generated_at, presence: true

  scope :recent, -> { order(generated_at: :desc) }

  def posted? = posted_at.present?

  # 目前的美東交易日（以美東日期為準，與 MarketCalendar 同一個時區）。
  def self.current_trading_date(at = Time.current) = at.in_time_zone(MarketCalendar::ZONE).to_date

  def self.for_today(at = Time.current) = find_by(trading_date: current_trading_date(at))
end
