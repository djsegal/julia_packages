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
), indexed AS MATERIALIZED (
  SELECT p.id, p.kind, p.package_uuid, p.tree, p.locator, r.latest = r.version AS current, r.stdlib
  FROM evidence_passages p JOIN releases r
    ON p.package_uuid=r.uuid AND p.tree=r.tree AND p.locator->>'registry'=r.registry AND p.locator->>'version'=r.version
)
SELECT json_build_object(
 'stored_passages',(SELECT count(*) FROM evidence_passages),
 'relation_bytes',pg_total_relation_size('evidence_passages'),
 'registered_non_yanked_passages',(SELECT count(*) FROM indexed),
 'current_passages',(SELECT count(*) FROM indexed WHERE current),
 'historical_non_yanked_passages',(SELECT count(*) FROM indexed WHERE NOT current),
 'current_uuids',(SELECT count(DISTINCT package_uuid) FROM indexed WHERE current),
 'current_ordinary_uuids',(SELECT count(DISTINCT package_uuid) FROM indexed WHERE current AND NOT stdlib AND right(locator->>'name',4)<>'_jll'),
 'current_ordinary_registry_uuids',(SELECT count(DISTINCT uuid) FROM releases WHERE latest=version AND NOT stdlib AND right(name,4)<>'_jll'),
 'current_exact_release_coordinates',(SELECT count(*) FROM (SELECT DISTINCT package_uuid,locator->>'registry', locator->>'version',tree FROM indexed WHERE current) release_coordinates),
 'current_pinned_github_passages',(SELECT count(*) FROM indexed WHERE current AND locator->>'commit' ~ '^[0-9a-f]{40}$' AND locator->>'source' LIKE 'https://github.com/%/blob/%'),
 'current_kinds',(SELECT json_object_agg(kind,n) FROM (SELECT kind,count(*) n FROM indexed WHERE current GROUP BY kind) kinds)
);
