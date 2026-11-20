#!/bin/bash
# 招財貓新聞快報排程（watchlist-news-digest P6）
# pm2 cron: */15 12-14 * * *（UTC，= 台北 20:00–22:59；pm2 daemon 必須以 TZ=UTC 啟動）
# 是否真的爬取／推送由 rake 內 MarketCalendar.crawl_allowed?（美東 08:00 起）與「今日已有快報」決定。

set -e

export HOME=/home/idarfan
export RBENV_ROOT="$HOME/.rbenv"
export PATH="$RBENV_ROOT/shims:$RBENV_ROOT/bin:/usr/bin:/bin"

eval "$(rbenv init -)"
cd /home/idarfan/fairprice

if [ -f .env ]; then
  set -a; source .env; set +a
fi

exec bundle exec rake news_digest:run
