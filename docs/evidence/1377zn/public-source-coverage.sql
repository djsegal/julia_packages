WITH eligible AS MATERIALIZED (
  SELECT r.package_uuid, r.registry, r.version, r.tree, p.name,
    COALESCE(ARRAY[r.registry, r.version, r.tree] = ARRAY[
      p.catalog_metadata #>> '{readme_source_conflict,release_project_conflict,registry}',
      p.catalog_metadata #>> '{readme_source_conflict,release_project_conflict,release}',
      p.catalog_metadata #>> '{readme_source_conflict,release_project_conflict,tree}'
    ], false) AS conflicted
  FROM current_evidence_releases r
  JOIN packages p ON p.id = r.package_id
  WHERE NOT p.fixture_excluded AND p.canonical_package_id IS NULL
    AND NOT p.catalog_metadata ? 'stdlib' AND right(p.name,4) <> '_jll'
), proof AS MATERIALIZED (
  SELECT e.package_uuid, e.registry, e.version, e.tree, count(*) AS passages,
    count(*) FILTER (WHERE p.locator->>'commit' ~ '^[0-9a-f]{40}$'
      AND p.locator->>'source' LIKE 'https://github.com/%/blob/' || (p.locator->>'commit') || '/%') AS github,
    count(*) FILTER (WHERE p.locator->>'commit' ~ '^[0-9a-f]{40}$'
      AND p.locator->>'source_scope' = 'exact_release_locator'
      AND p.locator->>'source' LIKE 'https://gitlab.com/%/-/blob/' || (p.locator->>'commit') || '/%') AS gitlab,
    count(*) FILTER (WHERE p.locator->>'source_scope' = 'verified_public_archive'
      AND p.locator->>'source' IN ('https://storage.julialang.net/package/' || p.package_uuid || '/' || p.tree,
                                 'https://storage.julialang.net/package/' || p.package_uuid || '/' || p.tree || '.tar.zst')) AS archive
  FROM eligible e JOIN evidence_passages p
    ON p.package_uuid=e.package_uuid AND p.tree=e.tree
      AND p.locator->>'registry'=e.registry AND p.locator->>'version'=e.version
  WHERE NOT e.conflicted
  GROUP BY 1,2,3,4
), covered AS (
  SELECT e.*, COALESCE(proof.passages,0) AS passages, COALESCE(github,0) AS github,
    COALESCE(gitlab,0) AS gitlab, COALESCE(archive,0) AS archive
  FROM eligible e LEFT JOIN proof USING (package_uuid,registry,version,tree)
)
SELECT json_build_object(
  'ordinary_release_claims',count(*),
  'ordinary_owners',count(DISTINCT package_uuid),
  'owners_with_conflicted_release',count(DISTINCT package_uuid) FILTER (WHERE conflicted),
  'owners_with_attributable_passage',count(DISTINCT package_uuid) FILTER (WHERE passages > 0),
  'owners_with_public_source',count(DISTINCT package_uuid) FILTER (WHERE github+gitlab+archive > 0),
  'owners_with_pinned_forge_file',count(DISTINCT package_uuid) FILTER (WHERE github+gitlab > 0),
  'passages',sum(passages),
  'github_passages',sum(github),
  'gitlab_passages',sum(gitlab),
  'verified_public_archive_passages',sum(archive),
  'registry_release_claims',(SELECT json_object_agg(registry,json_build_object(
      'selected',selected,'with_passages',indexed,'with_public_source',public_source))
    FROM (SELECT registry,count(*) AS selected,count(*) FILTER (WHERE passages > 0) AS indexed,
          count(*) FILTER (WHERE github+gitlab+archive > 0) AS public_source
          FROM covered GROUP BY registry) registries)
)
FROM covered;
