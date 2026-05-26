require "json"

checkpoint = Rails.root.join("../JuliaPackages.jl/docs/evidence/1377zo")
claims = File.foreach(checkpoint.join("release-purpose.jsonl")).map { |line| JSON.parse(line) }.index_by { |row| row.fetch("uuid") }
reviews = File.foreach(checkpoint.parent.join("1377zn/readme-source-reviews.jsonl"))
  .map { |line| JSON.parse(line) }
owners = reviews.pluck("uuid")

result = Package.transaction do
  Package.connection.execute("SET TRANSACTION READ ONLY")
  descriptions = Package.where(uuid: claims.keys).pluck(:uuid, :description, :search).map do |uuid, description, search|
    expected = claims.fetch(uuid).fetch("summary")
    raise "Missing reviewed description or search text for #{uuid}" unless description == expected && search.include?(expected)

    uuid
  end
  raise "Missing editorial rows" unless descriptions.sort == claims.keys.sort

  checked_readmes = Package.where(uuid: owners).joins(:readme)
    .where("NOT readmes.is_empty AND readmes.revision = packages.catalog_metadata #>> '{readme,oid}'")
    .where("readmes.source_url = packages.catalog_metadata #>> '{readme,source}'")
    .where("packages.search <> concat_ws(' ', packages.name, packages.description)").count
  raise "Attribution and lexical coverage disagree" unless checked_readmes == 123

  withheld = reviews.filter_map do |review|
    next unless (conflict = review["release_project_conflict"])

    registry, version, tree = conflict.values_at("registry", "release", "tree")
    uuid = review.fetch("uuid")
    rows = EvidencePassage.where(package_uuid: uuid, tree: tree)
      .where("locator->>'registry' = ? AND locator->>'version' = ?", registry, version)
    raise "Missing stored passages for #{uuid}" unless (sample = rows.order(:id).pick(:id))
    raise "Exposed conflicting passages for #{uuid}" if rows.attributable.exists?

    { uuid: uuid, registry: registry, version: version, tree: tree, sample: sample, stored: rows.count }
  end
  raise "Mismatch in Project conflict count" unless withheld.length == 23

  { descriptions_in_sql_search: descriptions.length, checked_conflict_readmes_in_sql_search: checked_readmes,
    embedded_project_conflicts: withheld }
end
puts JSON.pretty_generate(result)
