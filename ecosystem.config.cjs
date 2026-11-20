module.exports = {
  apps: [
    {
      name: 'fairprice-rails',
      script: './bin/start-rails.sh',
      cwd: '/home/idarfan/fairprice',
      interpreter: '/bin/bash',
      env: {
        RAILS_ENV: 'development',
        HOME: '/home/idarfan',
        PATH: '/home/idarfan/.rbenv/shims:/home/idarfan/.rbenv/bin:/usr/bin:/bin',
        RBENV_ROOT: '/home/idarfan/.rbenv',
      },
      autorestart: true,
      watch: false,
      max_restarts: 5,
      min_uptime: '10s',   // 10s 內掛掉才算 crash
      restart_delay: 5000, // crash 後等 5s 再重啟
    },
    {
      name: 'fairprice-vite',
      script: 'npm',
      args: 'exec vite -- --mode development',
      cwd: '/home/idarfan/fairprice',
      interpreter: 'none',
      autorestart: true,
      watch: false,
      max_restarts: 5,
      restart_delay: 3000,
    },
    // ── 歐歐 Telegram Bot（長輪詢，回應群組 @OhmyOpenClawPriceBot 個股分析）
    {
      name: 'ouou-telegram-bot',
      script: 'bin/rails',
      args: 'runner "TelegramBotPollingService.new.run"',
      cwd: '/home/idarfan/fairprice',
      interpreter: 'none',
      env: {
        RAILS_ENV: 'development',
        HOME: '/home/idarfan',
        PATH: '/home/idarfan/.rbenv/shims:/home/idarfan/.rbenv/bin:/usr/bin:/bin',
        RBENV_ROOT: '/home/idarfan/.rbenv',
      },
      autorestart: true,
      watch: false,
      max_restarts: 10,
      min_uptime: '10s',
      restart_delay: 5000,
    },

    // ── 歐歐每日盤前報告（迴圈模式，腳本內部判斷週一至五 09:00–09:04 ET）
    {
      name: 'ouou-pre-market',
      script: './bin/ouou-pre-market.sh',
      cwd: '/home/idarfan/fairprice',
      interpreter: '/bin/bash',
      env: {
        RAILS_ENV: 'development',
        HOME: '/home/idarfan',
        PATH: '/home/idarfan/.rbenv/shims:/home/idarfan/.rbenv/bin:/usr/bin:/bin',
        RBENV_ROOT: '/home/idarfan/.rbenv',
      },
      autorestart: true,
      watch: false,
      max_restarts: 10,
      min_uptime: '10s',
      restart_delay: 5000,
    },

    // ── IV 每日 ATM IV 快照（收盤後 16:30 ET = 20:30 UTC）
    // 所有 cron 以 UTC 表達（pm2 daemon 啟動時需設 TZ=UTC）
    {
      name: 'iv-daily-snapshot',
      script: './bin/iv-daily-snapshot.sh',
      cwd: '/home/idarfan/fairprice',
      interpreter: '/bin/bash',
      cron_restart: '30 20 * * 1-5',
      autorestart: false,
      watch: false,
    },

    // ── LEAPS IV 環境每日快照（leaps-iv-environment P4）
    // UTC 06:00＝台北 14:00（週二～週六），抓前一個美國交易日收盤；選這個時間是使用者電腦此時通常開著
    {
      name: 'leaps-iv-snapshot',
      script: './bin/leaps_iv_snapshot',
      cwd: '/home/idarfan/fairprice',
      interpreter: '/bin/bash',
      cron_restart: '0 6 * * 2-6',
      autorestart: false,
      watch: false,
    },

    // ── IV 每日 25-delta Skew 快照（收盤後 16:45 ET = 20:45 UTC）
    {
      name: 'iv-skew-snapshot',
      script: './bin/iv-skew-snapshot.sh',
      cwd: '/home/idarfan/fairprice',
      interpreter: '/bin/bash',
      cron_restart: '45 20 * * 1-5',
      autorestart: false,
      watch: false,
    },

    // ── IV 盤中 30 分鐘 Skew 快照（ET 09:00-16:00 = UTC 13:00-20:00）
    // rake task 內部再過濾非交易時段
    {
      name: 'iv-skew-intraday',
      script: './bin/iv-skew-intraday.sh',
      cwd: '/home/idarfan/fairprice',
      interpreter: '/bin/bash',
      cron_restart: '*/30 13-20 * * 1-5',
      autorestart: false,
      watch: false,
    },

    // ── 投資名人堂每日同步（cron 30 5 * * * 為 UTC，= 台北 13:30；P4.1 由 08:30 改，使用者開機時段約 12:00～23:00）
    {
      name: 'hall-of-fame-sync',
      script: './bin/hall-of-fame-sync.sh',
      cwd: '/home/idarfan/fairprice',
      interpreter: '/bin/bash',
      cron_restart: '30 5 * * *',
      autorestart: false,
      watch: false,
    },

    // ── 招財貓新聞快報（watchlist-news-digest P6）：cron 為 UTC，*/15 12-14 ＝ 台北 20:00–22:59 每 15 分鐘
    // 美東 08:00 起才可爬（冬令台北 21:00、夏令 20:00），由 rake 內 MarketCalendar 判斷；今日已有快報則略過。
    // pm2 start／resurrect 時會立刻跑一次，時段外只會記「非爬取時段，略過」。
    {
      name: 'news-digest-run',
      script: './bin/news-digest-run.sh',
      cwd: '/home/idarfan/fairprice',
      interpreter: '/bin/bash',
      cron_restart: '*/15 12-14 * * *',
      autorestart: false,
      watch: false,
    },
  ],
}
