class ReleaseDependents
  PAGE_SIZE = 20
  # Kept in sync with IndexReleaseDependencyUuids.
  DEPENDENCY_UUIDS = <<~SQL.squish.freeze
    (jsonb_path_query_array(catalog_metadata, '$.registrations[*].dependencies.*.*') ||
     jsonb_path_query_array(catalog_metadata, '$.registrations[*].weak_dependencies.*.*'))
  SQL

  def initialize(package, registry, version)
    @package, @registry, @version = package, registry, version
  end

  def page(after:, symbol:, tree:)
    rows = symbol ? observed_rows(after, symbol) : declared_rows(after)
    current_page = rows.first(PAGE_SIZE)
    if current_page.any?
      packages = Package.where(uuid: current_page.pluck(:uuid)).index_by(&:uuid)
      current_page.each do |row|
        observations = packages[row.fetch(:uuid)]&.runtime_observations(row.fetch(:version),
          registry: row.fetch(:registry), tree: row.fetch(:tree))
        checks = Array(observations).select do |observation|
          observation["publisher_execution"].present? &&
            Array(observation["dependency_pins"]).any? { |pin| pin.values_at("uuid", "version", "tree") == [@package.uuid, @version, tree] }
        end
        row[:publisher_regression_tests] = checks.first(3) if checks.any?
      end
    end
    @package.catalog_metadata.fetch("downstream_assertions", []).each do |check|
      next unless check.dig("dependency", "tree") == tree && check.dig("dependency", "version") == @version
      next unless check.dig("request", "registry_uuid") == @registry
      next if symbol && symbol != "#{check.dig('dependency', 'name')}.#{check['symbol']}"

      request = check.fetch("request")
      target = current_page.find { |row| row.values_at(:uuid, :version, :tree) == request.values_at("uuid", "version", "tree") }
      (target[:selected_assertions] ||= []) << check if target
    end
    { rows: current_page,
      next_cursor: (rows[PAGE_SIZE - 1][:uuid] if rows.size > PAGE_SIZE) }
  end

  private

  def declared_rows(after)
    scope = Package.where(registered: true).where.not(uuid: @package.uuid)
      .where("#{DEPENDENCY_UUIDS} @> ?::jsonb", [@package.uuid].to_json).order(:uuid)
    rows = []
    loop do
      candidates = (after ? scope.where("uuid > ?", after) : scope).select(:uuid, :name, :catalog_metadata).limit(64).to_a
      candidates.each do |package|
        row = newest_match(package)
        rows << row if row
        return rows if rows.size > PAGE_SIZE
      end
      return rows if candidates.size < 64

      after = candidates.last.uuid
    end
  end

  def newest_match(package)
    registration = registration_for(package)
    return unless registration

    RegistryRelease.ordered_versions(registration.fetch("versions", {}).keys).each do |version|
      row = match(package, registration, version)
      return row if row
    end
    nil
  end

  def observed_rows(after, symbol)
    observations = @package.catalog_metadata.fetch("downstream_references", []).select do |entry|
      entry["registry"] == @registry && entry["uuid"] != @package.uuid &&
        (!after || entry["uuid"] > after) &&
        entry.dig("dependency", "uuid") == @package.uuid &&
        "#{entry.dig('dependency', 'name')}.#{entry['symbol']}" == symbol
    end
    packages = Package.where(registered: true, uuid: observations.pluck("uuid")).index_by(&:uuid)
    observations.group_by { |entry| entry["uuid"] }.sort.filter_map do |uuid, entries|
      package = packages[uuid]
      registration = registration_for(package) if package
      next unless registration

      by_version = entries.group_by { |entry| entry["version"] }
      RegistryRelease.ordered_versions(by_version.keys).lazy.filter_map do |version|
        row = match(package, registration, version)
        next unless row
        next if package.release_identity_conflict(@registry, version, row[:tree])

        uses = by_version.fetch(version).select do |entry|
          entry["tree"] == row[:tree] && row[:declarations].any? do |declaration|
            declaration[:name] == entry.dig("dependency", "name") &&
              declaration[:kind] == { "deps" => "direct", "weakdeps" => "weak" }[entry.dig("dependency", "scope")]
          end
        end
        next if uses.empty?

        row[:static_uses] = uses.uniq { |entry| entry.values_at("blob", "line", "symbol", "observation") }
          .sort_by { |entry| entry.values_at("path", "line") }.first(5)
        row
      end.first
    end
  end

  def registration_for(package)
    package.catalog_metadata.fetch("registrations", []).find { |entry| entry.dig("registry", "uuid") == @registry }
  end

  def match(package, registration, version)
    release = registration.dig("versions", version)
    tree = release&.fetch("git-tree-sha1", nil)
    return if !tree&.match?(/\A[a-f0-9]{40}\z/) || release["yanked"]

    declarations = RegistryRelease.dependency_matches(registration, version, @package.uuid, @version)
    return if declarations.empty?

    { uuid: package.uuid, name: package.name, registry: @registry,
      registry_archive: registration.dig("registry", "archive"), registry_sha256: registration.dig("registry", "sha256"),
      version: version, tree: tree, declarations: declarations, static_uses: [] }
  end
end
