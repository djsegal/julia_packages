require 'json'

# Read-only diagnostic for simple single-token searches. The existing relation supplies candidate and ordering expressions.
connection = Package.connection
Package.transaction(isolation: :repeatable_read) do
  connection.execute('SET TRANSACTION READ ONLY')
  connection.execute("SET LOCAL statement_timeout = '15s'")
  checks = [
    ['Time', {}, 0], ['image', {}, 0], ['mesh', {}, 0], ['fit', {}, 0],
    ['Time', {}, 20], ['Time', {registration: 'registered'}, 40], ['mesh', {registration: 'unregistered'}, 20],
    ['mesh', {topic: 'computational-meshes'}, 20], ['image', {min_stars: '5'}, 40],
    ['SOFFC', {registration: 'unregistered', topic: 'control-systems'}, 20]
  ]
  checks.each do |query, filters, offset|
    controller = CatalogController.new
    controller.params = ActionController::Parameters.new(filters)
    scope = controller.send(:filter_packages, Package.where.not(uuid: nil))
    results = PackageSearch.call(scope, query, shallow: false, sorted: false).limit(20).offset(offset)
    order = results.order_values.first.to_s
    priority = order[/\ACASE WHEN .*? END(?=,)/]
    unless priority
      puts JSON.generate({query: query, filters: filters, offset: offset, status: 'exact_or_special_route'})
      next
    end
    eligible = results.except(:order,:limit,:offset,:select).select('packages.id', "#{priority} AS relevance_tier").to_sql
    restricted = <<~SQL
      WITH candidates AS MATERIALIZED (#{eligible}), cutoff AS (
        SELECT max(relevance_tier) AS tier FROM (SELECT relevance_tier FROM candidates ORDER BY relevance_tier LIMIT #{20 + offset}) best
      )
      SELECT packages.id FROM packages JOIN candidates ON candidates.id = packages.id
      WHERE candidates.relevance_tier <= (SELECT tier FROM cutoff)
      ORDER BY #{order.sub(priority,'candidates.relevance_tier')} LIMIT 20 OFFSET #{offset}
    SQL
    original = results.except(:select).select('packages.id').to_sql
    ids = {}
    elapsed = {}
    variants = { original: original, restricted: restricted }.to_a
    3.times do |round|
      variants.rotate(round % 2).each do |kind, sql|
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        ids[kind] = Package.uncached { connection.select_values(sql) }
        elapsed[kind] = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000
      end
      abort "Ordering changed for #{query} #{filters} offset #{offset}" unless ids[:original] == ids[:restricted]
      puts JSON.generate({query: query, filters: filters, offset: offset, round: round + 1,
                          equivalent: true, rows: ids[:original].length, elapsed_ms: elapsed})
    end
  end
end
