require 'json'
def build_sql(query, packages)
  EvidencePassage.search(query, packages: packages)
    .where("evidence_passages.kind IN (?) OR evidence_passages.id IN (?)", %w[example heading paragraph],
           EvidencePassage::DOCUMENTATION_CORRECTIONS.keys).limit(20).to_sql
end
connection = EvidencePassage.connection
def hash_costs(node)
  measured = node["Node Type"] == "Hash" ? [node.slice("Actual Total Time", "Actual Loops", "Peak Memory Usage")] : []
  measured + Array(node["Plans"]).flat_map { |child| hash_costs(child) }
end

legacy = Module.new do
  def release_scope(packages, version)
    super(packages, version) if version
    joins('INNER JOIN packages ON packages.uuid = evidence_passages.package_uuid')
      .where(packages: {id: packages.reselect(:id)})
      .where(<<~SQL.squish)
        packages.catalog_metadata->>'latest_version' = evidence_passages.locator->>'version' AND EXISTS (
          SELECT 1 FROM jsonb_array_elements(packages.catalog_metadata->'registrations') AS registration
          WHERE registration->'registry'->>'uuid' = evidence_passages.locator->>'registry'
          AND registration->'versions'->(evidence_passages.locator->>'version')->>'git-tree-sha1' = evidence_passages.tree
          AND registration->'versions'->(evidence_passages.locator->>'version')->>'yanked' IS DISTINCT FROM 'true'
        )
      SQL
  end
end
original = EvidencePassage.method(:release_scope)
old_release_scope = legacy.instance_method(:release_scope)
root = Pathname.new(ENV.fetch('JULIAPACKAGES_DATA'))
receipt_path = root.join('maintenance/catalog-refresh.json')
pin = JSON.parse(receipt_path.read).fetch('catalog_sha256')
results = EvidencePassage.uncached do
  EvidencePassage.transaction do
    connection.execute('SET TRANSACTION ISOLATION LEVEL REPEATABLE READ')
    connection.execute("SET LOCAL statement_timeout = '15s'")
    counts = connection.select_one(<<~SQL)
      WITH required AS MATERIALIZED (
        SELECT DISTINCT p.id AS package_id, p.uuid AS package_uuid, reg->'registry'->>'uuid' AS registry,
                        latest.version, reg->'versions'->latest.version->>'git-tree-sha1' AS tree
        FROM packages p CROSS JOIN LATERAL (VALUES (p.catalog_metadata->>'latest_version')) AS latest(version)
        CROSS JOIN LATERAL jsonb_array_elements(p.catalog_metadata->'registrations') reg
        WHERE p.uuid IS NOT NULL AND reg->'registry'->>'uuid' IS NOT NULL
          AND reg->'versions'->latest.version->>'git-tree-sha1' IS NOT NULL
          AND reg->'versions'->latest.version->>'yanked' IS DISTINCT FROM 'true'
      ), projected AS (
        SELECT package_id, package_uuid, registry, version, tree FROM current_evidence_releases
      )
      SELECT (SELECT count(*) FROM required) AS coordinates,
             (SELECT count(*) FROM (SELECT * FROM required EXCEPT SELECT * FROM projected) AS missing) AS missing,
             (SELECT count(*) FROM (SELECT * FROM projected EXCEPT SELECT * FROM required) AS extra) AS extra
    SQL
    raise counts.inspect unless counts.values_at("missing", "extra") == [0, 0]
    scope = Package.where.not(uuid: nil)
    trials = [['compute', scope], ['dependency', scope], ['stats', scope], ['stiff differential equations', scope],
     ['compute', scope.where(registered: true)], ['dependency', scope.where(PackageSearch::STDLIB)]].map do |query, packages|
      projected = method(:build_sql).call(query, packages)
      EvidencePassage.define_singleton_method(:release_scope, old_release_scope)
      previous = method(:build_sql).call(query, packages)
      EvidencePassage.define_singleton_method(:release_scope, original)
      rows = [previous, projected].map { |sql| connection.select_values("SELECT id FROM (#{sql}) AS ordered") }
      raise "Changed results for #{query}" unless rows.first == rows.last
      timings = [previous, projected].cycle.take(6).map do |sql|
        plan = JSON.parse(connection.select_value("EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) #{sql}")).first
        { planning_ms: plan["Planning Time"], execution_ms: plan["Execution Time"],
          hash_nodes: hash_costs(plan["Plan"]) }
      end
      {query: query, scope: packages.to_sql, ids: rows.first, old_ms: timings.values_at(0, 2, 4), projected_ms: timings.values_at(1, 3, 5)}
    end
    { coordinates: counts, trials: trials }
  end
end
raise 'Catalog changed' unless JSON.parse(receipt_path.read).fetch('catalog_sha256') == pin
puts JSON.pretty_generate({catalog: pin, **results})
