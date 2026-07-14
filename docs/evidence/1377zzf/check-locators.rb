# Read the current attributable ordinary release scope used by symbol search.
db = Package.connection
conflict = Package.release_identity_conflict_sql("p", "c.registry", "c.version", "c.tree")
counts = db.select_one(<<~SQL)
  WITH eligible AS MATERIALIZED (
    SELECT c.package_uuid, c.registry, c.version, c.tree FROM current_evidence_releases c
    JOIN packages p ON p.id = c.package_id
    WHERE NOT p.fixture_excluded AND p.canonical_package_id IS NULL
      AND p.catalog_metadata->'stdlib' IS NULL AND right(p.name,4) <> '_jll' AND (#{conflict}) IS NOT TRUE
  ), locators AS (
    SELECT c.package_uuid,
      e.locator->>'commit' ~ '^[0-9a-f]{40}$' AND (
        e.locator->>'source' ~ ('^https://github[.]com/[^/]+/[^/]+/blob/' || (e.locator->>'commit') || '/')
        OR (e.locator->>'source_scope' = 'exact_release_locator'
        AND e.locator->>'source' ~ ('^https://gitlab[.]com/.+/-/blob/' || (e.locator->>'commit') || '/'))
      ) AS file,
      e.locator->>'source_scope' = 'verified_public_archive' AND e.locator->>'source' IN (
        'https://storage.julialang.net/package/' || c.package_uuid || '/' || c.tree,
        'https://storage.julialang.net/package/' || c.package_uuid || '/' || c.tree || '.tar.zst'
      ) AS archive,
      e.locator->>'source_scope' = 'verified_software_heritage_directory' AND e.locator->>'source' =
        'https://archive.softwareheritage.org/api/1/directory/' || c.tree || '/' AS heritage
    FROM eligible c JOIN evidence_passages e ON e.package_uuid = c.package_uuid
     AND ARRAY[c.registry, c.version, c.tree] = ARRAY[e.locator->>'registry', e.locator->>'version', e.tree]
  )
  SELECT (SELECT count(DISTINCT package_uuid) FROM eligible) AS ordinary_eligible,
         count(DISTINCT package_uuid) AS any_passage,
         count(DISTINCT package_uuid) FILTER (WHERE file) AS file,
         count(DISTINCT package_uuid) FILTER (WHERE archive) AS archive,
         count(DISTINCT package_uuid) FILTER (WHERE heritage) AS heritage,
         count(DISTINCT package_uuid) FILTER (WHERE file OR archive) AS file_or_archive,
         count(DISTINCT package_uuid) FILTER (WHERE file OR archive OR heritage) AS any_public_locator
  FROM locators
SQL
catalog = Package.where.not(uuid: nil)
counts["displayed_description"] = catalog.where("NULLIF(btrim(description), '') IS NOT NULL").count
counts["catalog_uuids"] = catalog.count
puts JSON.generate(counts)
