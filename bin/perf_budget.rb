#!/usr/bin/env ruby
# Run with bundle exec ruby bin/perf_budget.rb against an isolated candidate database.
require_relative "../config/environment"
require "net/http"
require "optparse"
require "puma"
require "rack/deflater"
require "open3"

module PerfBudget
  WARM_MS = 150
  SEARCH_P95_MS = 200
  COLD_MS = 600
  HTML_BYTES = 100_000
  WARMUP_PATH = "/"
  WARM_SAMPLES = 5

  def self.now
    Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
  end

  def self.p95(values)
    values.sort.fetch((0.95 * values.size).ceil - 1)
  end

  def self.median(values)
    values.sort[values.size / 2]
  end

  def self.n_plus_one(queries)
    queries.group_by { |sql, _| sql.gsub(/(?<== )-?\d+\b|'(?:[^']|'')*'/, "?") }
      .filter_map do |sql, rows|
        batched = sql.match?(/"id" > \$\d+ ORDER BY .*"id" ASC LIMIT \$\d+\z/) &&
          rows.all? { |_, binds| binds.last.is_a?(Integer) && binds.last >= 100 }
        sql if !batched && rows.uniq.size >= 3
      end
  end

  def self.measure(app, env)
    queries = []
    thread = Thread.current
    listener = lambda do |_name, _start, _finish, _id, payload|
      sql = payload[:sql].strip
      if Thread.current == thread && !payload[:cached] && !%w[SCHEMA TRANSACTION].include?(payload[:name])
        queries << [sql, payload[:binds].map { |bind| bind.respond_to?(:value_for_database) ? bind.value_for_database : bind }]
      end
    end
    started = now
    status, headers, body = ActiveSupport::Notifications.subscribed(listener, "sql.active_record") { app.call(env) }
    headers["x-perf-server-ms"] = (now - started).round(2).to_s
    headers["x-perf-queries"] = queries.size.to_s
    selects = queries.select { |sql, _| sql.match?(/\ASELECT\b/i) }
    headers["x-perf-repeated-selects"] = n_plus_one(selects).size.to_s
    if ENV["PERF_SQL_LOG"]
      File.open(ENV["PERF_SQL_LOG"], "a") do |file|
        file.puts(JSON.generate(path: env["REQUEST_URI"], queries: queries.map(&:first), repeated: n_plus_one(selects)))
      end
    end
    [status, headers, body]
  end

  def self.sample(port, path, expected_status)
    bytes = 0
    response = nil
    ttfb = nil
    started = now
    Net::HTTP.start("127.0.0.1", port, nil, open_timeout: 5, read_timeout: 60) do |http|
      request = Net::HTTP::Get.new(path, "Accept-Encoding" => "gzip",
        "Ahoy-Visit" => "92b3e31e-268e-4e16-bc73-a8565089db71")
      http.request(request) do |incoming|
        response = incoming
        incoming.read_body do |chunk|
          ttfb ||= now - started
          bytes += chunk.bytesize
        end
      end
    end
    {
      status: response.code.to_i, expected_status: expected_status,
      server_ms: Float(response["x-perf-server-ms"]), ttfb_ms: (ttfb || now - started).round(2),
      bytes: bytes, html: response["content-type"].to_s.start_with?("text/html"),
      encoding: response["content-encoding"], queries: Integer(response["x-perf-queries"]),
      repeated_selects: Integer(response["x-perf-repeated-selects"])
    }
  end

  def self.cases(snapshot)
    uuid = "7876af07-990d-54b4-ab0e-23690620f79a"
    release = "#{uuid}/23338594-aafe-5451-b93e-139f81909106/0.5.5"
    example = Package.find_by!(uuid: uuid)
    evidence_id = EvidencePassage.attributable.where(package_uuid: uuid).pick(:id) ||
      EvidencePassage.attributable.where(package_uuid: "f6369f11-7733-5829-9624-2563aa707210").pick(:id)
    category = Category.joins(:labels).where.not(labels: { catalog_evidence: nil }).order(:slug).pick(:slug)
    user = User.order(:id).first!
    historical = URI.encode_www_form_component(LegacyRegistry.browse(nil).first.fetch("name"))
    snapshot_path = "/api/v1/snapshots/#{snapshot}"
    routes = [
      "/", "/trending", "/trending?view=requests", "/packages", "/p", "/packages/example", "/p/#{example.slug}",
      "/p/#{example.slug}.json", "/p/xmlstructtools", "/categories", "/categories/#{category}", "/c", "/c/#{category}",
      "/users", "/users/#{user.to_param}", "/u", "/u/#{user.to_param}", "/history", "/history/#{historical}",
      "/suggestions", "/suggestions.csv", "/p/#{example.slug}/correction", "/analytics", "/coverage", "/changes", "/observations",
      "/compare?left=ForwardDiff&right=Zygote",
      "/releases/#{release}", "/releases/#{release}/dependents", "/evidence",
      "/evidence/#{evidence_id}", "/api/v1/packages", "/api/v1/packages/#{uuid}", "/api/v1/topics",
      "/api/v1/search", "/api/v1/search/preview?search=CSV", "/api/v1/jump?search=Example",
      "/api/v1/compare?left=ForwardDiff&right=Zygote", "/api/v1/evidence?search=ForwardDiff.jacobian",
      "/api/v1/coverage", "/api/v1/releases/#{release}", "/api/v1/releases/#{release}/dependents",
      "/opensearch.xml", "/robots.txt", "/sitemap.xml", "/llms.txt", "/api/v1/catalog.sha256",
      "/api/v1/catalog.jsonl.gz", snapshot_path, "#{snapshot_path}/catalog.jsonl.gz",
      "#{snapshot_path}/delta.jsonl.gz", "#{snapshot_path}/observations.json"
    ].compact.to_h { |path| [path, 200] }
    routes["/sitemap.xml.gz"] = 200
    routes["/api/v1/search"] = 400
    helpers = Rails.application.routes.url_helpers
    if helpers.respond_to?(:explore_path)
      signals = DiscoverySignals.new({ catalog_revision: snapshot })
      owner = signals.owners.keys.first
      subject = signals.subjects.first.fetch(:slug)
      explore = [
        helpers.explore_path, helpers.explore_ecosystems_path,
        helpers.explore_ecosystem_path(owner: owner), helpers.explore_topic_path(slug: subject),
        helpers.explore_weekly_path, helpers.explore_weekly_path(format: :atom)
      ]
      explore.each { |path| routes[path] = 200 }
    end
    owner = Package.where("catalog_metadata ? 'documented_example'").order(:id).find_each.find do |package|
      package.documented_examples(include_history: true).any? { |entry| entry.dig("files", "example.jl").is_a?(String) }
    end
    example_file = owner.documented_examples(include_history: true).find { |entry| entry.dig("files", "example.jl").is_a?(String) }
    routes["/packages/#{owner.uuid}/example/#{example_file.fetch('tree')}/example.jl"] = 200
    queries = Rails.root.join("docs/evidence/perf1407/perf-queries.txt").read.lines.map(&:strip)
    raise "Expected 20 distinct queries" unless queries.uniq.size == 20 && queries.size == 20

    searches = queries.flat_map do |query|
      ["/packages?#{URI.encode_www_form(search: query)}",
       "/api/v1/search?#{URI.encode_www_form(search: query, summary: "compact")}"]
    end
    [routes.merge(searches.to_h { |path| [path, 200] }), searches]
  end

  def self.run
    options = { warm_samples: WARM_SAMPLES }
    parser = OptionParser.new do |args|
      args.on("--port PORT", Integer) { |port| options[:port] = port }
      args.on("--snapshot SHA256") { |snapshot| options[:snapshot] = snapshot }
      args.on("--warm-samples COUNT", Integer) { |count| options[:warm_samples] = count }
      args.on("--publication-gate") { options[:publication_gate] = true }
      args.on("--incumbent-replay PATH") { |path| options[:incumbent_replay] = path }
    end
    parser.parse!(ARGV)
    port = options.fetch(:port)
    snapshot = options.fetch(:snapshot)
    raise ArgumentError, "Supply a lane port, SHA-256, and an odd number of at least #{WARM_SAMPLES} warm samples" unless
      (1024..65_535).cover?(port) && port != 3777 && snapshot.match?(/\A[a-f0-9]{64}\z/) &&
      options[:warm_samples] >= WARM_SAMPLES && options[:warm_samples].odd?
    database = ActiveRecord::Base.connection_db_config.database
    raise "Use an isolated database" if database.in?(%w[julia_packages_development julia_packages_production])
    root = Pathname.new(ENV.fetch("JULIAPACKAGES_DATA")).realpath
    production = ENV["JULIAPACKAGES_PRODUCTION_DATA"]
    raise "Use an isolated catalog data root" if production && File.exist?(production) && root == Pathname.new(production).realpath

    receipt = root.join("maintenance/catalog-refresh.json")
    receipt_before = receipt.binread
    raise "Candidate receipt differs from expected snapshot" unless JSON.parse(receipt_before)["catalog_sha256"] == snapshot

    if options[:publication_gate]
      unless ActiveRecord::Base.connection_pool.internal_metadata[CatalogImport::SNAPSHOT_KEY] == snapshot
        raise "Candidate database projection differs from expected snapshot"
      end
      incumbent = JSON.parse(File.read(options.fetch(:incumbent_replay))).fetch("summary")
      raise "Incumbent replay is incomplete" unless incumbent.values_at("queries", "identity_total", "task_total") == [40, 10, 14]

      incumbent_hits = Integer(incumbent.fetch("task_top_five"))
      raise "Incumbent task score is out of range" unless (0..14).cover?(incumbent_hits)

      minimum_task_hits = [7, incumbent_hits].max
    end
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    cases, searches = cases(snapshot)
    deflater = Rack::Deflater.new(Rails.application, if: ->(_env, _status, headers, _body) {
      headers["content-type"].to_s.start_with?("text/html")
    })
    server = Puma::Server.new(->(env) { measure(deflater, env) }, nil, min_threads: 1, max_threads: 1)
    server.add_tcp_listener("127.0.0.1", port)
    server.run
    # Warm the fresh process with one untimed request so boot cost is not charged to the first route.
    warmup = sample(port, WARMUP_PATH, 200)
    rows = cases.map do |path, status|
      Rails.cache.clear
      cold = sample(port, path, status)
      warm = Array.new(options[:warm_samples]) { sample(port, path, status) }
      { path: path, cold: cold, warm: warm }
    end

    failures = rows.flat_map do |row|
      tests = []
      all = [row[:cold], *row[:warm]]
      tests << "HTTP status" if all.any? { |s| s[:status] != s[:expected_status] }
      tests << "cold server time" if row[:cold][:server_ms] > COLD_MS
      # Judge the median warm sample. A single slow warm sample was a GC pause that the request happened to
      # absorb, not route cost (speed1413: 14-17 of 601 requests did GC work, and the slow samples were those).
      tests << "warm server time" if median(row[:warm].pluck(:server_ms)) > WARM_MS
      tests << "compressed HTML" if all.any? { |s| s[:html] && s[:bytes].positive? && (s[:encoding] != "gzip" || s[:bytes] >= HTML_BYTES) }
      tests << "possible N+1" if all.any? { |s| s[:repeated_selects].positive? }
      tests.map { |test| "#{row[:path]}: #{test}" }
    end
    search_p95 = searches.group_by { |path| path.split("?").first }.transform_values do |paths|
      samples = rows.select { |row| paths.include?(row[:path]) }.flat_map { |row| row[:warm] }
      { server_ms: p95(samples.pluck(:server_ms)), ttfb_ms: p95(samples.pluck(:ttfb_ms)) }
    end
    search_p95.each do |path, timings|
      timings.each { |metric, ms| failures << "#{path}: warm p95 #{metric} #{ms}" if ms > SEARCH_P95_MS }
    end
    if options[:publication_gate]
      output, error, status = Open3.capture3("python3", Rails.root.join("bin/search_benchmark.py").to_s,
        "--port", port.to_s, "--snapshot", snapshot, "--minimum-task-hits", minimum_task_hits.to_s,
        "--maximum-zero-results", "0")
      begin
        replay = JSON.parse(output)
      rescue JSON::ParserError
        replay = { error: error.lines.last.to_s.strip, exit_status: status.exitstatus }
        failures << "Frozen replay did not provide a receipt"
      end
      failures << "Frozen replay regression or request failure" unless status.success?
    end
    raise "Candidate receipt changed during verification" unless receipt.binread == receipt_before
    if options[:publication_gate] && ActiveRecord::Base.connection_pool.internal_metadata[CatalogImport::SNAPSHOT_KEY] != snapshot
      raise "Candidate database projection changed during verification"
    end

    puts JSON.pretty_generate(snapshot: snapshot, warmup: warmup.merge(path: WARMUP_PATH, timed: false), search_p95_ms: search_p95, routes: rows, replay: replay, failures: failures)
    failures.empty? ? 0 : 1
  ensure
    server&.stop(true)
  end
end

exit PerfBudget.run if $PROGRAM_NAME == __FILE__
