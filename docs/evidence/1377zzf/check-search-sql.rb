# Measure the ordered SELECT independently of HTTP and record early lookup cost.
query = "Dataframse"
connection = Package.connection
Package.transaction do
  connection.execute("SET TRANSACTION READ ONLY")
  connection.execute("SET LOCAL statement_timeout = '6s'")
  checks = 3.times.map do
    trace = []
    subscriber = ->(event) { trace << event.duration }
    relation = ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") do
      Package.uncached { PackageSearch.call(Package.all, query, shallow: false, sorted: false).limit(61) }
    end
    raw = Package.uncached { connection.select_value("EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) #{relation.to_sql}") }
    plan = JSON.parse(raw).first
    collect_indexes = lambda do |node|
      [node["Index Name"], *node.fetch("Plans", []).flat_map { |child| collect_indexes.call(child) }].compact
    end
    { ordered_select_execution_ms: plan.fetch("Execution Time"), planning_ms: plan.fetch("Planning Time"),
      early_sql_events_ms: trace.map { |sample| sample.round(3) },
      ordered_select_indexes: collect_indexes.call(plan.fetch("Plan")) }
  end
  puts JSON.generate(query: query, samples: checks)
end
