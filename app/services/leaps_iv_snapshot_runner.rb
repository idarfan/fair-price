# frozen_string_literal: true

# 每日 LEAPS IV 快照（leaps-iv-environment.md P4）。由 bin/leaps_iv_snapshot（pm2 排程）呼叫。
#
# 標的：config/leaps_iv.yml 的 watchlist ∪ 最近 30 天在 /leaps 實際抓取過的 symbol（fetch_logs），
# 去重、依字母排序，最多 max_symbols 個（超出寫 log 並略過）。
# 每個標的依序（不並行）：取獨佔鎖 → LEAPS IV 曲面＋cm540（source: scheduled）→ Barchart 歷史
# （沒有任何列時 backfill，否則 latest）→ 放鎖。單一標的失敗或逾時只記 log，不中斷其他標的。
class LeapsIvSnapshotRunner
  LOG_PATH      = Rails.root.join("log/leaps_iv_snapshot.log")
  RECENT_DAYS   = 30
  QUERY_STATUSES = %w[success cached partial_error].freeze
  # 每個標的放鎖後先停這麼久再拿下一個：advisory lock 不排隊，排程放鎖後幾毫秒就重拿，
  # 每 POLL_S 秒才重試一次的互動查詢永遠搶不到，只能等整輪跑完（2026-11-06 P4 實測 AMD 等了 5 分半）。
  # 必須大於 LeapsIvCdpLock::POLL_S，正在等的查詢才一定有一次重試落在空檔裡。
  YIELD_GAP_S = 5

  def initialize(logger: ActiveSupport::Logger.new(LOG_PATH), config: LeapsIvConfig.load)
    @logger = logger
    @config = config
  end

  # 回傳 { "TSM" => :ok, ... }；本輪標的皆已成功時回 {}。
  # cron（pm2 的 cron_restart）有值時，本輪（上一次排定時間起）已成功的標的略過，只補抓沒成功的：
  # pm2 會在同一輪晚到重複觸發（2026-12-02 14:02 跑完、14:26 又整輪重抓 7 檔）。手動執行沒有 cron，一律全抓。
  def run(cron: nil, now: Time.now.utc)
    candidates = target_symbols
    done       = done_this_round(candidates, cron, now)
    @logger.info("[snapshot] 本輪已成功，略過：#{done.join(',')}") if done.any?
    symbols = candidates - done
    if candidates.any? && symbols.empty?
      @logger.info("[snapshot] 本輪標的皆已成功，整輪略過")
      return {}
    end

    @logger.info("[snapshot] 開始：#{symbols.size} 個標的 #{symbols.join(',')}")
    results = symbols.each_with_index.to_h do |sym, i|
      sleep YIELD_GAP_S if i.positive? # 讓等鎖的互動查詢先做
      [ sym, snapshot(sym) ]
    end
    @logger.info("[snapshot] 結束：#{results.map { |s, r| "#{s}=#{r}" }.join(' ')}")
    results
  end

  # P7.1：pm2 cron 提早觸發時整輪略過（不取鎖、不抓取）。cron 是 pm2 傳給子程序的環境變數 cron_restart；
  # 手動執行沒有這個變數，一律照跑。字串格式不支援時寧可照跑，不讓排程整個停掉。
  def early_fire?(cron, now: Time.now.utc)
    return false if cron.blank?

    guard = LeapsIvCronGuard.new(cron)
    return false unless guard.early?(now)

    @logger.info("[snapshot] pm2 cron 提早觸發，略過：現在 #{now.utc.iso8601}，" \
                 "下一次排定 #{guard.next_at(now).utc.iso8601}（cron #{cron}，UTC）")
    true
  rescue LeapsIvCronGuard::Unsupported => e
    @logger.warn("[snapshot] cron #{cron.inspect} 無法判斷提早觸發，照常執行：#{e.message}")
    false
  end

  # bin/leaps_iv_snapshot --backfill SYMBOL
  def backfill(symbol)
    symbol = symbol.to_s.upcase
    with_lock(symbol, "backfill") do
      result = BarchartScraperService.new(symbol).fetch_barchart_iv_history(mode: "backfill", source: "scheduled")
      @logger.info("[snapshot] #{symbol} backfill：#{result[:status]} #{result[:errors].join('; ')}")
      result[:status] == "success" ? :ok : :error
    end
  rescue StandardError => e
    @logger.error("[snapshot] #{symbol} backfill 失敗：#{e.class}: #{e.message}")
    :error
  end

  def target_symbols
    max = @config.fetch("max_symbols")
    all = (Array(@config.fetch("watchlist")) + recent_query_symbols).map { |s| s.to_s.upcase }.uniq.sort
    if all.size > max
      @logger.warn("[snapshot] 標的 #{all.size} 個超過 max_symbols #{max}，略過：#{all.drop(max).join(',')}")
    end
    all.first(max)
  end

  private

  # P0 偵察「LEAPS 查詢紀錄」的查詢（fetch_logs，只算實際抓取過的狀態）
  def recent_query_symbols
    FetchLog.where(fetch_type: "leaps", status: QUERY_STATUSES)
            .where(fetched_at: RECENT_DAYS.days.ago..)
            .distinct.order(:symbol).pluck(:symbol)
  end

  # 本輪起點（cron 上一次排定時間）之後，IV 曲面（排程寫的，source=scheduled）與 Barchart 歷史都成功的標的。
  # 互動查詢的 Barchart 歷史一樣是當天資料，所以不限來源；IV 曲面互動查詢走另一條路徑，只認排程的。
  def done_this_round(symbols, cron, now)
    return [] if cron.blank? || symbols.empty?

    since = LeapsIvCronGuard.new(cron).prev_at(now)
    ok    = FetchLog.where(symbol: symbols, status: "success", fetched_at: since..)
    iv    = ok.where(fetch_type: "leaps_iv_surface").where("error_detail LIKE ?", "source=scheduled%").distinct.pluck(:symbol)
    hist  = ok.where(fetch_type: "barchart_iv_history").distinct.pluck(:symbol)
    symbols & iv & hist
  rescue LeapsIvCronGuard::Unsupported => e
    @logger.warn("[snapshot] cron #{cron.inspect} 無法判斷本輪起點，照常全部抓：#{e.message}")
    []
  end

  def snapshot(symbol)
    with_lock(symbol, "snapshot") do
      service = BarchartScraperService.new(symbol)
      iv      = service.fetch_leaps_iv_snapshot(source: "scheduled", timeout: @config.fetch("per_symbol_timeout_sec"))
      mode    = BarchartIvHistory.for_symbol(symbol).exists? ? "latest" : "backfill"
      history = service.fetch_barchart_iv_history(mode: mode, source: "scheduled")
      @logger.info("[snapshot] #{symbol}：IV #{iv[:status]}（points=#{iv[:points].inspect} cm540=#{iv[:cm540].inspect}#{missing_note(iv)}）" \
                   "，Barchart #{mode} #{history[:status]} #{(iv[:errors] + history[:errors]).join('; ')}".strip)
      outcome(iv[:status], history[:status])
    end
  rescue StandardError => e
    @logger.error("[snapshot] #{symbol} 失敗：#{e.class}: #{e.message}")
    :error
  end

  # P7.1：重試後仍沒載入、沿用當天舊點的到期日（P4 r2 質詢 2）；空的時候 log 格式不變
  def missing_note(iv)
    missing = Array(iv[:missing])
    missing.empty? ? "" : " missing=#{missing.join(',')}"
  end

  # 美股盤中依規則略過（pm2 start 會立即執行一次、或手動在盤中跑）不是失敗，記成 :skipped
  def outcome(*statuses)
    return :ok if statuses.all?("success")
    return :skipped if statuses.all?("skipped_regular_session")

    :error
  end

  def with_lock(symbol, what, &)
    LeapsIvCdpLock.exclusive(wait: @config.fetch("lock_wait_sec"), label: "IV 快照排程 #{symbol} #{what}",
                             logger: @logger, &)
  end
end
