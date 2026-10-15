require "json"

connection = ActiveRecord::Base.connection
downloads = "packages.catalog_metadata -> 'downloads'"
start = "(#{downloads}->>'start')"
finish = "(#{downloads}->>'end')"
count = "(#{downloads}->>'successful_user_requests')::bigint"
measured = Package.where.not(uuid: nil).where("#{start} IS NOT NULL AND #{finish} IS NOT NULL")
  .where("#{count} IS NOT NULL")
result = {}
connection.transaction(isolation: :repeatable_read) do
  connection.execute("SET TRANSACTION READ ONLY")
  connection.execute("SET LOCAL statement_timeout = '15s'")
  window = measured.select(Arel.sql(start), Arel.sql(finish)).limit(1)
  old_window = window.order(Arel.sql("#{finish} DESC, #{start} DESC"))
  new_window = window.order(Arel.sql("#{finish} DESC NULLS LAST, #{start} DESC NULLS LAST"))
  dates = connection.select_rows(old_window.to_sql).fetch(0)
  raise "Window changed" unless connection.select_rows(new_window.to_sql) == [dates]

  rank = measured.where("#{start} = ? AND #{finish} = ?", *dates)
  old_rank = rank.order(Arel.sql("#{count} DESC"), updated: :desc, id: :asc)
  new_rank = rank.order(Arel.sql("#{count} DESC NULLS LAST"), updated: :desc, id: :asc)
  [[nil, 0], [nil, 30], [true, 0], [false, 0]].each do |registered, offset|
    old, candidate = [old_rank, new_rank].map do |scope|
      scope = scope.where(registered: registered) unless registered.nil?
      scope.offset(offset).limit(31).pluck(:id)
    end
    raise "Rank changed for #{[registered, offset].inspect}" unless old == candidate
  end

  result[:window] = dates
  result[:index_bytes] = connection.select_value("SELECT pg_relation_size('index_packages_on_request_window_rank')")
  result[:plans] = { window_old: old_window, window_candidate: new_window,
                     rank_old: old_rank.limit(31), rank_candidate: new_rank.limit(31) }.transform_values do |scope|
    plan = JSON.parse(connection.select_value("EXPLAIN (ANALYZE, BUFFERS, TIMING OFF, FORMAT JSON) #{scope.to_sql}")).fetch(0)
    plan.slice("Plan", "Planning Time", "Execution Time")
  end
end
puts JSON.pretty_generate(result)
