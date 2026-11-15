# frozen_string_literal: true

# 招財貓新聞快報 P5 防連點（2026-11-15 使用者裁示）：推送鎖。
# 搶鎖、失效接手與令牌式清鎖依 zhaocaimao_push_fix_spec.md P2（NewsDigestPublisher::CLAIM_SQL，
# 失效秒數 NEWS_DIGEST_PUSH_STALE_SECS），不是單純的 posting_started_at IS NULL。
class AddPostingStartedAtToNewsDigests < ActiveRecord::Migration[8.1]
  def change
    add_column :news_digests, :posting_started_at, :datetime
  end
end
