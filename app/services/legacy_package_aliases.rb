class LegacyPackageAliases
  def self.apply(path)
    return unless File.file?(path)

    File.foreach(path) do |line|
      claim = JSON.parse(line)
      legacy = Package.unscoped.find_by(slug: claim.fetch("slug"))
      canonical = Package.find_by(uuid: claim.fetch("uuid"))
      next unless legacy && canonical
      next if legacy == canonical || legacy.canonical_package_id == canonical.id

      repository = legacy.repository_url.presence || legacy.github_url
      verified_repositories = [canonical.repository_url, canonical.catalog_metadata.dig("registry_origin", "repository"),
                               *canonical.catalog_metadata.fetch("registrations", []).pluck("repository"),
                               *canonical.catalog_metadata.fetch("discovery_copies", []).pluck("repository")]
      unless legacy.uuid.nil? && legacy.canonical_package_id.nil? &&
          legacy.name == claim.fetch("legacy_name") &&
          repository_key(repository) == repository_key(claim.fetch("legacy_repository")) &&
          verified_repositories.compact.any? { |url| repository_key(url) == repository_key(claim.fetch("canonical_repository")) }
        raise ArgumentError, "Legacy identity changed for #{legacy.slug}"
      end

      merge(legacy, canonical, claim)
    end
  end

  def self.repository_key(url)
    url.to_s.downcase.sub(%r{/+\z}, "").delete_suffix(".git")
  end

  def self.merge(legacy, canonical, claim)
    edges = legacy.depender_dependencies.or(legacy.dependee_dependencies).to_a
    labels = legacy.labels.to_a
    metadata = legacy.catalog_metadata.merge(
      "alias_evidence" => claim, "historical_dependencies" => edges.map(&:attributes),
      "historical_labels" => labels.map(&:attributes)
    )
    unless canonical.stdlib
      %i[description website stars created updated].each do |field|
        canonical[field] = legacy[field] if canonical[field].nil?
      end
      canonical.save!
      if legacy.readme && !canonical.readme
        Readme.create!(legacy.readme.attributes.except("id", "package_id").merge(package: canonical))
      end
      labels.each do |label|
        if canonical.labels.exists?(category_id: label.category_id)
          label.destroy!
        else
          label.update!(package: canonical)
        end
      end
    end
    edges.each do |edge|
      from = edge.depender_id == legacy.id ? canonical.id : edge.depender_id
      to = edge.dependee_id == legacy.id ? canonical.id : edge.dependee_id
      pair = { depender_id: from, dependee_id: to }
      existing = Dependency.where(pair.merge(catalog: edge.catalog))
      existing = existing.where(shallow: edge.shallow) unless edge.catalog?
      if from == to || existing.exists?
        edge.destroy!
      else
        edge.update!(pair)
      end
    end
    legacy.update!(canonical_package: canonical, catalog_metadata: metadata)
    User.update_counters(legacy.user_id, packages_count: -1)
  end
end
