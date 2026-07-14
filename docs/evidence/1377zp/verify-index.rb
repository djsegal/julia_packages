require "json"

records = JSON.parse(File.read(ARGV.fetch(0)))
rows = records.map do |entry|
  uuid, registry, version, tree = entry.values_at("uuid", "registry", "version", "tree")
  stored = EvidencePassage.where(package_uuid: uuid, tree: tree)
    .where("locator->>'registry' = ? AND locator->>'version' = ?", registry, version)
  visible = stored.attributable.count
  raise "Attributable conflicting passages for #{uuid}" unless visible.zero?

  prior = entry["indexed_passages"]
  count = stored.count
  raise "Lost stored passages for #{uuid}" if prior && count < prior

  near = EvidencePassage.attributable.where(package_uuid: uuid).where.not(id: stored.select(:id)).limit(1).pick(:id)
  { uuid: uuid, registry: registry, version: version, tree: tree, stored: count,
    sample: stored.order(:id).pick(:id), near_match: near }
end
puts JSON.generate(rows)
