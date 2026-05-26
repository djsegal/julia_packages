require "json"
db = Package.connection
queries = %w[Time Data Model Plot Array Matrix SOFFC NC GLM] + ["StatsModels.term", "read a Stata file"]
queries << "Time"
Package.transaction do
  db.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")
  db.execute("SET LOCAL statement_timeout = '40s'")
  scopes = queries.map.with_index do |query, index|
    scope = Package.where.not(uuid: nil)
    scope = scope.where(registered: false) if index == queries.length - 1
    [query, PackageSearch.call(scope, query, shallow: false, sorted: false).limit(20)]
  end
  vector = PackageSearch::VECTOR
  timed = ->(&block) do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    result = block.call
    [(1000 * (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)).round(2), result]
  end
  run = ->(sql) { db.select_all(sql).map { |row| row.values_at("id", "search_reason", "search_passage_id") } }
  old_rank = "ts_rank_cd(#{vector},"
  new_rank = "ts_rank_cd(packages.catalog_rank_vector,"
  originals = scopes.map { |_query, scope| timed.call { run.call(scope.to_sql.sub(new_rank, old_rank)) } }
  wide = scopes.first.last
  stages = {}
  stages[:count] = timed.call { wide.except(:select, :order, :limit).count }.first
  stages[:text_membership] = timed.call { db.select_value("SELECT count(*) FROM packages WHERE #{vector} @@ plainto_tsquery('english', 'time')") }.first
  stages[:excerpt_and_serialization] = timed.call do
    rows = wide.map { |pkg| pkg }
    EvidencePassage.for_results(rows).to_json
  end.first
  puts({baseline_stages_ms: stages}.to_json)
  columns = Package.column_names.excluding("catalog_rank_vector").map { |name| db.quote_column_name(name) }.join(", ")
  setup = timed.call do
    db.execute("CREATE TEMP TABLE packages (LIKE public.packages INCLUDING ALL) ON COMMIT DROP")
    db.execute("ALTER TABLE pg_temp.packages ADD COLUMN IF NOT EXISTS catalog_rank_vector tsvector GENERATED ALWAYS AS (#{vector.gsub('packages.', '')}) STORED")
    db.execute("INSERT INTO pg_temp.packages (#{columns}) SELECT #{columns} FROM public.packages")
    db.execute("ANALYZE pg_temp.packages")
  end.first
  puts({stage_setup_ms: setup, row_count: db.select_value("select count(*) from pg_temp.packages"),
        vector_difference_count: db.select_value("SELECT count(*) FROM packages WHERE catalog_rank_vector IS DISTINCT FROM #{vector}"),
        stage_bytes: db.select_value("SELECT pg_total_relation_size('pg_temp.packages')")}.to_json)
  scopes.zip(originals).each do |(query, scope), (before, expected)|
    sql = scope.to_sql.sub(old_rank, new_rank)
    after, actual = timed.call { run.call(sql) }
    raise "Ordering changed for #{query}" unless actual == expected
    puts({query: query, before_ms: before, after_ms: after, rows: actual.size, parity: true}.to_json)
  end
end
