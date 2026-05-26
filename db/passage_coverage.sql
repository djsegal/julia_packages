WITH package_scope AS MATERIALIZED (
  SELECT uuid, name, catalog_metadata
  FROM packages
  WHERE uuid IS NOT NULL AND NOT fixture_excluded AND canonical_package_id IS NULL
), releases AS MATERIALIZED (
  SELECT uuid, name, catalog_metadata->>'latest_version' AS latest,
         registration->'registry'->>'uuid' AS registry, version.key AS version,
         version.value->>'git-tree-sha1' AS tree,
         catalog_metadata->'stdlib' IS NOT NULL AS stdlib
  FROM package_scope
  CROSS JOIN LATERAL jsonb_array_elements(catalog_metadata->'registrations') AS registration
  CROSS JOIN LATERAL jsonb_each(registration->'versions') AS version
  WHERE version.value->>'git-tree-sha1' IS NOT NULL AND version.value->>'yanked' IS DISTINCT FROM 'true'
), stored AS MATERIALIZED (
  SELECT package_uuid, tree, locator->>'registry' AS registry, locator->>'version' AS version, kind,
         right(locator->>'name',4)<>'_jll' AS ordinary, count(*) AS passages,
         count(*) FILTER (WHERE locator->>'commit' ~ '^[0-9a-f]{40}$'
                          AND locator->>'source' LIKE 'https://github.com/%/blob/%') AS pinned
  FROM evidence_passages
  GROUP BY 1, 2, 3, 4, 5, 6
), indexed AS MATERIALIZED (
  SELECT p.*, r.latest = r.version AS current, r.stdlib
  FROM stored p JOIN releases r
    ON p.package_uuid=r.uuid AND p.tree=r.tree AND p.registry=r.registry AND p.version=r.version
)
SELECT json_build_object(
 'stored_passages',(SELECT COALESCE(sum(passages),0) FROM stored),
 'relation_bytes',pg_total_relation_size('evidence_passages'),
 'registered_non_yanked_passages',(SELECT COALESCE(sum(passages),0) FROM indexed),
 'current_passages',(SELECT COALESCE(sum(passages),0) FROM indexed WHERE current),
 'historical_non_yanked_passages',(SELECT COALESCE(sum(passages),0) FROM indexed WHERE NOT current),
 'current_uuids',(SELECT count(DISTINCT package_uuid) FROM indexed WHERE current),
 'current_ordinary_uuids',(SELECT count(DISTINCT package_uuid) FROM indexed WHERE current AND NOT stdlib AND ordinary),
 'current_ordinary_registry_uuids',(SELECT count(DISTINCT uuid) FROM releases WHERE latest=version AND NOT stdlib AND right(name,4)<>'_jll'),
 'current_exact_release_coordinates',(SELECT count(*) FROM (SELECT DISTINCT package_uuid,registry,version,tree FROM indexed WHERE current) release_coordinates),
 'current_pinned_github_passages',(SELECT COALESCE(sum(pinned),0) FROM indexed WHERE current),
 'current_kinds',(SELECT json_object_agg(kind,n) FROM (SELECT kind,sum(passages) n FROM indexed WHERE current GROUP BY kind) kinds)
);
