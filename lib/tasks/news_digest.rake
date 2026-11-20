# frozen_string_literal: true

namespace :news_digest do
  desc "招財貓新聞快報排程（watchlist-news-digest P6）：爬取時段內、今日尚無快報時產生並推送；失敗 exit 1"
  task run: :environment do
    # pm2 logs 收的是 stdout：把 Rails.logger 的 info 以上同步印到 stdout，
    # NewsDigestPublisher 的「推送結束 … message_ids=[…]」才看得到（不另寫一行重複的 log）。
    stdout = ActiveSupport::Logger.new($stdout)
    stdout.level     = :info
    stdout.formatter = proc do |severity, time, _progname, message|
      "#{time.in_time_zone('Asia/Taipei').strftime('%Y-%m-%d %H:%M:%S')} 台北 #{severity} #{message}\n"
    end
    Rails.logger.broadcast_to(stdout)
    result = begin
      NewsDigestScheduledRun.new.call
    ensure
      Rails.logger.stop_broadcasting_to(stdout)
    end
    exit result.exit_code unless result.exit_code.zero?
  end
end
