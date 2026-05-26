class CurrentEvidenceRelease < ApplicationRecord
  def self.coordinates(uuid, metadata)
    version = metadata["latest_version"]
    return [] unless uuid && version

    Array(metadata["registrations"]).filter_map do |registration|
      registry = registration.dig("registry", "uuid")
      release = registration.dig("versions", version)
      tree = release&.fetch("git-tree-sha1", nil)
      if registry && tree && release["yanked"].to_s != "true"
        { package_uuid: uuid, registry: registry, version: version, tree: tree,
          julia_bounds: RegistryRelease.julia_bounds(registration, version) }
      end
    end.uniq
  end

  scope :declared_compatible, ->(runtime) do
    where(<<~SQL.squish, runtime: RegistryRelease.runtime_key(runtime))
      EXISTS (SELECT 1 FROM jsonb_array_elements(julia_bounds) AS bounds
              WHERE :runtime BETWEEN CAST(bounds->>0 AS numeric) AND CAST(bounds->>1 AS numeric))
    SQL
  end
end
