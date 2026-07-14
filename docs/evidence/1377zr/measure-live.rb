require "json"

root = Pathname.new(ENV.fetch("JULIAPACKAGES_DATA"))
pin = root.join("catalog.sha256").read.split.first
counts = Hash.new(0)
windows = Hash.new(0)
origins = { "registered" => {}, "unregistered" => {} }
packages = Package.where.not(uuid: nil)
packages.select(:id, :uuid, :name, :registered, :repository_url, :catalog_metadata, :description).find_each(batch_size: 200) do |package|
  counts["active_packages"] += 1
  counts["missing_displayed_description"] += 1 if package.description.blank? || package.description.strip.in?(%w[- —])
  next if package.stdlib || package.unresolved_source? || package.send(:publisher_identity_differs?)

  repository = package.send(:activity_repository, package.catalog_metadata.fetch("publisher_repository", package.repository_url))
  next unless repository

  group = package.registered? ? "registered" : "unregistered"
  counts["#{group}_public_package_origins"] += 1
  next unless (activity = package.repository_activity)

  counts["#{group}_package_activity"] += 1
  origins.fetch(group)[activity.fetch("source").downcase] = true
  windows[activity.fetch("end_exclusive")] += 1
end
counts.merge!(origins.transform_values(&:size).transform_keys { |key| "#{key}_unique_activity_origins" })
ordinary = packages.where("packages.catalog_metadata->'stdlib' IS NULL AND right(packages.name, 4) <> '_jll'")
ordinary_ids = CurrentEvidenceRelease.where(package_id: ordinary.reselect(:id))
passages = EvidencePassage.release_scope(ordinary, nil)
coverage = {
  ordinary_current_owners: ordinary_ids.distinct.count(:package_uuid),
  attributable_current_owners: passages.distinct.count(:package_uuid),
  public_source_current_owners: passages.where(<<~SQL.squish).distinct.count(:package_uuid)
    (evidence_passages.locator->>'commit' ~ '^[0-9a-f]{40}$'
      AND evidence_passages.locator->>'source' LIKE 'https://github.com/%/blob/' || (evidence_passages.locator->>'commit') || '/%')
    OR (evidence_passages.locator->>'source_scope' = 'verified_public_archive' AND
        evidence_passages.locator->>'source' IN ('https://storage.julialang.net/package/' || evidence_passages.package_uuid || '/' || evidence_passages.tree,
          'https://storage.julialang.net/package/' || evidence_passages.package_uuid || '/' || evidence_passages.tree || '.tar.zst'))
    OR (evidence_passages.locator->>'source_scope' = 'verified_software_heritage_directory' AND
        evidence_passages.locator->>'source' = 'https://archive.softwareheritage.org/api/1/directory/' || evidence_passages.tree || '/')
    OR (evidence_passages.locator->>'source_scope' = 'exact_release_locator'
        AND evidence_passages.locator->>'commit' ~ '^[0-9a-f]{40}$'
        AND evidence_passages.locator->>'source' LIKE 'https://gitlab.com/%/-/blob/' || (evidence_passages.locator->>'commit') || '/%')
  SQL
}
raise "Catalog changed during measurement" unless root.join("catalog.sha256").read.split.first == pin
puts JSON.pretty_generate(catalog: pin, observed_at: Time.now.utc.iso8601, counts: counts, activity_windows: windows, coverage: coverage)
