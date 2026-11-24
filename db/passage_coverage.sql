WITH registrations AS MATERIALIZED (
  SELECT uuid, name, catalog_metadata->>'latest_version' AS latest,
         registration->'registry'->>'uuid' AS registry, registration->'versions' AS versions,
         catalog_metadata->'stdlib' IS NOT NULL AS stdlib
  FROM packages
  CROSS JOIN LATERAL jsonb_array_elements(catalog_metadata->'registrations') AS registration
  WHERE uuid IS NOT NULL AND NOT fixture_excluded AND canonical_package_id IS NULL
), stored AS MATERIALIZED (
  SELECT package_uuid, tree, locator->>'registry' AS registry, locator->>'version' AS version, kind,
         right(locator->>'name',4)<>'_jll' AS ordinary, count(*) AS passages,
         count(*) FILTER (WHERE locator->>'commit' ~ '^[0-9a-f]{40}$'
                          AND locator->>'source' LIKE 'https://github.com/%/blob/%') AS pinned
  FROM evidence_passages
  GROUP BY 1, 2, 3, 4, 5, 6
), indexed AS MATERIALIZED (
  SELECT p.*, r.latest = p.version AS current, r.stdlib
  FROM stored p JOIN registrations r ON p.package_uuid=r.uuid AND p.registry=r.registry
  WHERE (r.versions->p.version->>'git-tree-sha1')=p.tree
    AND (r.versions->p.version->>'yanked') IS DISTINCT FROM 'true'
)
SELECT json_build_object(
 'stored_passages',(SELECT COALESCE(sum(passages),0) FROM stored),
 'relation_bytes',pg_total_relation_size('evidence_passages'),
 'registered_non_yanked_passages',(SELECT COALESCE(sum(passages),0) FROM indexed),
 'current_passages',(SELECT COALESCE(sum(passages),0) FROM indexed WHERE current),
 'historical_non_yanked_passages',(SELECT COALESCE(sum(passages),0) FROM indexed WHERE NOT current),
 'current_uuids',(SELECT count(DISTINCT package_uuid) FROM indexed WHERE current),
 'current_ordinary_uuids',(SELECT count(DISTINCT package_uuid) FROM indexed WHERE current AND NOT stdlib AND ordinary),
 'current_ordinary_registry_uuids',(
   SELECT count(DISTINCT uuid) FROM registrations
   WHERE NOT stdlib AND right(name,4)<>'_jll'
     AND versions->latest->>'git-tree-sha1' IS NOT NULL
     AND (versions->latest->>'yanked') IS DISTINCT FROM 'true'
 ),
 'current_exact_release_coordinates',(SELECT count(*) FROM (SELECT DISTINCT package_uuid,registry,version,tree FROM indexed WHERE current) release_coordinates),
 'current_pinned_github_passages',(SELECT COALESCE(sum(pinned),0) FROM indexed WHERE current),
 'current_kinds',(SELECT json_object_agg(kind,n) FROM (SELECT kind,sum(passages) n FROM indexed WHERE current GROUP BY kind) kinds)
);
