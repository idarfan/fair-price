# frozen_string_literal: true

# 招財貓新聞快報（watchlist-news-digest.md P4）。一個美東交易日一份；推送結果記在 posted_at／post_error（P5）。
class NewsDigest < ApplicationRecord
  TRADING_DATE_INDEX = "index_news_digests_on_trading_date"

  # create_or_fetch_today! 的結果：digest 是今日那份；created 表示這次是否由本呼叫寫入。
  Outcome = Data.define(:digest, :created)

  validates :trading_date, presence: true, uniqueness: true
  validates :markdown, :generated_at, presence: true

  scope :recent, -> { order(generated_at: :desc) }

  def posted? = posted_at.present?

  # 目前的美東交易日（以美東日期為準，與 MarketCalendar 同一個時區）。
  def self.current_trading_date(at = Time.current) = at.in_time_zone(MarketCalendar::ZONE).to_date

  def self.for_today(at = Time.current) = find_by(trading_date: current_trading_date(at))

  # 寫入今日快報；另一個寫入者（第二個分頁、P6 排程）已先寫入時，回傳那一份而不是丟例外（P4 r1 質詢 1）。
  #
  # 只接住「trading_date 重複」：
  #   - RecordInvalid：uniqueness 驗證查到對方已 commit 的那列（常見情況），且這是唯一一條錯誤。
  #   - RecordNotUnique：兩邊驗證之間的空窗，INSERT 撞上 TRADING_DATE_INDEX。其他 unique 違規照樣丟出。
  #
  # create! 包在 requires_new 的 transaction（外層已有 transaction 時是 savepoint）裡，rescue 在它外面：
  # PG 的語句失敗會中止所在的 transaction，savepoint 先回滾，rescue 裡的 find_by! 才不會 InFailedSqlTransaction。
  def self.create_or_fetch_today!(attrs, at: Time.current)
    trading_date = current_trading_date(at)
    digest = transaction(requires_new: true) { create!(attrs.merge(trading_date: trading_date)) }
    Outcome.new(digest: digest, created: true)
  rescue ActiveRecord::RecordInvalid => e
    raise unless duplicate_trading_date_only?(e.record)

    Outcome.new(digest: find_by!(trading_date: trading_date), created: false)
  rescue ActiveRecord::RecordNotUnique => e
    raise unless e.message.include?(TRADING_DATE_INDEX)

    Outcome.new(digest: find_by!(trading_date: trading_date), created: false)
  end

  def self.duplicate_trading_date_only?(record)
    record.errors.size == 1 && record.errors.of_kind?(:trading_date, :taken)
  end
  private_class_method :duplicate_trading_date_only?
end
