BEGIN READ ONLY;
SELECT json_build_array(p.package_uuid, p.tree, p.locator->>'registry', p.locator->>'version',
       p.locator->>'name', p.locator->>'path', p.locator->>'blob',
       p.locator->'first_line', p.locator->'last_line', p.excerpt)
FROM evidence_passages p
WHERE p.kind IN ('paragraph','example')
  AND p.locator->>'path' ~* '\.(md|rst)$'
  AND p.locator->>'source_scope' = 'exact_local_archive'
  AND length(p.excerpt) BETWEEN 36 AND 3000
  AND coalesce(p.locator->>'evidence_role','') <> 'reviewed_task_evidence'
  AND EXISTS (
      SELECT 1 FROM current_evidence_releases r
      WHERE (r.package_uuid, r.tree, r.registry, r.version)
          = (p.package_uuid, p.tree, p.locator->>'registry', p.locator->>'version'))
ORDER BY p.id;
COMMIT;
