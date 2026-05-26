COPY (
  SELECT p.uuid, CASE WHEN p.catalog_metadata ? 'stdlib' THEN 'stdlib'
                      WHEN p.catalog_metadata #>> '{source_authority,status}' = 'unresolved' THEN 'unresolved'
                      WHEN p.registered THEN 'registered' ELSE 'verified_unregistered' END AS scope,
         p.catalog_metadata #>> '{readme,oid}' AS oid,
         p.catalog_metadata #>> '{readme,source}' AS source,
         r.id IS NOT NULL AS exact_cache, COALESCE(NOT r.is_empty, false) AS nonempty,
         COALESCE(p.catalog_metadata #>> '{label_review,readme_conflict,revision}' = r.revision, false) AS conflict,
         COALESCE(p.search <> concat_ws(' ', p.name, p.description), false) AS lexical,
         md5(p.search) AS search_digest
  FROM packages p LEFT JOIN LATERAL (
     SELECT id, revision, is_empty FROM readmes
     WHERE package_id = p.id AND revision = p.catalog_metadata #>> '{readme,oid}'
       AND source_url = p.catalog_metadata #>> '{readme,source}'
     ORDER BY id DESC LIMIT 1
  ) r ON true
  WHERE p.uuid IS NOT NULL AND NOT p.fixture_excluded AND p.canonical_package_id IS NULL
  ORDER BY p.uuid
) TO STDOUT WITH (FORMAT CSV, HEADER);
