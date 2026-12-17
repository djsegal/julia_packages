WITH owners AS MATERIALIZED (
  SELECT DISTINCT package_uuid FROM current_evidence_releases
  WHERE $1::uuid IS NULL OR package_uuid > $1::uuid
  ORDER BY package_uuid LIMIT $2::integer
), current_releases AS MATERIALIZED (
  SELECT r.package_uuid, r.registry, r.tree, r.version,
         (p.catalog_metadata->'release_identity_conflicts' @> jsonb_build_array(jsonb_build_object(
            'registry',r.registry,'version',r.version,'tree',r.tree))) IS TRUE
         OR (p.catalog_metadata #> '{readme_source_conflict,release_project_conflict}' @> jsonb_build_object(
            'registry',r.registry,'release',r.version,'tree',r.tree)) IS TRUE AS disputed
  FROM owners o JOIN current_evidence_releases r USING (package_uuid)
  JOIN packages p ON p.id=r.package_id
  WHERE p.uuid IS NOT NULL AND NOT p.fixture_excluded AND p.canonical_package_id IS NULL
    AND p.catalog_metadata->'stdlib' IS NULL AND right(p.name,4) <> '_jll'
), gaps AS (
  SELECT package_uuid FROM current_releases
  EXCEPT
  SELECT r.package_uuid FROM current_releases r
  CROSS JOIN LATERAL (
    SELECT 1 FROM evidence_passages e WHERE e.package_uuid=r.package_uuid AND e.tree=r.tree
      AND e.locator->>'registry'=r.registry AND e.locator->>'version'=r.version
    LIMIT 1
  ) present
  WHERE NOT r.disputed
)
SELECT json_build_object(
  'through', (SELECT package_uuid::text FROM owners ORDER BY package_uuid DESC LIMIT 1),
  'missing', COALESCE((SELECT json_agg(package_uuid ORDER BY package_uuid) FROM gaps), '[]'::json)
)
