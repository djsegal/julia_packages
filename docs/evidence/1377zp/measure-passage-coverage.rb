# Measure only current ordinary releases and apply the same guard as evidence search.
conflict = Package.release_identity_conflict_sql("p", "r.registry", "r.version", "r.tree")
sql = <<~SQL
  WITH ordinary AS MATERIALIZED (
    SELECT r.package_uuid, r.registry, r.version, r.tree, coalesce(#{conflict}, false) AS conflicted
    FROM current_evidence_releases r JOIN packages p ON p.id = r.package_id
    WHERE NOT p.fixture_excluded AND p.catalog_metadata->'stdlib' IS NULL AND right(p.name, 4) <> '_jll'
  ), indexed AS MATERIALIZED (
    SELECT r.package_uuid, r.registry, r.version, r.tree, r.conflicted,
      (e.locator->>'commit' ~ '^[0-9a-f]{40}$' AND (
        e.locator->>'source' LIKE 'https://github.com/%/blob/' || (e.locator->>'commit') || '/%'
        OR (e.locator->>'source_scope' = 'exact_release_locator' AND
            e.locator->>'source' LIKE 'https://gitlab.com/%/-/blob/' || (e.locator->>'commit') || '/%')
      )) AS pinned_forge_file,
      (e.locator->>'source_scope' = 'verified_public_archive' AND
       e.locator->>'source' IN ('https://storage.julialang.net/package/' || r.package_uuid || '/' || r.tree,
                               'https://storage.julialang.net/package/' || r.package_uuid || '/' || r.tree || '.tar.zst')) AS public_archive
    FROM ordinary r JOIN evidence_passages e ON e.package_uuid = r.package_uuid AND e.tree = r.tree
      AND e.locator->>'registry' = r.registry AND e.locator->>'version' = r.version
  )
  SELECT jsonb_build_object(
    'ordinary_owners', (SELECT count(DISTINCT package_uuid) FROM ordinary),
    'ordinary_release_claims', (SELECT count(*) FROM ordinary),
    'owners_with_stored_passages', count(DISTINCT package_uuid),
    'owners_with_attributable_passages', count(DISTINCT package_uuid) FILTER (WHERE NOT conflicted),
    'owners_with_public_source', count(DISTINCT package_uuid) FILTER (WHERE NOT conflicted AND (pinned_forge_file OR public_archive)),
    'owners_with_pinned_forge_file', count(DISTINCT package_uuid) FILTER (WHERE NOT conflicted AND pinned_forge_file),
    'stored_conflicting_passages', count(*) FILTER (WHERE conflicted),
    'attributable_passages', count(*) FILTER (WHERE NOT conflicted),
    'public_archive_passages', count(*) FILTER (WHERE NOT conflicted AND public_archive)
  ) FROM indexed
SQL
puts EvidencePassage.connection.select_value(sql)
