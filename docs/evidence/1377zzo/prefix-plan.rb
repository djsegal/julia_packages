require "json"
connection = Package.connection
index = connection.select_one(<<~SQL)
  SELECT pg_relation_size(indexrelid) AS bytes, indisvalid AS valid,
         pg_get_indexdef(indexrelid) AS definition
  FROM pg_index WHERE indexrelid = to_regclass('index_packages_on_shallow_search')
SQL
cases = ["DataFram", "DelaunayTriang", "zznoneqltyx", "kernel density", "package", "name/path"].flat_map do |query|
  [
    [query, "pg_search", Package.shallow_search(query).reorder(nil).select(:id)],
    [query, "http_search", PackageSearch.call(Package.where.not(uuid: nil), query, shallow: true, sorted: false).limit(20)],
    [query, "sorted_registered", PackageSearch.call(Package.where(registered: true), query, shallow: true, sorted: true).order(:name).limit(20)]
  ]
end
read_plan = lambda do |node|
  node.slice("Node Type", "Relation Name", "Index Name", "Actual Rows", "Actual Loops", "Shared Hit Blocks", "Shared Read Blocks")
    .merge("Plans" => node.fetch("Plans", []).map { |child| read_plan.call(child) })
end
rows = cases.map do |query, shape, relation|
  sql = relation.to_sql
  plan = JSON.parse(connection.select_value("EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) #{sql}")).first
  ids = connection.select_all(sql).map { |row| row.fetch("id") }
  ids.sort! if shape == "pg_search"
  [query, shape, plan["Execution Time"], Digest::SHA256.hexdigest(ids.join(",")), ids.size, read_plan.call(plan["Plan"])]
end
puts JSON.pretty_generate(index: index, rows: rows)
