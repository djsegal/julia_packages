# Count exact current ordinary-release locators after the release identity check.
connection = ActiveRecord::Base.connection
current = Package.release_identity_conflict_sql("p", "r.registry", "r.version", "r.tree")
sql = <<~SQL
  WITH releases AS MATERIALIZED (
    SELECT r.package_uuid, r.registry, r.version, r.tree
    FROM current_evidence_releases r
    JOIN packages p ON p.id = r.package_id
    WHERE p.registered AND NOT p.fixture_excluded AND p.canonical_package_id IS NULL
      AND p.catalog_metadata->'stdlib' IS NULL AND right(p.name, 4) <> '_jll'
      AND (#{current}) IS NOT TRUE
  ), locators AS MATERIALIZED (
    SELECT package_uuid, tree::text AS tree, locator->>'registry' AS registry, locator->>'version' AS version,
      bool_or(
        locator->>'commit' ~ '^[0-9a-f]{40}$' AND (
          (locator->>'source') LIKE ('https://github.com/%/blob/' || (locator->>'commit') || '/%')
          OR (locator->>'source') LIKE ('https://gitlab.com/%/-/blob/' || (locator->>'commit') || '/%')
        )
      ) AS file,
      bool_or(locator->>'source_scope' = 'verified_public_archive' AND
        (locator->>'source') IN (
          'https://storage.julialang.net/package/' || package_uuid || '/' || tree,
          'https://storage.julialang.net/package/' || package_uuid || '/' || tree || '.tar.zst'
        )
      ) AS archive,
      bool_or(locator->>'source_scope' = 'verified_software_heritage_directory' AND
        (locator->>'source') = 'https://archive.softwareheritage.org/api/1/directory/' || tree || '/'
      ) AS heritage
    FROM evidence_passages
    GROUP BY 1, 2, 3, 4
  ), per_package AS (
    SELECT r.package_uuid, bool_or(l.file) AS file, bool_or(l.archive) AS archive, bool_or(l.heritage) AS heritage
    FROM releases r JOIN locators l USING (package_uuid, registry, version, tree)
    GROUP BY 1
  )
  SELECT (SELECT count(DISTINCT package_uuid) FROM releases) AS ordinary_eligible, count(*) AS any_passage, count(*) FILTER (WHERE file) AS file,
    count(*) FILTER (WHERE archive) AS archive, count(*) FILTER (WHERE heritage) AS heritage,
    count(*) FILTER (WHERE file OR archive) AS file_or_archive,
    count(*) FILTER (WHERE file OR archive OR heritage) AS any_public_locator
  FROM per_package
SQL
result = connection.select_one(sql)
packages = Package.where.not(uuid: nil)
published = packages.where("description IS NOT NULL AND btrim(description) <> ''").count
puts result.merge("displayed_description" => published, "catalog_uuids" => packages.count).to_json
