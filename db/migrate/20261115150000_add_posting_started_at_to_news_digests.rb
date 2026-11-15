# frozen_string_literal: true

# 招財貓新聞快報 P5 防連點（2026-11-15 使用者裁示）：publish 以
# UPDATE … WHERE posted_at IS NULL AND posting_started_at IS NULL 搶佔，只有更新到 1 筆的請求才發送。
class AddPostingStartedAtToNewsDigests < ActiveRecord::Migration[8.1]
  def change
    add_column :news_digests, :posting_started_at, :datetime
  end
end
