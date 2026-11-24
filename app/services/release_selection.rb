class ReleaseSelection
  PLATFORM = /\A[a-zA-Z0-9_][a-zA-Z0-9_.+-]*(?:=[a-zA-Z0-9_.+-]+(?:,[a-zA-Z0-9_]+=[a-zA-Z0-9_.+-]+)*)?\z/
  SNAPSHOT = /\A[a-f0-9]{64}\z/
  SOURCE_LISTS = %w[documentation changelogs citations license_files ci_configs].freeze

  def self.snapshot_row(root, snapshot, uuid)
    return unless SNAPSHOT.match?(snapshot.to_s) && PackageSearch::UUID.match?(uuid.to_s)

    directory = Pathname.new(root).join("snapshots", snapshot)
    manifest = JSON.parse(directory.join("manifest.json").read)
    return unless manifest["snapshot"] == snapshot

    Zlib::GzipReader.open(directory.join("catalog.jsonl.gz")) do |reader|
      reader.each_line do |line|
        next unless line.include?(uuid)

        row = JSON.parse(line)
        return row if row["uuid"] == uuid
      end
    end
    nil
  rescue Errno::ENOENT, JSON::ParserError, Zlib::Error
    nil
  end

  def self.snapshot_release(row, registry, version, tree)
    return unless tree.to_s.match?(/\A[a-f0-9]{40}\z/)

    registrations = row.values_at("registrations", "historical_registrations").compact.flatten
    registration = registrations.find { |entry| entry.dig("registry", "uuid") == registry &&
      entry.dig("versions", version, "git-tree-sha1") == tree }
    return unless registration

    fields = Array(row["release_fields"]).find { |entry| entry.values_at("registry", "version", "tree") == [registry, version, tree] }
    package = Package.new(uuid: row["uuid"], catalog_metadata: row)
    fields = nil if package.release_identity_conflict(registry, version, tree)
    files = if fields
      [fields["project"], fields["test_entry"], *SOURCE_LISTS.flat_map { |key| Array(fields[key]) }]
        .compact.select { |file| file["blob"].to_s.match?(/\A[a-f0-9]{40}\z/) && file["path"].present? }
        .map { |file| file.slice("path", "blob") }.index_by { |file| file.fetch("path") }
    end
    {
      version: version, tree: tree, repository: registration["repository"], subdir: registration["subdir"],
      yanked: registration.dig("versions", version, "yanked") == true,
      declarations: RegistryRelease.declarations(registration, version), source: fields&.fetch("source", nil), files: files,
      runtime: Array(row["runtime_observations"]).select { |entry|
        entry.values_at("registry", "version", "tree") == [registry, version, tree]
      }.map { |entry| entry.slice("receipt_sha256", "julia", "platform", "runtime_status") }
    }
  end

  def self.snapshot_difference(root, snapshot, uuid, registry, before:, after:)
    row = snapshot_row(root, snapshot, uuid)
    return unless row

    releases = [before, after].map { |version, tree| snapshot_release(row, registry, version, tree) }
    return if releases.any?(&:nil?)

    old_files, new_files = releases.pluck(:files)
    changes = if old_files && new_files
      (old_files.keys | new_files.keys).sort.filter_map do |path|
        old_blob = old_files.dig(path, "blob")
        new_blob = new_files.dig(path, "blob")
        [path, old_blob, new_blob] if old_blob != new_blob
      end
    end
    { releases: releases, files: changes }
  end

  def self.campaign_coverage(root, generation:, include_throughput: false)
    directory = Pathname.new(root).join("build-census/campaign-1377zzzs")
    pointer = directory.join("latest.json")
    current, published_at = pointer.open { |file| [JSON.parse(file.read), file.mtime] }
    return unless generation.is_a?(String) && SNAPSHOT.match?(generation) &&
      current.is_a?(Hash) && current["registry_generation"] == generation

    eligible, verified, failed, pending = current.values_at("eligible", "verified", "failed", "pending")
    policy_only = current.fetch("policy_only", 0)
    return unless [eligible, verified, failed, pending, policy_only].all? { |count| count.is_a?(Integer) && count >= 0 } &&
      eligible == verified + failed + pending + policy_only

    report = current.merge("published_at" => published_at.utc.iso8601)
    return report unless include_throughput

    Rails.cache.fetch(["campaign-coverage", directory.to_s, published_at.to_f], expires_in: 2.minutes) do
      paths = directory.join(generation, "attempts").glob("*/receipt.json")
      opened = Time.iso8601(directory.join("started-at").read.strip)
      latest = nil
      roots = paths.flat_map do |path|
        receipt = JSON.parse(path.read)
        next [] unless receipt["fence"] == "loopback_denied_source_read_only_sibling_denied"

        latest = [latest, Time.iso8601(receipt.fetch("observed_at"))].compact.max
        receipt.fetch("results").filter_map do |row|
          states = [row.dig("resolver", "status"), *row.fetch("phases", {}).values.pluck("status")]
          next if row["reason"] == "Julia slot busy" || states.intersect?(%w[julia_limit disk_floor])

          row.fetch("request").values_at("uuid", "registry_uuid", "version", "tree")
        end
      end.uniq.size
      report.merge("observed_at" => latest, "attempted" => roots,
        "roots_per_hour" => (roots * 3600.0 / (latest - opened) if latest && latest > opened && roots.positive?))
    end
  rescue Errno::ENOENT, JSON::ParserError, KeyError, ArgumentError
    report
  end

  def initialize(package, registration, runtime:, platform:)
    @package, @registration, @runtime, @platform = package, registration, runtime, platform
  end

  def evidence(version, compatibility:, build:)
    release = @registration.fetch("versions").fetch(version)
    tree = release["git-tree-sha1"]
    registry = @registration.dig("registry", "uuid")
    fields = @package.catalog_metadata.fetch("release_fields", []).find do |entry|
      entry.values_at("registry", "version", "tree") == [registry, version, tree] &&
        !@package.release_identity_conflict(registry, version, tree)
    end
    observation = if build && build["julia"].present? && build["platform"].present? &&
        (!@runtime || build["julia"] == @runtime) && (!@platform || build["platform"] == @platform)
      build
    end
    phase = observation if @package.build_source_scope(observation, tree: tree) == "exact_tree_matched"
    resolver =
      if phase && phase["resolved_version"] == version && phase["manifest_sha256"].to_s.match?(/\A[a-f0-9]{64}\z/)
        "resolved"
      elsif observation&.values_at("failure_phase", "failure_class") == %w[install dependency_resolution] &&
          observation["target"] == { "registry" => registry, "registry_sha256" => @registration.dig("registry", "sha256"), "tree" => tree }
        "rejected"
      else
        "unmeasured"
      end
    {
      version: version, tree: tree, yanked: release["yanked"] == true, julia_compatibility: compatibility,
      artifacts: artifacts(fields&.fetch("binary_artifacts", nil), fields&.fetch("source", nil)),
      environment: (observation.slice("julia", "platform", "observed_at") if phase || resolver == "rejected"),
      resolver: resolver,
      build: %w[install precompile load].index_with { |name| phase_status(phase, name) },
      test: phase_status(phase, "test")
    }
  end

  private

  def phase_status(receipt, name)
    return "failed" if receipt&.fetch("failure_phase", nil) == name
    return "passed" if receipt&.fetch(name, nil) == true

    "unmeasured"
  end

  def artifacts(evidence, source)
    entries = evidence&.fetch("declared_platforms", nil)
    return { status: "unknown" } if entries.blank? || evidence["platform_source"].blank? || source.blank?

    candidates = if @platform
      lookup = ArtifactPlatform.new(@platform)
      entries.group_by { |entry| lookup.match(entry) }
    else
      {}
    end
    matched = candidates.fetch(:match, [])
    status =
      if @platform.nil?
        "indexed"
      elsif matched.any?
        "declared_entries"
      elsif !candidates.key?(:unknown)
        "no_matching_indexed_entry"
      else
        "unknown"
      end
    { status: status, platform: @platform, indexed_entries: entries.size, matches: matched,
      locator: evidence["platform_source"], source: source }
  end
end
