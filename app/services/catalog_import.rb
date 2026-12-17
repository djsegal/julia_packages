require "csv"
require "digest"
require "uri"
require "zlib"

class CatalogImport
  IMPORT_BATCH_SIZE = 128
  LOCK_ID = Package::SLUG_LOCK_ID
  SNAPSHOT_KEY = "juliapackages_catalog_snapshot"
  LEGACY_ALIASES = Rails.root.join("db/legacy_package_aliases.jsonl")

  def initialize(registry_path:, legacy_path:, dependencies_path: nil, delta_path: nil, delta_sha256: nil,
                 snapshot: ENV["JULIAPACKAGES_IMPORT_SNAPSHOT"], delta_base: ENV["JULIAPACKAGES_IMPORT_BASE"])
    @registry_path = registry_path
    @dependencies_path = dependencies_path
    @delta_path = delta_path
    @delta_sha256 = delta_sha256
    @snapshot = snapshot
    @delta_base = delta_base
    @changed_uuids = if delta_path && !delta_sha256 && !snapshot
      Zlib::GzipReader.open(delta_path) do |stream|
        stream.each_line.filter_map do |line|
          row = JSON.parse(line)
          row.fetch("uuid") unless row.fetch("op") == "deleted"
        end.to_set
      end
    end
    @legacy = File.file?(legacy_path) ? CSV.read(legacy_path, headers: true).group_by { |row| key(row["github_url"]) } : {}
    @forge = Dir.glob(File.join(File.dirname(registry_path), "raw/github-registered/*.json"))
      .sort_by { |path| [File.mtime(path), path] }
      .each_with_object({}) { |path, all| all.merge!(JSON.parse(File.read(path))) }
    downloads_path = File.join(File.dirname(registry_path), "downloads.json")
    @downloads = File.file?(downloads_path) ? JSON.parse(File.read(downloads_path)) : {}
    @owners = {}
  end

  def call
    Package.transaction do
      Package.lock_slugs
      User.stabilize_slugs!
      metadata = Package.connection_pool.internal_metadata
      projected = metadata[SNAPSHOT_KEY] if metadata.table_exists?
      verified_delta = @delta_path && @delta_sha256 &&
        (!@snapshot || (@delta_base && [@delta_base, @snapshot].include?(projected)))
      @readme_locations = Readme.pluck(:package_id, :revision, :source_url).to_h { |id, oid, source| [id, [oid, source]] }
      @labeled_ids = Label.where.not(catalog_evidence: nil).distinct.pluck(:package_id).to_set
      Category.find_or_create_by!(name: "Trending")
      path = ENV["JULIAPACKAGES_FIXTURE_TOMBSTONES"]
      tombstones = path && File.file?(path) ? JSON.parse(File.read(path)) : {}
      @reviewed_deletions = Set.new
      each_catalog_record(verified_delta) do |record, existing|
        if tombstones.key?(record.fetch("uuid"))
          raise ArgumentError, "Active catalog record also marked for exclusion: #{record.fetch('uuid')}"
        end
        package = import_package(record, existing)
        if record["labels"] || record["review"] || @labeled_ids.include?(package.id)
          import_labels(record, package)
        end
      end
      apply_fixture_tombstones(tombstones)
      if @reviewed_deletions.any? && Package.where(uuid: @reviewed_deletions.to_a).exists?
        raise ArgumentError, "Catalog delta reviewed exclusion still active"
      end
      LegacyPackageAliases.apply(LEGACY_ALIASES)
      Package.reassign_slugs
      import_dependencies if @dependencies_path && File.file?(@dependencies_path)
      metadata[SNAPSHOT_KEY] = @snapshot if (@snapshot || projected) && metadata.table_exists?
    end
  end

  private

  def each_catalog_record(verified_delta)
    reader = verified_delta ? :each_verified_delta_record : :each_registry_record
    enum_for(reader).each_slice(IMPORT_BATCH_SIZE) do |records|
      packages = Package.unscoped.where(uuid: records.pluck("uuid")).preload(:labels).index_by(&:uuid)
      # A repeated UUID in a legacy stream must see the preceding write.
      records.each { |record| yield record, packages.delete(record["uuid"].to_s.downcase) }
    end
  end

  def each_registry_record
    File.foreach(@registry_path) do |line|
      record = JSON.parse(line)
      yield record unless @changed_uuids && !@changed_uuids.include?(record["uuid"])
    end
  end

  def each_verified_delta_record
    File.open(@delta_path, "rb") do |compressed|
      checksum = Digest::SHA256.new
      while (chunk = compressed.read(65_536))
        checksum.update(chunk)
      end
      raise ArgumentError, "Catalog delta checksum mismatch" unless checksum.hexdigest == @delta_sha256

      compressed.rewind
      Zlib::GzipReader.wrap(compressed) do |stream|
        seen = Set.new
        stream.each_line do |line|
          delta = JSON.parse(line)
          uuid = delta["uuid"] if delta.is_a?(Hash)
          unless uuid.is_a?(String) && PackageSearch::UUID.match?(uuid) && seen.add?(uuid.downcase)
            raise ArgumentError, "Invalid catalog delta record"
          end

          if delta["op"] == "deleted"
            @reviewed_deletions << uuid if delta["reason"] == "reviewed_fixture_exclusion"
            next
          end

          package = delta["package"]
          unless %w[added changed].include?(delta["op"]) &&
                 package.is_a?(Hash) && package["uuid"] == uuid
            raise ArgumentError, "Invalid catalog delta record"
          end
          yield package
        end
      end
    end
  end

  def apply_fixture_tombstones(tombstones)
    return if tombstones.empty?

    Package.unscoped.where(uuid: tombstones.keys, canonical_package_id: nil).find_each do |package|
      next if package.stdlib
      evidence = tombstones.fetch(package.uuid)
      valid = evidence.is_a?(Array) && evidence.any? && evidence.all? do |row|
        row.is_a?(Hash) && row.present? && row.fetch("uuid", package.uuid) == package.uuid
      end
      unless valid
        raise ArgumentError, "Invalid catalog exclusion evidence for #{package.uuid}"
      end
      history = evidence.select { |row| row.key?("registry") }
      next if package.registered && history.empty?

      active = !package.fixture_excluded?
      metadata = package.catalog_metadata.except("registrations", "build", "latest_version", "documented_example", "historical_documented_examples")
      metadata.merge!("fixture_exclusion" => evidence, "historical_registrations" => history)
      package.update!(fixture_excluded: true, registered: false, catalog_metadata: metadata)
      User.update_counters(package.user_id, packages_count: -1) if active
    end
  end

  def key(url)
    url.to_s.downcase.delete_suffix("/").delete_suffix(".git")
  end

  def http_url(value)
    uri = URI.parse(value.to_s)
    value if uri.is_a?(URI::HTTP) && uri.hostname.present? && uri.userinfo.nil?
  rescue URI::InvalidURIError
    nil
  end

  def import_package(record, package = nil)
    uuid, name = record.values_at("uuid", "name")
    stdlib = record["stdlib"]
    repository = http_url(record["repository"])
    normalized = key(repository)
    old = @legacy.fetch(normalized, []).find { |row| row["package"]&.casecmp?(name) } if record["subdir"].blank?
    readme_conflict = record["readme_source_conflict"] || record.dig("registry_source_observation", "status") == "current_project_differs"
    cached_forge = @forge[normalized.delete_prefix("https://github.com/")]
    redirected_forge = cached_forge && (cached_forge["mirror_size_observation"] || key(cached_forge["url"]) != normalized)
    forge = if stdlib || readme_conflict
      {}
    else
      record["forge"] || (cached_forge unless redirected_forge) || {}
    end
    package ||= Package.unscoped.find_or_initialize_by(uuid: uuid)
    if package.catalog_metadata.key?("fixture_exclusion")
      User.update_counters(package.user_id, packages_count: 1)
    end
    unresolved = record.dig("source_authority", "status") == "unresolved"
    previous_origin = key(package.repository_url)
    same_subdir = package.catalog_metadata["subdir"] == record["subdir"]
    same_origin = previous_origin == normalized && same_subdir
    previous_readme = package.catalog_metadata["readme"]
    owner_path = URI.parse(repository.to_s).path.to_s.split("/").reject(&:empty?)[0...-1].join("/")
    owner_name = forge["nameWithOwner"]&.rpartition("/")&.first.presence || owner_path.presence || "Unknown"
    unless forge["url"].to_s.start_with?("https://github.com") || normalized.start_with?("https://github.com/")
      owner_name = [URI.parse(repository.to_s).host, owner_name].compact.join("/")
    end
    owner = @owners[owner_name] ||= User.find_or_create_by!(name: owner_name)
    recovered = record["description_evidence"]
    if recovered && !readme_conflict && package.description.present? && same_origin && !package.catalog_metadata["description_evidence"] &&
        recovered["supersedes"].to_s.strip != package.description.strip && package.description !~ /\A[-—]\z/
      recovered = nil
    end
    description = recovered&.fetch("excerpt")
    if record["subdir"].blank? && !readme_conflict
      previous_description = package.description if same_origin && !unresolved && !package.catalog_metadata["description_evidence"]
      description ||= forge["description"].presence || old&.[]("description").presence || previous_description
    end
    legacy_labels = package.catalog_metadata["historical_stdlib_labels"]
    if stdlib && legacy_labels.nil? && package.persisted?
      legacy_labels = package.labels.where(catalog_evidence: nil).pluck(:category_id)
    end
    package.assign_attributes(
      uuid: uuid, name: name, user: owner, fixture_excluded: false, registered: record.fetch("registrations").any?,
      repository_url: record.fetch("registrations").any? || stdlib ? http_url(forge["url"]) || repository&.delete_suffix(".git") : repository,
      website: stdlib ? http_url(stdlib["documentation"]) : (http_url(forge["homepageUrl"]) || http_url(old&.[]("homepage")) || (package.website if same_origin && !unresolved) unless readme_conflict),
      description: (description unless description.to_s.strip.match?(/\A[-—]\z/)) || ("Part of the Julia #{stdlib.fetch('julia_version')} standard library." if stdlib),
      stars: stdlib || unresolved || readme_conflict ? nil : forge["stargazerCount"] || old&.[]("stars").presence || (package.stars if same_origin),
      created: stdlib || unresolved || readme_conflict ? nil : forge["createdAt"] || old&.[]("created").presence || (package.created if same_origin),
      updated: stdlib || unresolved || readme_conflict ? nil : forge["pushedAt"] || old&.[]("updated").presence || (package.updated if same_origin),
      catalog_metadata: record.slice("registrations", "historical_registrations", "historical_registry_observation", "subdir", "project", "readme", "readme_source_conflict", "latest_version", "build", "upstream_ci", "release_fields",
                                     "publications", "documented_example", "historical_documented_examples", "community_links", "downstream_references", "downstream_assertions", "publisher_test_observations", "pkgeval", "historical_pkgeval",
                                     "stdlib", "registry_origin", "discovery_copies", "current_source_identity", "release_observations", "registered_release_tag",
                                     "release_identity_conflicts", "publisher_alias", "publisher_observations", "publisher_discovery", "registry_source_observation", "registry_origin_redirects",
                                     "source_authority", "source_history", "archived_origins", "project_declarations", "documentation_evidence", "cross_runtime_test",
                                     "citation_metadata", "manifest_dependency", "advisory_pilot", "pkg_app_names", "runtime_observations", "current_runtime_status", "bare_release_fields", "official_advisories",
                                     "reviewed_readme_locators", "release_source_reviews", "description_review_status", "publisher_source_tests").merge(
        "publisher_repository" => record["repository"], "forge" => forge, "description_evidence" => recovered,
        "downloads" => record["downloads"] || download_observation(uuid) || package.catalog_metadata["downloads"]
      )
    )
    package.catalog_metadata["label_review"] = record["review"] if record["review"]
    if stdlib
      package.catalog_metadata["historical_stdlib_labels"] = legacy_labels || []
    end
    cached_readme = @readme_locations[package.id]
    pinned_readme = record["readme"]&.values_at("oid", "source")
    same_pinned_readme = same_subdir && pinned_readme&.all?(&:present?) && pinned_readme == cached_readme
    same_repository = previous_origin == key(package.repository_url)
    legacy_readme = same_repository && !readme_conflict && !previous_readme && !pinned_readme && record["subdir"].blank? &&
      same_origin && cached_readme && cached_readme.none?(&:present?)
    same_readme = legacy_readme || (same_pinned_readme && !package.name_changed? && !package.description_changed?)
    unless same_readme && !stdlib && !unresolved
      package.search = [name, package.description].compact.join(" ")
    end
    package.defer_slug_assignment = true
    package.save!
    # Without a pin the page falls back to the rendered legacy README.
    # Only a stable repository root can inherit that cache.
    retire_unpinned = !pinned_readme && (previous_readme || !same_subdir || record["subdir"].present? ||
      !same_repository)
    if cached_readme && !same_pinned_readme && (retire_unpinned || readme_conflict || (redirected_forge && previous_readme))
      Readme.where(package_id: package.id).update_all(html: nil, is_empty: true, revision: nil, source_url: nil)
    end
    if stdlib && legacy_labels.present?
      package.labels.where(catalog_evidence: nil).each(&:destroy!)
      package.labels.reset
    end
    package
  end

  def download_observation(uuid)
    count = @downloads.dig("counts", uuid)
    return if count.nil?

    observation = @downloads.slice("source", "sha256", "start", "end", "http_statuses")
    if (days = @downloads.dig("daily_counts", uuid))
      observation["daily_counts"] = days
    end
    observation.merge("successful_user_requests" => count)
  end

  def import_dependencies
    by_uuid = Package.where.not(uuid: nil).pluck(:uuid, :id).to_h
    legacy = Dependency.where(catalog: false, shallow: true).pluck(:depender_id, :dependee_id).to_set
    stale = Dependency.where(catalog: true).pluck(:depender_id, :dependee_id, :id)
      .to_h { |from, to, id| [[from, to], id] }
    File.foreach(@dependencies_path).each_slice(1000) do |lines|
      edges = lines.filter_map do |line|
        from, to = line.chomp.split("\t", 2).map { |uuid| by_uuid[uuid] }
        pair = [from, to]
        next unless from && to && from != to
        next if legacy.include?(pair) || stale.delete(pair)

        { depender_id: from, dependee_id: to, shallow: true, catalog: true }
      end
      Dependency.insert_all(edges, unique_by: :index_catalog_dependencies_on_pair) if edges.any?
    end
    stale.each_value.each_slice(1000) { |ids| Dependency.where(id: ids).delete_all }
  end

  def import_labels(record, package = Package.find_by(uuid: record.fetch("uuid")))
    return if package.nil?

    metadata = package.catalog_metadata.except("label_review")
    metadata["label_review"] = record["review"] if record["review"]
    package.update!(catalog_metadata: metadata) if package.catalog_metadata != metadata
    labels = record.fetch("labels", [])
    by_topic = Hash.new { |hash, name| hash[name] = [] }
    labels.each do |label|
      label.values_at("category", "subcategory").compact.uniq.each { |name| by_topic[name] << label }
    end
    @topics ||= {}
    existing = package.labels.to_a
    keep = by_topic.map do |name, evidence|
      category = @topics[name] ||= Category.find_or_create_by!(name: name)
      row = existing.find { |label| label.category_id == category.id } || package.labels.build(category: category)
      row.update!(catalog_evidence: evidence) if row.catalog_evidence != evidence
      row.id
    end
    existing.each { |row| row.destroy! if row.catalog_evidence && !keep.include?(row.id) }
  end
end
