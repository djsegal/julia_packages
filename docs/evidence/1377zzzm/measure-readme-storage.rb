# Count the exact stored passages and tuple bytes for each imported publisher file.
rows = ARGV.flat_map { |path| File.readlines(path).map { |line| JSON.parse(line) } }
groups = rows.group_by { |row| [row.fetch("uuid"), row.fetch("readme_blob")] }
results = groups.map do |(uuid, blob), spans|
  reads = EvidencePassage.publisher_readmes(Package.where(uuid: uuid)).where(package_uuid: uuid)
    .where("locator->>'readme_blob' = ?", blob)
  current_count, current_bytes = reads.pick(Arel.sql("count(*)"), Arel.sql("sum(pg_column_size(evidence_passages))"))
  locators = spans.map { |row| row.fetch("source") }.uniq
  added = reads.where("locator->>'source' IN (?)", locators)
  count, bytes = added.pick(Arel.sql("count(*)"), Arel.sql("sum(pg_column_size(evidence_passages))"))
  raise "Expected every exact imported span for #{uuid}" unless count == spans.size
  {uuid: uuid, blob: blob, imported_spans: count, imported_tuple_bytes: bytes,
   current_file_spans: current_count, current_file_tuple_bytes: current_bytes}
end
puts JSON.pretty_generate(results)
