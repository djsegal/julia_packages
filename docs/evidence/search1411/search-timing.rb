require_relative "../../../bin/perf_budget"

port = Integer(ARGV.fetch(0))
raise "Use a private loopback port" unless port.between?(1024, 65_535) && port != 3777
raise "Use a private search database" unless ActiveRecord::Base.connection_db_config.database.start_with?("search1411") ||
  ActiveRecord::Base.connection_db_config.database == "perf1407"

def wait_for_laptop
  return unless ENV["SEARCH1411_LOCAL"] == "1"

  sleep 10 while `uptime`[/load averages?:\s*([\d.]+)/, 1].to_f >= 15
end

Rails.cache = ActiveSupport::Cache::MemoryStore.new
app = Rack::Deflater.new(Rails.application, if: ->(_env, _status, headers, _body) {
  headers["content-type"].to_s.start_with?("text/html")
})
server = Puma::Server.new(->(env) { PerfBudget.measure(app, env) }, nil, min_threads: 1, max_threads: 1)
server.add_tcp_listener("127.0.0.1", port)
server.run
begin
  PerfBudget.sample(port, PerfBudget::WARMUP_PATH, 200)
  queries = Rails.root.join("docs/evidence/perf1407/perf-queries.txt").read.lines.map(&:strip).reject(&:empty?)
  rows = %w[/packages /api/v1/search].to_h do |route|
    cases = queries.map do |query|
      wait_for_laptop
      params = { search: query }
      params[:summary] = "compact" if route.start_with?("/api/")
      path = "#{route}?#{URI.encode_www_form(params)}"
      Rails.cache.clear
      cold = PerfBudget.sample(port, path, 200)
      warm = Array.new(3) { PerfBudget.sample(port, path, 200) }
      { query: query, cold: cold, warm: warm }
    end
    [route, cases]
  end
  p95 = rows.transform_values do |cases|
    samples = cases.flat_map { |row| row.fetch(:warm) }
    %i[server_ms ttfb_ms].to_h { |key| [key, PerfBudget.p95(samples.pluck(key))] }
  end
  status_failures = rows.values.flatten.count do |row|
    [row.fetch(:cold), *row.fetch(:warm)].any? { |sample| sample.fetch(:status) != 200 }
  end
  puts JSON.pretty_generate(warm_p95_ms: p95, status_failures: status_failures, routes: rows)
  exit(status_failures.zero? && p95.values.flat_map(&:values).max <= 200 ? 0 : 1)
ensure
  server.stop(true)
end
