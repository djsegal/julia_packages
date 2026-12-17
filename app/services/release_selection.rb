class ReleaseSelection
  PLATFORM = /\A[a-zA-Z0-9_][a-zA-Z0-9_.+-]*(?:=[a-zA-Z0-9_.+-]+(?:,[a-zA-Z0-9_]+=[a-zA-Z0-9_.+-]+)*)?\z/
  SNAPSHOT = /\A[a-f0-9]{64}\z/
  SOURCE_LISTS = %w[documentation changelogs citations license_files ci_configs].freeze

  def self.snapshot_row(root, snapshot, uuid)
    return unless SNAPSHOT.match?(snapshot.to_s) && PackageSearch::UUID.match?(uuid.to_s)

    directory = Pathname.new(root).join("snapshots", snapshot)
    manifest = JSON.parse(directory.join("manifest.json").read)
    return unless manifest.is_a?(Hash) && manifest["snapshot"] == snapshot

    path = directory.join("catalog.jsonl.gz")
    File.open(path, "rb") do |file|
      stat = file.stat
      key = ["snapshot-checksum", path.to_s, stat.dev, stat.ino, stat.size, stat.ctime.to_r.to_s, stat.mtime.to_r.to_s]
      checksum = Rails.cache.fetch(key, expires_in: 1.hour) do
        digest = Digest::SHA256.new
        while (chunk = file.read(1024 * 1024))
          digest.update(chunk)
        end
        digest.hexdigest
      end
      return unless checksum == snapshot

      file.rewind
      Zlib::GzipReader.wrap(file) do |reader|
        reader.each_line do |line|
          next unless line.include?(uuid)

          row = JSON.parse(line)
          return row if row["uuid"] == uuid
        end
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
    { name: row["name"], releases: releases, files: changes }
  end

  # Coverage is refreshed even when the catalog archive itself is unchanged.
  def self.campaign_generation(root, snapshot)
    return unless snapshot.is_a?(String) && SNAPSHOT.match?(snapshot)

    path = Pathname.new(root).join("snapshots", snapshot, "coverage.json")
    path.open do |file|
      Rails.cache.fetch(["campaign-generation", path.to_s], version: campaign_file_version(file.stat)) do
        report = JSON.parse(file.read)
        next unless report.is_a?(Hash) && report["catalog_revision"] == snapshot && report["registry_refresh"].is_a?(Hash)

        generation = report.dig("registry_refresh", "active_generation")
        generation if generation.is_a?(String) && SNAPSHOT.match?(generation)
      end
    end
  rescue Errno::ENOENT, JSON::ParserError
    nil
  end

  def self.campaign_coverage(root, generation:, include_throughput: false, bucket: nil)
    directory = Pathname.new(root).join("build-census/campaign-1377zzzs")
    pointer = directory.join("latest.json")
    current, publication = pointer.open { |file| [JSON.parse(file.read), file.stat] }
    return unless generation.is_a?(String) && SNAPSHOT.match?(generation) &&
      current.is_a?(Hash) && current["registry_generation"] == generation

    eligible, verified, failed, pending = current.values_at("eligible", "verified", "failed", "pending")
    policy_only = current.fetch("policy_only", 0)
    return unless [eligible, verified, failed, pending, policy_only].all? { |count| count.is_a?(Integer) && count >= 0 } &&
      eligible == verified + failed + pending + policy_only

    current.delete("package_checksum")
    shards = current.delete("package_shards")
    current["package_checksum"] = shards[bucket] if bucket && shards.is_a?(Hash)
    report = current.merge("published_at" => publication.mtime.utc.iso8601)
    return report unless include_throughput

    Rails.cache.fetch(["campaign-coverage-v2", directory.to_s, generation],
                      version: campaign_file_version(publication), expires_in: 2.minutes) do
      report.merge(campaign_throughput(root, generation: generation))
    end
  rescue Errno::ENOENT, JSON::ParserError, KeyError, ArgumentError
    report
  end

  def self.campaign_throughput(root, generation:)
    return {} unless generation.is_a?(String) && SNAPSHOT.match?(generation)

    directory = Pathname.new(root).join("build-census/campaign-1377zzzs")
    paths = directory.join(generation, "attempts").glob("*/receipt.json")
    attempts = paths.map { |path| campaign_attempts(path) }.select { |_, observed, _| observed }
    opened = attempts.map(&:first).compact.min&.utc
    latest = attempts.map(&:second).max&.utc
    roots = attempts.flat_map(&:last).uniq.size
    # Legacy receipts lack start times. A campaign-wide start only applies to a single generation.
    if attempts.any? { |started, _, _| !started }
      opened = if directory.glob("*/attempts").one?
        Time.iso8601(directory.join("started-at").read.strip).utc
      end
    end
    {
      "started_at" => opened,
      "observed_at" => latest,
      "attempted" => roots,
      "roots_per_hour" => (roots * 3600.0 / (latest - opened) if opened && latest && latest > opened && roots.positive?)
    }
  rescue Errno::ENOENT, JSON::ParserError, KeyError, ArgumentError
    {}
  end

  # Publication replaces files atomically. Also notice an in-place change with a restored mtime.
  def self.campaign_file_version(stat)
    [stat.dev, stat.ino, stat.size, stat.mtime.to_r, stat.ctime.to_r].join("-")
  end

  def self.campaign_attempts(path)
    Rails.cache.fetch(["campaign-attempts-v2", path.to_s], version: campaign_file_version(path.stat),
                      expires_in: 1.day) do
      receipt = JSON.parse(path.read)
      next [nil, nil, []] unless receipt["fence"] == "loopback_denied_source_read_only_sibling_denied"

      authority = receipt["alternate_registry_archive"] || receipt["registry_archive"] || {}
      attempted = receipt.fetch("results").filter_map do |row|
        states = [row.dig("resolver", "status"), *row.fetch("phases", {}).values.pluck("status")]
        next if ["Julia slot busy", "disk_floor"].include?(row["reason"]) ||
          %w[disk_floor deferred_heavy_closure].include?(row["status"]) ||
          states.intersect?(%w[julia_limit disk_floor])

        request = row.fetch("request")
        [request["uuid"], request.fetch("registry_uuid", authority["uuid"]), request["version"], request["tree"]]
      end
      next [nil, nil, []] if attempted.empty?

      started = Time.iso8601(receipt["started_at"]) if receipt["started_at"]
      observed = Time.iso8601(receipt.fetch("observed_at"))
      raise ArgumentError if started && started > observed

      [started, observed, attempted]
    end
  end
  private_class_method :campaign_file_version, :campaign_attempts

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
