# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_11_15_150000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "barchart_iv_histories", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "trade_date", null: false
    t.decimal "imp_vol", precision: 8, scale: 5
    t.decimal "iv_rank", precision: 6, scale: 2
    t.decimal "iv_pctl", precision: 6, scale: 2
    t.decimal "pc_vol_ratio", precision: 8, scale: 4
    t.bigint "options_volume"
    t.decimal "pc_oi_ratio", precision: 8, scale: 4
    t.bigint "total_oi"
    t.decimal "last_price", precision: 12, scale: 4
    t.datetime "captured_at", null: false
    t.string "source_url", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["symbol", "trade_date"], name: "idx_barchart_iv_histories_unique", unique: true
  end

  create_table "bcvs_chain_snapshots", force: :cascade do |t|
    t.string "symbol", null: false
    t.string "expiration", null: false
    t.jsonb "strikes", default: [], null: false
    t.decimal "underlying_price", precision: 10, scale: 4
    t.datetime "scraped_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["symbol", "expiration"], name: "index_bcvs_chain_snapshots_on_symbol_and_expiration", unique: true
  end

  create_table "bcvs_expiration_snapshots", force: :cascade do |t|
    t.string "symbol", null: false
    t.jsonb "expirations", default: [], null: false
    t.decimal "underlying_price", precision: 10, scale: 4
    t.datetime "scraped_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "price_change", precision: 10, scale: 4
    t.decimal "iv_atm", precision: 8, scale: 4
    t.decimal "hv", precision: 8, scale: 4
    t.decimal "iv_rank", precision: 8, scale: 4
    t.string "latest_earnings"
    t.index ["symbol"], name: "index_bcvs_expiration_snapshots_on_symbol", unique: true
  end

  create_table "column_orders", force: :cascade do |t|
    t.string "table_key", null: false
    t.jsonb "column_keys", default: [], null: false
    t.bigint "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["table_key"], name: "index_column_orders_on_table_key", unique: true
    t.index ["updated_by_id"], name: "index_column_orders_on_updated_by_id"
  end

  create_table "daily_bars", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "bar_date", null: false
    t.decimal "open_price", precision: 10, scale: 4, null: false
    t.decimal "high_price", precision: 10, scale: 4, null: false
    t.decimal "low_price", precision: 10, scale: 4, null: false
    t.decimal "close_price", precision: 10, scale: 4, null: false
    t.bigint "volume"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["symbol", "bar_date"], name: "idx_daily_bars_unique", unique: true
    t.check_constraint "high_price >= low_price", name: "daily_bars_high_ge_low"
    t.check_constraint "low_price > 0::numeric", name: "daily_bars_low_positive"
    t.check_constraint "volume IS NULL OR volume >= 0", name: "daily_bars_volume_non_negative"
  end

  create_table "fetch_logs", force: :cascade do |t|
    t.string "symbol", null: false
    t.string "fetch_type", null: false
    t.string "status", null: false
    t.text "error_detail"
    t.datetime "fetched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["status"], name: "index_fetch_logs_on_status"
    t.index ["symbol", "fetched_at"], name: "index_fetch_logs_on_symbol_and_fetched_at"
  end

  create_table "fundamentals", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "snapshot_date", null: false
    t.datetime "fetched_at", null: false
    t.bigint "market_cap_k"
    t.bigint "shares_outstanding_k"
    t.decimal "annual_revenue_m", precision: 12, scale: 2
    t.decimal "annual_income_m", precision: 12, scale: 2
    t.decimal "ebit_m", precision: 12, scale: 2
    t.decimal "ebitda_m", precision: 12, scale: 2
    t.decimal "beta_60m", precision: 6, scale: 4
    t.decimal "pe_ttm", precision: 8, scale: 2
    t.decimal "ps_ratio", precision: 8, scale: 2
    t.decimal "pb_ratio", precision: 8, scale: 2
    t.decimal "pcf_ratio", precision: 8, scale: 2
    t.decimal "eps_ttm", precision: 10, scale: 4
    t.decimal "most_recent_eps", precision: 10, scale: 4
    t.date "most_recent_earnings_date"
    t.date "next_earnings_date"
    t.string "earnings_time"
    t.decimal "dividend_annual", precision: 8, scale: 4
    t.decimal "dividend_yield", precision: 6, scale: 4
    t.string "sector"
    t.integer "analyst_strong_buy"
    t.integer "analyst_moderate_buy"
    t.integer "analyst_hold"
    t.integer "analyst_sell"
    t.decimal "iv", precision: 8, scale: 4
    t.decimal "hist_vol", precision: 8, scale: 4
    t.integer "iv_percentile"
    t.decimal "iv_rank", precision: 5, scale: 2
    t.decimal "expected_move_pct", precision: 8, scale: 4
    t.decimal "put_call_vol_ratio", precision: 6, scale: 4
    t.decimal "put_call_oi_ratio", precision: 6, scale: 4
    t.integer "options_volume"
    t.integer "options_avg_volume"
    t.integer "open_interest"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "eps_estimate_current_qtr"
    t.decimal "eps_growth_est_yoy"
    t.decimal "eps_prior_year_estimate"
    t.index ["symbol", "snapshot_date"], name: "index_fundamentals_on_symbol_and_snapshot_date", unique: true
  end

  create_table "hof_filings", force: :cascade do |t|
    t.bigint "official_id", null: false
    t.string "source", null: false
    t.string "doc_id", null: false
    t.string "filing_type", null: false
    t.integer "year"
    t.date "filing_date"
    t.string "pdf_url"
    t.string "pdf_path"
    t.string "sha256"
    t.string "parse_status", default: "pending", null: false
    t.text "parse_error"
    t.datetime "parsed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["official_id"], name: "index_hof_filings_on_official_id"
    t.index ["parse_status"], name: "index_hof_filings_on_parse_status"
    t.index ["source", "doc_id"], name: "index_hof_filings_on_source_and_doc_id", unique: true
  end

  create_table "hof_holdings", force: :cascade do |t|
    t.bigint "filing_id", null: false
    t.string "owner", null: false
    t.text "asset_name", null: false
    t.string "ticker"
    t.string "asset_type"
    t.string "value_label"
    t.bigint "value_min"
    t.bigint "value_max"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["filing_id"], name: "index_hof_holdings_on_filing_id"
  end

  create_table "hof_officials", force: :cascade do |t|
    t.string "slug", null: false
    t.string "display_name", null: false
    t.string "category", null: false
    t.string "source", null: false
    t.string "last_name", null: false
    t.string "first_name", null: false
    t.string "district"
    t.string "title"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_hof_officials_on_slug", unique: true
  end

  create_table "hof_option_details", force: :cascade do |t|
    t.bigint "transaction_id", null: false
    t.string "option_right"
    t.decimal "strike", precision: 12, scale: 4
    t.date "expiration"
    t.integer "contracts_stated"
    t.decimal "underlying_close", precision: 12, scale: 4
    t.decimal "premium_ref", precision: 12, scale: 4
    t.string "premium_source"
    t.integer "contracts_est_min"
    t.integer "contracts_est_max"
    t.decimal "premium_implied_min", precision: 12, scale: 4
    t.decimal "premium_implied_max", precision: 12, scale: 4
    t.text "calc_note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["transaction_id"], name: "index_hof_option_details_on_transaction_id", unique: true
  end

  create_table "hof_sync_runs", force: :cascade do |t|
    t.string "source", null: false
    t.datetime "started_at", null: false
    t.datetime "finished_at"
    t.integer "new_filings_count", default: 0, null: false
    t.integer "error_count", default: 0, null: false
    t.text "error_log"
    t.jsonb "http_validators", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "kind", default: "index", null: false
    t.index ["source", "kind", "started_at"], name: "index_hof_sync_runs_on_source_and_kind_and_started_at"
  end

  create_table "hof_transactions", force: :cascade do |t|
    t.bigint "filing_id", null: false
    t.string "owner", null: false
    t.text "asset_name", null: false
    t.string "ticker"
    t.string "asset_type_code"
    t.string "tx_type"
    t.date "tx_date"
    t.date "notified_date"
    t.string "amount_label"
    t.bigint "amount_min"
    t.bigint "amount_max"
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["filing_id"], name: "index_hof_transactions_on_filing_id"
    t.index ["ticker"], name: "index_hof_transactions_on_ticker"
  end

  create_table "iv_daily_snapshots", force: :cascade do |t|
    t.string "ticker", null: false
    t.date "snapshot_date", null: false
    t.decimal "atm_iv", precision: 8, scale: 4
    t.decimal "atm_strike", precision: 10, scale: 2
    t.decimal "current_price", precision: 10, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ticker", "snapshot_date"], name: "index_iv_daily_snapshots_on_ticker_and_snapshot_date", unique: true
  end

  create_table "iv_queries", force: :cascade do |t|
    t.string "ticker", null: false
    t.decimal "strike", precision: 10, scale: 2
    t.date "expiry_date"
    t.string "option_type", null: false
    t.decimal "current_price", precision: 10, scale: 2
    t.decimal "delta", precision: 6, scale: 4
    t.decimal "iv", precision: 8, scale: 4
    t.decimal "ivr_1y", precision: 6, scale: 2
    t.decimal "ivp_1y", precision: 6, scale: 2
    t.decimal "ivr_2y", precision: 6, scale: 2
    t.decimal "ivp_2y", precision: 6, scale: 2
    t.integer "available_days"
    t.string "data_quality"
    t.boolean "low_iv_signal", default: false, null: false
    t.datetime "queried_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ticker", "queried_at"], name: "index_iv_queries_on_ticker_and_queried_at", order: { queried_at: :desc }
  end

  create_table "iv_watchlists", force: :cascade do |t|
    t.string "symbol", null: false
    t.string "group_tag", default: "general"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["group_tag"], name: "index_iv_watchlists_on_group_tag"
    t.index ["user_id", "symbol"], name: "index_iv_watchlists_on_user_id_and_symbol", unique: true
  end

  create_table "leaps_iv_snapshots", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "as_of_date", null: false
    t.decimal "spot", precision: 12, scale: 4
    t.decimal "cm540_atm_iv", precision: 8, scale: 5
    t.decimal "bc_hv", precision: 8, scale: 5
    t.string "bc_hv_label"
    t.string "source", null: false
    t.datetime "captured_at", null: false
    t.string "source_url", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["symbol", "as_of_date"], name: "idx_leaps_iv_snapshots_unique", unique: true
  end

  create_table "leaps_iv_surface_points", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "as_of_date", null: false
    t.date "expiration", null: false
    t.integer "dte"
    t.decimal "strike", precision: 12, scale: 4, null: false
    t.decimal "moneyness", precision: 6, scale: 4
    t.decimal "call_iv", precision: 8, scale: 5
    t.decimal "delta", precision: 6, scale: 4
    t.datetime "captured_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["symbol", "as_of_date", "expiration", "strike"], name: "idx_leaps_iv_surface_points_unique", unique: true
  end

  create_table "leaps_option_chain_snapshots", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "expiration_date", null: false
    t.integer "dte"
    t.decimal "strike", precision: 10, scale: 4, null: false
    t.string "option_type", null: false
    t.decimal "bid", precision: 10, scale: 4
    t.decimal "ask", precision: 10, scale: 4
    t.decimal "last_price", precision: 10, scale: 4
    t.decimal "underlying_price", precision: 10, scale: 4
    t.integer "volume"
    t.integer "open_interest"
    t.decimal "delta", precision: 8, scale: 6
    t.decimal "iv", precision: 8, scale: 6
    t.decimal "itm_probability", precision: 8, scale: 6
    t.decimal "vol_oi_ratio", precision: 8, scale: 4
    t.datetime "scraped_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "vega", precision: 10, scale: 6
    t.decimal "intrinsic_value", precision: 10, scale: 4
    t.decimal "extrinsic_value", precision: 10, scale: 4
    t.index ["symbol", "expiration_date", "strike", "option_type"], name: "idx_leaps_chain_unique", unique: true
    t.index ["symbol", "scraped_at"], name: "idx_leaps_chain_symbol_scraped"
  end

  create_table "leaps_spread_quotes", force: :cascade do |t|
    t.string "symbol", null: false
    t.string "expiration", null: false
    t.date "expiration_date", null: false
    t.decimal "strike", precision: 10, scale: 4, null: false
    t.decimal "bid", precision: 10, scale: 4
    t.decimal "ask", precision: 10, scale: 4
    t.decimal "last", precision: 10, scale: 4
    t.decimal "delta", precision: 8, scale: 6
    t.decimal "underlying_price", precision: 10, scale: 4
    t.datetime "scraped_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["symbol", "expiration", "scraped_at"], name: "idx_leaps_spread_quotes_freshness"
    t.index ["symbol", "expiration", "strike"], name: "idx_leaps_spread_quotes_unique", unique: true
  end

  create_table "margin_positions", force: :cascade do |t|
    t.decimal "buy_price", precision: 15, scale: 4, null: false
    t.date "closed_on"
    t.datetime "created_at", null: false
    t.date "opened_on", null: false
    t.integer "position", default: 0, null: false
    t.decimal "sell_price", precision: 15, scale: 4
    t.decimal "shares", precision: 15, scale: 5, null: false
    t.string "status", default: "open", null: false
    t.string "symbol", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["status", "opened_on"], name: "index_margin_positions_on_status_and_opened_on"
    t.index ["user_id"], name: "index_margin_positions_on_user_id"
    t.check_constraint "buy_price > 0::numeric", name: "buy_price_positive"
    t.check_constraint "sell_price IS NULL OR sell_price > 0::numeric", name: "sell_price_positive"
    t.check_constraint "shares > 0::numeric", name: "shares_positive"
  end

  create_table "market_holidays", force: :cascade do |t|
    t.date "date", null: false
    t.string "name", null: false
    t.string "kind", null: false
    t.string "close_time"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["date"], name: "index_market_holidays_on_date", unique: true
    t.check_constraint "kind::text = ANY (ARRAY['closed'::character varying, 'early_close'::character varying]::text[])", name: "market_holidays_kind"
  end

  create_table "max_pain_contract_snapshots", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "snapshot_date", null: false
    t.datetime "fetched_at", null: false
    t.jsonb "max_pain_by_expiry", default: []
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "available_expirations", default: []
    t.index ["symbol", "snapshot_date"], name: "index_max_pain_contract_snapshots_on_symbol_and_snapshot_date", unique: true
  end

  create_table "max_pain_snapshots", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "snapshot_date", null: false
    t.datetime "fetched_at", null: false
    t.string "expiration", null: false
    t.integer "dte"
    t.decimal "last_price", precision: 10, scale: 2
    t.decimal "max_pain_strike", precision: 10, scale: 2
    t.jsonb "strikes", default: []
    t.jsonb "call_pain", default: []
    t.jsonb "put_pain", default: []
    t.jsonb "call_oi", default: []
    t.jsonb "put_oi", default: []
    t.jsonb "iv_combined", default: []
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "strikes_filter", default: "show_all", null: false
    t.string "volume_oi_filter", default: "open_interest", null: false
    t.index ["symbol", "snapshot_date", "expiration", "strikes_filter", "volume_oi_filter"], name: "idx_max_pain_snapshots_filter_unique", unique: true
  end

  create_table "news_digests", force: :cascade do |t|
    t.date "trading_date", null: false
    t.text "markdown", null: false
    t.jsonb "tickers", default: [], null: false
    t.datetime "generated_at", null: false
    t.datetime "posted_at"
    t.text "post_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "posting_started_at"
    t.index ["generated_at"], name: "index_news_digests_on_generated_at"
    t.index ["trading_date"], name: "index_news_digests_on_trading_date", unique: true
  end

  create_table "option_snapshots", force: :cascade do |t|
    t.decimal "ask", precision: 10, scale: 4
    t.decimal "bid", precision: 10, scale: 4
    t.string "contract_symbol", null: false
    t.datetime "created_at", null: false
    t.date "expiration", null: false
    t.decimal "implied_volatility", precision: 8, scale: 6
    t.boolean "in_the_money", default: false, null: false
    t.decimal "last_price", precision: 10, scale: 4
    t.integer "open_interest"
    t.string "option_type", null: false
    t.datetime "snapped_at", null: false
    t.date "snapshot_date", null: false
    t.decimal "strike", precision: 10, scale: 4, null: false
    t.bigint "tracked_ticker_id", null: false
    t.decimal "underlying_price", precision: 10, scale: 4
    t.datetime "updated_at", null: false
    t.integer "volume"
    t.index "tracked_ticker_id, date_trunc('hour'::text, snapped_at), contract_symbol", name: "idx_option_snapshots_hourly", unique: true
    t.index ["expiration"], name: "index_option_snapshots_on_expiration"
    t.index ["option_type", "strike"], name: "index_option_snapshots_on_option_type_and_strike"
    t.index ["snapshot_date"], name: "index_option_snapshots_on_snapshot_date"
    t.check_constraint "bid > 0::numeric OR ask > 0::numeric OR last_price > 0::numeric", name: "chk_option_has_market_quote"
  end

  create_table "options_flow_trades", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "snapshot_date", null: false
    t.datetime "fetched_at", null: false
    t.string "option_type"
    t.decimal "strike", precision: 10, scale: 2
    t.timestamptz "expires_at"
    t.integer "dte"
    t.decimal "trade_price", precision: 8, scale: 4
    t.integer "size"
    t.string "side"
    t.bigint "premium"
    t.integer "volume"
    t.integer "open_interest"
    t.decimal "iv", precision: 6, scale: 4
    t.decimal "delta", precision: 5, scale: 4
    t.string "trade_condition"
    t.string "open_close"
    t.string "trade_time"
    t.boolean "is_cancelled", default: false, null: false
    t.boolean "is_multi_leg", default: false, null: false
    t.boolean "is_stock_combo", default: false, null: false
    t.boolean "urgency_high", default: false, null: false
    t.boolean "likely_institutional", default: false, null: false
    t.boolean "low_liquidity_period", default: false, null: false
    t.boolean "timing_anomaly", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "large_premium", default: false, null: false
    t.index ["symbol", "snapshot_date", "is_cancelled", "is_multi_leg"], name: "idx_oft_directional"
  end

  create_table "options_flows", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "snapshot_date", null: false
    t.datetime "fetched_at", null: false
    t.bigint "bullish_sentiment"
    t.bigint "bearish_sentiment"
    t.bigint "net_sentiment"
    t.bigint "bullish_delta"
    t.bigint "bearish_delta"
    t.bigint "delta_imbalance"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "call_premium_total"
    t.bigint "put_premium_total"
    t.decimal "call_put_ratio"
    t.integer "large_call_count"
    t.integer "large_put_count"
    t.bigint "ask_call_premium"
    t.bigint "ask_put_premium"
    t.integer "sweep_block_count"
    t.integer "total_trades_loaded"
    t.decimal "ask_call_put_ratio"
    t.integer "high_delta_call_count"
    t.bigint "long_dte_call_premium"
    t.bigint "short_dte_put_premium"
    t.jsonb "top_large_orders"
    t.index ["symbol", "snapshot_date"], name: "index_options_flows_on_symbol_and_snapshot_date", unique: true
  end

  create_table "options_snapshots", force: :cascade do |t|
    t.datetime "cached_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.datetime "created_at", null: false
    t.decimal "current_price", precision: 10, scale: 4
    t.string "expiration_date"
    t.decimal "iv_rank", precision: 5, scale: 2
    t.decimal "iv_skew", precision: 6, scale: 4
    t.decimal "pc_ratio", precision: 6, scale: 4
    t.jsonb "raw_data", default: {}, null: false
    t.string "symbol", null: false
    t.datetime "updated_at", null: false
    t.index ["cached_at"], name: "index_options_snapshots_on_cached_at"
    t.index ["symbol", "expiration_date"], name: "index_options_snapshots_on_symbol_expiration"
    t.index ["symbol"], name: "index_options_snapshots_on_symbol"
  end

  create_table "ownership_holders", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "filing_date"
    t.bigint "market_value"
    t.string "name", null: false
    t.bigint "ownership_snapshot_id", null: false
    t.decimal "pct", precision: 8, scale: 4
    t.decimal "pct_change", precision: 8, scale: 4
    t.datetime "updated_at", null: false
    t.index ["ownership_snapshot_id", "name"], name: "index_ownership_holders_on_ownership_snapshot_id_and_name", unique: true
  end

  create_table "ownership_snapshots", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.decimal "insider_pct", precision: 6, scale: 2
    t.integer "institution_count"
    t.decimal "institutional_pct", precision: 6, scale: 2
    t.string "quarter", null: false
    t.date "snapshot_date", null: false
    t.string "ticker", null: false
    t.datetime "updated_at", null: false
    t.index ["ticker", "quarter"], name: "index_ownership_snapshots_on_ticker_and_quarter", unique: true
    t.index ["ticker", "snapshot_date"], name: "index_ownership_snapshots_on_ticker_and_snapshot_date"
  end

  create_table "pmcc_leg_quotes", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "expiration_date", null: false
    t.decimal "strike", precision: 10, scale: 4, null: false
    t.string "option_type", default: "Call", null: false
    t.integer "dte"
    t.decimal "bid", precision: 10, scale: 4
    t.decimal "ask", precision: 10, scale: 4
    t.decimal "mid", precision: 10, scale: 4
    t.decimal "delta", precision: 8, scale: 6
    t.decimal "iv", precision: 8, scale: 6
    t.integer "open_interest"
    t.decimal "underlying_price", precision: 10, scale: 4
    t.datetime "scraped_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["symbol", "expiration_date", "strike"], name: "idx_pmcc_leg_quotes_unique", unique: true
  end

  create_table "pmcc_pnl_events", force: :cascade do |t|
    t.bigint "pmcc_position_id", null: false
    t.string "event_type", null: false
    t.decimal "realized_pnl", precision: 15, scale: 4, null: false
    t.decimal "fees", precision: 15, scale: 4, default: "0.0", null: false
    t.jsonb "quote_snapshot"
    t.datetime "occurred_at", null: false
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["pmcc_position_id", "occurred_at"], name: "index_pmcc_pnl_events_on_pmcc_position_id_and_occurred_at"
    t.index ["pmcc_position_id"], name: "index_pmcc_pnl_events_on_pmcc_position_id"
    t.check_constraint "fees >= 0::numeric", name: "pmcc_pnl_events_fees_non_negative"
  end

  create_table "pmcc_positions", force: :cascade do |t|
    t.string "ticker", null: false
    t.integer "long_contracts", default: 1, null: false
    t.decimal "long_strike", precision: 10, scale: 4, null: false
    t.date "long_expiration", null: false
    t.decimal "long_entry_cost", precision: 10, scale: 4, null: false
    t.date "long_entry_date", null: false
    t.string "status", default: "active", null: false
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["ticker", "status"], name: "index_pmcc_positions_on_ticker_and_status"
    t.index ["user_id", "ticker", "status"], name: "index_pmcc_positions_on_user_id_and_ticker_and_status"
    t.index ["user_id"], name: "index_pmcc_positions_on_user_id"
    t.check_constraint "long_contracts > 0", name: "pmcc_positions_contracts_positive"
    t.check_constraint "long_entry_cost > 0::numeric", name: "pmcc_positions_entry_cost_positive"
    t.check_constraint "long_strike > 0::numeric", name: "pmcc_positions_strike_positive"
  end

  create_table "pmcc_short_call_snapshots", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "expiration_date", null: false
    t.integer "dte"
    t.decimal "strike", precision: 10, scale: 4, null: false
    t.string "option_type", default: "Call", null: false
    t.decimal "bid", precision: 10, scale: 4
    t.decimal "ask", precision: 10, scale: 4
    t.decimal "mid_price", precision: 10, scale: 4
    t.decimal "last_price", precision: 10, scale: 4
    t.decimal "moneyness", precision: 8, scale: 4
    t.decimal "underlying_price", precision: 10, scale: 4
    t.decimal "change", precision: 10, scale: 4
    t.decimal "percent_change", precision: 8, scale: 4
    t.integer "volume"
    t.integer "open_interest"
    t.integer "oi_change"
    t.decimal "vol_oi_ratio", precision: 8, scale: 4
    t.decimal "iv", precision: 8, scale: 6
    t.decimal "delta", precision: 8, scale: 6
    t.decimal "gamma", precision: 10, scale: 6
    t.decimal "theta", precision: 10, scale: 6
    t.decimal "vega", precision: 10, scale: 6
    t.decimal "rho", precision: 10, scale: 6
    t.decimal "theoretical_price", precision: 10, scale: 4
    t.decimal "itm_probability", precision: 8, scale: 6
    t.decimal "intrinsic_value", precision: 10, scale: 4
    t.decimal "extrinsic_value", precision: 10, scale: 4
    t.date "last_trade_date"
    t.datetime "scraped_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["symbol", "expiration_date", "strike"], name: "idx_pmcc_short_unique", unique: true
    t.index ["symbol", "scraped_at"], name: "idx_pmcc_short_symbol_scraped"
  end

  create_table "pmcc_short_legs", force: :cascade do |t|
    t.bigint "pmcc_position_id", null: false
    t.integer "contracts", default: 1, null: false
    t.decimal "short_strike", precision: 10, scale: 4, null: false
    t.date "short_expiration", null: false
    t.decimal "premium_collected", precision: 10, scale: 4, null: false
    t.datetime "opened_at", null: false
    t.string "status", default: "open", null: false
    t.decimal "close_cost", precision: 10, scale: 4
    t.datetime "closed_at"
    t.bigint "rolled_to_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["pmcc_position_id", "status"], name: "index_pmcc_short_legs_on_pmcc_position_id_and_status"
    t.index ["pmcc_position_id"], name: "index_pmcc_short_legs_on_pmcc_position_id"
    t.index ["rolled_to_id"], name: "index_pmcc_short_legs_on_rolled_to_id"
    t.check_constraint "close_cost IS NULL OR close_cost >= 0::numeric", name: "pmcc_short_legs_close_cost_non_negative"
    t.check_constraint "contracts > 0", name: "pmcc_short_legs_contracts_positive"
    t.check_constraint "short_strike > 0::numeric", name: "pmcc_short_legs_strike_positive"
  end

  create_table "portfolios", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "position", default: 0, null: false
    t.decimal "sell_price", precision: 15, scale: 2
    t.decimal "shares", precision: 15, scale: 5, null: false
    t.string "symbol", null: false
    t.decimal "unit_cost", precision: 15, scale: 5, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["symbol"], name: "index_portfolios_on_symbol"
    t.index ["user_id"], name: "index_portfolios_on_user_id"
    t.check_constraint "sell_price IS NULL OR sell_price > 0::numeric", name: "sell_price_positive"
    t.check_constraint "shares > 0::numeric", name: "shares_positive"
    t.check_constraint "unit_cost > 0::numeric", name: "unit_cost_positive"
  end

  create_table "price_alerts", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "condition", default: "above", null: false
    t.datetime "created_at", null: false
    t.text "notes"
    t.integer "position", default: 0, null: false
    t.string "symbol", null: false
    t.decimal "target_price", precision: 12, scale: 4, null: false
    t.datetime "triggered_at"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["active"], name: "index_price_alerts_on_active"
    t.index ["position"], name: "index_price_alerts_on_position"
    t.index ["symbol"], name: "index_price_alerts_on_symbol"
    t.index ["user_id"], name: "index_price_alerts_on_user_id"
    t.check_constraint "target_price > 0::numeric", name: "target_price_positive"
  end

  create_table "skew_rank_daily", force: :cascade do |t|
    t.string "ticker", null: false
    t.date "snapshot_date", null: false
    t.decimal "put_iv_025", precision: 8, scale: 6
    t.decimal "call_iv_025", precision: 8, scale: 6
    t.decimal "skew_pts", precision: 6, scale: 2
    t.decimal "skew_rank", precision: 5, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ticker", "snapshot_date"], name: "index_skew_rank_daily_on_ticker_and_snapshot_date", unique: true
  end

  create_table "skew_rank_intradays", force: :cascade do |t|
    t.string "ticker", null: false
    t.datetime "snapshot_time", null: false
    t.decimal "put_iv_025", precision: 10, scale: 6
    t.decimal "call_iv_025", precision: 10, scale: 6
    t.decimal "skew_pts", precision: 8, scale: 4
    t.decimal "current_price", precision: 10, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["snapshot_time"], name: "index_skew_rank_intradays_on_snapshot_time"
    t.index ["ticker", "snapshot_time"], name: "index_skew_rank_intradays_on_ticker_and_snapshot_time", unique: true
  end

  create_table "strike_chain_snapshots", force: :cascade do |t|
    t.string "symbol", null: false
    t.jsonb "strikes", default: [], null: false
    t.decimal "spot_price", precision: 10, scale: 4
    t.datetime "scraped_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "last_query_strike", precision: 10, scale: 4
    t.date "chain_expiration_date"
    t.index ["symbol"], name: "index_strike_chain_snapshots_on_symbol", unique: true
  end

  create_table "technical_analyses", force: :cascade do |t|
    t.string "symbol", null: false
    t.date "snapshot_date", null: false
    t.datetime "fetched_at", null: false
    t.decimal "ma_5d", precision: 10, scale: 2
    t.decimal "ma_price_chg_5d", precision: 10, scale: 2
    t.decimal "ma_pct_chg_5d", precision: 8, scale: 4
    t.bigint "ma_avg_vol_5d"
    t.decimal "ma_20d", precision: 10, scale: 2
    t.decimal "ma_price_chg_20d", precision: 10, scale: 2
    t.decimal "ma_pct_chg_20d", precision: 8, scale: 4
    t.bigint "ma_avg_vol_20d"
    t.decimal "ma_50d", precision: 10, scale: 2
    t.decimal "ma_price_chg_50d", precision: 10, scale: 2
    t.decimal "ma_pct_chg_50d", precision: 8, scale: 4
    t.bigint "ma_avg_vol_50d"
    t.decimal "ma_100d", precision: 10, scale: 2
    t.decimal "ma_price_chg_100d", precision: 10, scale: 2
    t.decimal "ma_pct_chg_100d", precision: 8, scale: 4
    t.bigint "ma_avg_vol_100d"
    t.decimal "ma_200d", precision: 10, scale: 2
    t.decimal "ma_price_chg_200d", precision: 10, scale: 2
    t.decimal "ma_pct_chg_200d", precision: 8, scale: 4
    t.bigint "ma_avg_vol_200d"
    t.decimal "ma_ytd", precision: 10, scale: 2
    t.decimal "ma_price_chg_ytd", precision: 10, scale: 2
    t.decimal "ma_pct_chg_ytd", precision: 8, scale: 4
    t.bigint "ma_avg_vol_ytd"
    t.decimal "stoch_raw_9d", precision: 8, scale: 4
    t.decimal "stoch_k_9d", precision: 8, scale: 4
    t.decimal "stoch_d_9d", precision: 8, scale: 4
    t.decimal "stoch_rs_9d", precision: 8, scale: 4
    t.decimal "stoch_raw_14d", precision: 8, scale: 4
    t.decimal "stoch_k_14d", precision: 8, scale: 4
    t.decimal "stoch_d_14d", precision: 8, scale: 4
    t.decimal "stoch_rs_14d", precision: 8, scale: 4
    t.decimal "stoch_raw_20d", precision: 8, scale: 4
    t.decimal "stoch_k_20d", precision: 8, scale: 4
    t.decimal "stoch_d_20d", precision: 8, scale: 4
    t.decimal "stoch_rs_20d", precision: 8, scale: 4
    t.decimal "stoch_raw_50d", precision: 8, scale: 4
    t.decimal "stoch_k_50d", precision: 8, scale: 4
    t.decimal "stoch_d_50d", precision: 8, scale: 4
    t.decimal "stoch_rs_50d", precision: 8, scale: 4
    t.decimal "stoch_raw_100d", precision: 8, scale: 4
    t.decimal "stoch_k_100d", precision: 8, scale: 4
    t.decimal "stoch_d_100d", precision: 8, scale: 4
    t.decimal "stoch_rs_100d", precision: 8, scale: 4
    t.decimal "atr_9d", precision: 10, scale: 4
    t.decimal "atr_pct_9d", precision: 8, scale: 4
    t.decimal "adr_9d", precision: 10, scale: 4
    t.decimal "adr_pct_9d", precision: 8, scale: 4
    t.decimal "atr_14d", precision: 10, scale: 4
    t.decimal "atr_pct_14d", precision: 8, scale: 4
    t.decimal "adr_14d", precision: 10, scale: 4
    t.decimal "adr_pct_14d", precision: 8, scale: 4
    t.decimal "atr_20d", precision: 10, scale: 4
    t.decimal "atr_pct_20d", precision: 8, scale: 4
    t.decimal "adr_20d", precision: 10, scale: 4
    t.decimal "adr_pct_20d", precision: 8, scale: 4
    t.decimal "atr_50d", precision: 10, scale: 4
    t.decimal "atr_pct_50d", precision: 8, scale: 4
    t.decimal "adr_50d", precision: 10, scale: 4
    t.decimal "adr_pct_50d", precision: 8, scale: 4
    t.decimal "atr_100d", precision: 10, scale: 4
    t.decimal "atr_pct_100d", precision: 8, scale: 4
    t.decimal "adr_100d", precision: 10, scale: 4
    t.decimal "adr_pct_100d", precision: 8, scale: 4
    t.decimal "adx_9d", precision: 8, scale: 4
    t.decimal "di_plus_9d", precision: 8, scale: 4
    t.decimal "di_minus_9d", precision: 8, scale: 4
    t.decimal "hist_vol_9d", precision: 8, scale: 4
    t.decimal "adx_14d", precision: 8, scale: 4
    t.decimal "di_plus_14d", precision: 8, scale: 4
    t.decimal "di_minus_14d", precision: 8, scale: 4
    t.decimal "hist_vol_14d", precision: 8, scale: 4
    t.decimal "adx_20d", precision: 8, scale: 4
    t.decimal "di_plus_20d", precision: 8, scale: 4
    t.decimal "di_minus_20d", precision: 8, scale: 4
    t.decimal "hist_vol_20d", precision: 8, scale: 4
    t.decimal "adx_50d", precision: 8, scale: 4
    t.decimal "di_plus_50d", precision: 8, scale: 4
    t.decimal "di_minus_50d", precision: 8, scale: 4
    t.decimal "hist_vol_50d", precision: 8, scale: 4
    t.decimal "adx_100d", precision: 8, scale: 4
    t.decimal "di_plus_100d", precision: 8, scale: 4
    t.decimal "di_minus_100d", precision: 8, scale: 4
    t.decimal "hist_vol_100d", precision: 8, scale: 4
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["symbol", "snapshot_date"], name: "index_technical_analyses_on_symbol_and_snapshot_date", unique: true
  end

  create_table "tracked_tickers", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.jsonb "config", default: {}, null: false
    t.datetime "created_at", null: false
    t.string "name"
    t.string "symbol", null: false
    t.datetime "updated_at", null: false
    t.index ["active"], name: "index_tracked_tickers_on_active"
    t.index ["symbol"], name: "index_tracked_tickers_on_symbol", unique: true
  end

  create_table "user_activities", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.integer "kind", null: false
    t.string "path"
    t.string "action_name"
    t.string "activity_token"
    t.datetime "started_at", null: false
    t.datetime "ended_at"
    t.integer "duration_ms"
    t.jsonb "metadata", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "referrer_path"
    t.index ["user_id", "kind", "started_at"], name: "index_user_activities_on_user_id_and_kind_and_started_at"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", null: false
    t.string "google_uid", null: false
    t.string "totp_secret"
    t.boolean "totp_enabled", default: false, null: false
    t.text "backup_codes"
    t.integer "status", default: 0, null: false
    t.boolean "admin", default: false, null: false
    t.integer "session_version", default: 0, null: false
    t.datetime "approved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "last_login_at"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["google_uid"], name: "index_users_on_google_uid", unique: true
  end

  create_table "volap_snapshots", force: :cascade do |t|
    t.string "symbol", null: false
    t.datetime "scraped_at", null: false
    t.string "period_key", null: false
    t.string "aggregation", null: false
    t.decimal "price_min", precision: 10, scale: 4, null: false
    t.decimal "price_max", precision: 10, scale: 4, null: false
    t.decimal "zone", precision: 10, scale: 6, null: false
    t.integer "poc_index", null: false
    t.jsonb "inputs", default: {}, null: false
    t.jsonb "bars", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["symbol", "scraped_at"], name: "idx_volap_symbol_scraped"
    t.check_constraint "poc_index >= 0", name: "volap_poc_index_non_negative"
    t.check_constraint "price_max > price_min", name: "volap_range_ordered"
    t.check_constraint "zone > 0::numeric", name: "volap_zone_positive"
  end

  create_table "watched_tickers", force: :cascade do |t|
    t.string "ticker", null: false
    t.datetime "added_at", null: false
    t.datetime "last_fetched_at"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ticker"], name: "index_watched_tickers_on_ticker", unique: true
  end

  create_table "watchlist_items", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name"
    t.integer "position", default: 0, null: false
    t.string "symbol", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["position"], name: "index_watchlist_items_on_position"
    t.index ["user_id", "symbol"], name: "index_watchlist_items_on_user_id_and_symbol", unique: true
  end

  add_foreign_key "column_orders", "users", column: "updated_by_id"
  add_foreign_key "hof_filings", "hof_officials", column: "official_id"
  add_foreign_key "hof_holdings", "hof_filings", column: "filing_id"
  add_foreign_key "hof_option_details", "hof_transactions", column: "transaction_id"
  add_foreign_key "hof_transactions", "hof_filings", column: "filing_id"
  add_foreign_key "iv_watchlists", "users"
  add_foreign_key "margin_positions", "users"
  add_foreign_key "option_snapshots", "tracked_tickers"
  add_foreign_key "ownership_holders", "ownership_snapshots"
  add_foreign_key "pmcc_pnl_events", "pmcc_positions"
  add_foreign_key "pmcc_positions", "users"
  add_foreign_key "pmcc_short_legs", "pmcc_positions"
  add_foreign_key "pmcc_short_legs", "pmcc_short_legs", column: "rolled_to_id"
  add_foreign_key "portfolios", "users"
  add_foreign_key "price_alerts", "users"
  add_foreign_key "user_activities", "users"
  add_foreign_key "watchlist_items", "users"
end
