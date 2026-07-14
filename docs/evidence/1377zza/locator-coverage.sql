BEGIN READ ONLY;
SET LOCAL statement_timeout = '35s';
WITH current_passages AS (
  SELECT p.uuid, e.locator->>'source_scope' AS scope, e.locator->>'source' AS source,
         e.locator->>'commit' AS commit
  FROM current_evidence_releases c
  JOIN packages p ON p.id = c.package_id AND p.registered AND NOT p.fixture_excluded
    AND p.canonical_package_id IS NULL AND p.catalog_metadata->'stdlib' IS NULL
    AND right(p.name, 4) <> '_jll'
  JOIN evidence_passages e ON e.package_uuid = c.package_uuid AND e.tree = c.tree
    AND e.locator->>'registry' = c.registry AND e.locator->>'version' = c.version
), owners AS (
  SELECT count(DISTINCT p.uuid) AS eligible
  FROM current_evidence_releases c JOIN packages p ON p.id = c.package_id
  WHERE p.registered AND NOT p.fixture_excluded AND p.canonical_package_id IS NULL
    AND p.catalog_metadata->'stdlib' IS NULL AND right(p.name, 4) <> '_jll'
), by_owner AS (
  SELECT uuid, bool_or(
    (source LIKE 'https://github.com/%/blob/%' OR source LIKE 'https://gitlab.com/%/-/blob/%')
    AND commit ~ '^[0-9a-f]{40}$') AS commit_file,
    bool_or(scope = 'verified_public_archive' AND source LIKE 'https://storage.julialang.net/package/%') AS public_archive,
    bool_or(scope = 'verified_software_heritage_directory') AS public_directory
  FROM current_passages GROUP BY uuid
), observations AS (
  SELECT count(*) FILTER (WHERE stars IS NULL) AS unknown,
         count(*) FILTER (WHERE stars = 0) AS measured_zero, max(stars) AS maximum,
         count(*) FILTER (WHERE updated IS NULL) AS unknown_updated,
         count(*) FILTER (WHERE created IS NULL) AS unknown_created
    FROM packages
), descriptions AS (
  SELECT count(*) FILTER (WHERE nullif(btrim(description), '') IS NULL) AS missing,
         count(*) AS eligible
  FROM packages WHERE uuid IS NOT NULL AND NOT fixture_excluded AND canonical_package_id IS NULL
)
SELECT json_build_object(
    'ordinary_registered_uuids', owners.eligible,
    'with_indexed_passage', count(by_owner.uuid),
    'with_public_locator', count(by_owner.uuid) FILTER (WHERE commit_file OR public_archive),
    'with_commit_file', count(by_owner.uuid) FILTER (WHERE commit_file),
    'with_package_server_archive', count(by_owner.uuid) FILTER (WHERE public_archive),
    'with_software_heritage_directory', count(by_owner.uuid) FILTER (WHERE public_directory),
    'stars_observed', (SELECT row_to_json(observations) FROM observations),
    'descriptions', (SELECT row_to_json(descriptions) FROM descriptions))
FROM owners CROSS JOIN by_owner GROUP BY owners.eligible;
COMMIT;
