# frozen_string_literal: true

require "rails_helper"

# watchlist-news-digest.md P4 r2（P4 r1 質詢 1）：同一交易日兩個寫入撞在一起時，
# NewsDigest.create_or_fetch_today! 只接住「trading_date 重複」這一種情況，接住後回傳已存在的那份；
# 其他驗證錯誤與其他 unique 違規照樣丟出。P4 controller 與 P6 rake task 共用此方法。
RSpec.describe NewsDigest, type: :model do
  let(:at)    { Time.find_zone!("America/New_York").local(2026, 11, 16, 9, 0) }
  let(:today) { Date.new(2026, 11, 16) }
  let(:attrs) { { markdown: "# 新的一份", tickers: [ "TSM" ], generated_at: at } }

  def existing_today = described_class.create!(trading_date: today, markdown: "# 先寫入的", tickers: [ "UMC" ], generated_at: at)

  describe ".create_or_fetch_today!" do
    it "今日沒有快報：寫入一筆，created 為 true，trading_date 為美東日期" do
      outcome = described_class.create_or_fetch_today!(attrs, at: at)

      expect(outcome.created).to be(true)
      expect(outcome.digest).to be_persisted
      expect(outcome.digest.trading_date).to eq(today)
      expect(described_class.count).to eq(1)
    end

    context "RecordInvalid 分支（uniqueness 驗證先擋下）" do
      it "trading_date 重複是唯一一條錯誤：回傳已存在的那份，created 為 false，不新增" do
        first = existing_today

        outcome = described_class.create_or_fetch_today!(attrs, at: at)

        expect(outcome.created).to be(false)
        expect(outcome.digest).to eq(first)
        expect(described_class.count).to eq(1)
      end

      it "trading_date 重複但還有其他錯誤（markdown 空白）：照樣丟出 RecordInvalid" do
        existing_today

        expect { described_class.create_or_fetch_today!(attrs.merge(markdown: ""), at: at) }
          .to raise_error(ActiveRecord::RecordInvalid, /Markdown/)
      end

      it "與重複無關的驗證錯誤：照樣丟出 RecordInvalid" do
        expect { described_class.create_or_fetch_today!(attrs.merge(generated_at: nil), at: at) }
          .to raise_error(ActiveRecord::RecordInvalid)
        expect(described_class.count).to eq(0)
      end
    end

    context "RecordNotUnique 分支（繞過 uniqueness 驗證，真的打到資料庫 unique index）" do
      before do
        # 模擬兩邊驗證查詢之間的空窗：驗證時還查不到，INSERT 時對方已寫入。
        allow_any_instance_of(ActiveRecord::Validations::UniquenessValidator).to receive(:validate_each)
      end

      it "違反 index_news_digests_on_trading_date：回傳已存在的那份，created 為 false" do
        first = existing_today

        outcome = described_class.create_or_fetch_today!(attrs, at: at)

        expect(outcome.created).to be(false)
        expect(outcome.digest).to eq(first)
        expect(described_class.count).to eq(1)
      end

      it "呼叫端包在外層 transaction 裡：rescue 後的重新查詢仍成功（不會 PG::InFailedSqlTransaction）" do
        first = existing_today

        outcome = described_class.transaction { described_class.create_or_fetch_today!(attrs, at: at) }

        expect(outcome.digest).to eq(first)
        expect(described_class.transaction { described_class.count }).to eq(1)
      end

      it "其他 unique 違規（主鍵 news_digests_pkey 重複）：照樣丟出 RecordNotUnique" do
        other_day = described_class.create!(trading_date: Date.new(2026, 11, 13), markdown: "# x", tickers: [], generated_at: at)

        expect { described_class.create_or_fetch_today!(attrs.merge(id: other_day.id), at: at) }
          .to raise_error(ActiveRecord::RecordNotUnique, /news_digests_pkey/)
      end
    end
  end
end
