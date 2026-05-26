require 'set'

root = Pathname.new(ENV.fetch('JULIAPACKAGES_DATA'))
revision = JSON.parse(root.join('maintenance/catalog-refresh.json').read)['catalog_sha256']
manifest = JSON.parse(root.join('snapshots', revision, 'manifest.json').read)
generation = manifest.fetch('registry_generation')
queue = root.join('registry-current', generation, 'dependencies.tsv')
versions = %w[1.0.0 1.6.7 1.10.11 1.12.6 1.13.5]
expected = versions.to_h { |version| [version, Set.new] }
coordinates = Set.new
identities = Package.where.not(uuid: nil).pluck(:uuid).to_set
Package.where.not(uuid: nil).select(:id, :uuid, :catalog_metadata).find_each do |package|
  latest = package.catalog_metadata['latest_version']
  next unless latest

  Array(package.catalog_metadata['registrations']).each do |registration|
    release = registration.fetch('versions').fetch(latest, {})
    tree = release['git-tree-sha1']
    next unless tree && release['yanked'].to_s != 'true'

    coordinate = [package.uuid, registration.dig('registry', 'uuid'), latest, tree]
    coordinates << coordinate
    versions.each do |version|
      expected.fetch(version) << coordinate if RegistryRelease.julia_compatibility(registration, latest, version)[:status] == 'declared_match'
    end
  end
end
fields = %i[package_uuid registry version tree]
actual = CurrentEvidenceRelease.pluck(*fields).to_set
raise 'Current evidence coordinates differ' unless actual == coordinates
matching = versions.to_h do |version|
  projected = CurrentEvidenceRelease.declared_compatible(version).pluck(*fields).to_set
  raise "Julia version projection differs for #{version}" unless projected == expected.fetch(version)

  [version, projected.size]
end
expected_edges = queue.each_line.filter_map do |line|
  source, target = line.chomp.split("\t", 2)
  [source, target] if source != target && identities.include?(source) && identities.include?(target)
end.to_set
from = 'JOIN packages AS source_package ON source_package.id = dependencies.depender_id'
to = 'JOIN packages AS target_package ON target_package.id = dependencies.dependee_id'
edges = Dependency.where(shallow: true).joins(from, to)
  .pluck('source_package.uuid', 'target_package.uuid', :catalog)
all_edges = edges.map { |source, target, _| [source, target] }.to_set
imported_edges = edges.filter_map { |source, target, catalog| [source, target] if catalog }.to_set
raise 'Registry dependency projection differs' unless expected_edges.subset?(all_edges) && imported_edges.subset?(expected_edges)
namespace_count = User.where(packages_count: 2..Float::INFINITY).count
unattributed = User.find_by!(slug: 'unknown').packages.where.not(uuid: nil).count
raise 'Catalog changed' unless revision == JSON.parse(root.join('maintenance/catalog-refresh.json').read)['catalog_sha256']
puts JSON.pretty_generate(catalog: revision, registry_generation: generation, exact_coordinates: coordinates.size,
                          declared_matches: matching, expected_edges: expected_edges.size, imported_edges: imported_edges.size,
                          eligible_namespaces: namespace_count, unattributed_packages: unattributed)
