module LegacyRegistry
  DATA = JSON.parse(Rails.root.join("db/legacy_registry.json").read).freeze
  SNAPSHOT = DATA.fetch("registry")
  RECORDS = DATA.fetch("records").group_by { |record| record.fetch("name").downcase }.freeze

  def self.lookup(value)
    RECORDS.fetch(value.to_s.strip.downcase.delete_suffix(".jl"), [])
  end

  def self.browse(value)
    prefix = value.to_s.strip.downcase.delete_suffix(".jl")
    exact = RECORDS.fetch(prefix, [])
    exact + RECORDS.filter_map { |name, entries| entries if name != prefix && name.start_with?(prefix) }.flatten
  end

  def self.same_origin?(first, second)
    normalize = ->(url) { url.to_s.downcase.delete_suffix("/").delete_suffix(".git") }
    normalize.call(first) == normalize.call(second)
  end

  def self.native_record?(entry, package)
    return false unless package && package.uuid.nil? && !package.canonical_package_id

    origin = package.repository_url.presence || package.github_url
    entry["native_slug"] == package.slug && same_origin?(entry.fetch("native_repository"), origin)
  end
end
