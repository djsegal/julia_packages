class LegacyPackageAliases
  def self.apply(path, slugs: [])
    return if slugs.empty? && !File.file?(path)

    claims = File.foreach(path).lazy.map { |line| JSON.parse(line) }
    if slugs.any?
      claims = claims.select { |claim| slugs.include?(claim.fetch("slug")) }.to_a
      missing = slugs - claims.map { |claim| claim.fetch("slug") }
      raise ArgumentError, "No reviewed legacy alias for #{missing.join(', ')}" if missing.any?
    end

    claims.each do |claim|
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

      if claim.key?("historical_registration")
        link_registered_history(legacy, canonical, claim)
      else
        merge(legacy, canonical, claim)
      end
    end
  end

  def self.repository_key(url)
    url.to_s.downcase.sub(%r{/+\z}, "").delete_suffix(".git")
  end

  def self.link_registered_history(legacy, canonical, claim)
    proof = claim.fetch("historical_registration")
    metadata = canonical.catalog_metadata
    conflict = metadata.fetch("readme_source_conflict")
    publisher = conflict.fetch("publisher_project")
    other = Package.find_by(uuid: proof.fetch("distinct_publisher_uuid"))
    publisher_repository = claim.fetch("legacy_repository")
    if (redirect = proof["publisher_redirect"])
      unless repository_key(redirect.fetch("from")) == repository_key(publisher_repository) &&
          repository_key(redirect.fetch("to")) == repository_key(claim.fetch("canonical_repository"))
        raise ArgumentError, "Historical publisher redirect changed for #{legacy.slug}"
      end

      publisher_repository = redirect.fetch("to")
    end
    registered = metadata.fetch("registrations").any? do |registration|
      registration.dig("registry", "uuid") == proof.fetch("registry") &&
        registration.dig("versions", proof.fetch("version"), "git-tree-sha1") == proof.fetch("tree")
    end
    unless canonical.registered? && canonical.name == legacy.name && registered && other&.registered? && other != canonical &&
        repository_key(other.repository_url) == repository_key(publisher_repository) &&
        conflict["status"] == "different_publisher_uuid" && publisher["uuid"] == other.uuid &&
        conflict.dig("release_identity", "project", "blob") == proof.fetch("project_blob")
      raise ArgumentError, "Historical registration changed for #{legacy.slug}"
    end

    legacy.update!(canonical_package: canonical, catalog_metadata: legacy.catalog_metadata.merge("alias_evidence" => claim))
    User.update_counters(legacy.user_id, packages_count: -1)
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
