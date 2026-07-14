BEGIN READ ONLY;
SET LOCAL statement_timeout = '30s';
WITH ordinary AS (
  SELECT p.uuid, r->'registry'->>'uuid' AS registry, p.catalog_metadata->>'latest_version' AS version,
         v->>'git-tree-sha1' AS tree
  FROM packages p
  CROSS JOIN LATERAL jsonb_array_elements(p.catalog_metadata->'registrations') r
  CROSS JOIN LATERAL (SELECT r->'versions'->(p.catalog_metadata->>'latest_version') AS v) releases
  WHERE p.registered AND NOT p.fixture_excluded AND p.canonical_package_id IS NULL
    AND p.catalog_metadata->'stdlib' IS NULL AND right(p.name, 4) <> '_jll'
    AND v->>'git-tree-sha1' IS NOT NULL AND v->>'yanked' IS DISTINCT FROM 'true'
), covered AS (
  SELECT COUNT(DISTINCT uuid) AS with_public_locator
  FROM ordinary o
  JOIN evidence_passages e ON e.package_uuid=o.uuid AND e.tree=o.tree
    AND e.locator->>'registry'=o.registry AND e.locator->>'version'=o.version
  WHERE (e.locator->>'commit' ~ '^[0-9a-f]{40}$'
      AND (e.locator->>'source' LIKE 'https://github.com/%/blob/' || (e.locator->>'commit') || '/%'
        OR (e.locator->>'source_scope'='exact_release_locator'
          AND e.locator->>'source' LIKE 'https://gitlab.com/%/-/blob/' || (e.locator->>'commit') || '/%#L%')))
    OR (e.locator->>'source_scope'='verified_public_archive'
      AND e.locator->>'source' IN ('https://storage.julialang.net/package/'||e.package_uuid||'/'||e.tree,
                                  'https://storage.julialang.net/package/'||e.package_uuid||'/'||e.tree||'.tar.zst'))
    OR (e.locator->>'source_scope'='verified_software_heritage_directory'
      AND e.locator->>'source' = 'https://archive.softwareheritage.org/api/1/directory/'||e.tree||'/')
), counts AS (
  SELECT (SELECT COUNT(DISTINCT uuid) FROM ordinary) AS ordinary_registered_uuids,
         COUNT(*) FILTER (WHERE COALESCE(trim(p.description), '') IN ('', '-', '—')) AS missing_displayed_descriptions
  FROM packages p
  WHERE p.uuid IS NOT NULL AND NOT p.fixture_excluded AND p.canonical_package_id IS NULL
)
SELECT json_build_object(
  'ordinary_registered_uuids', ordinary_registered_uuids,
  'with_public_locator', with_public_locator,
  'awaiting_public_locator', ordinary_registered_uuids - with_public_locator,
  'missing_displayed_descriptions', missing_displayed_descriptions
)
FROM counts, covered;
COMMIT;
