class ReleaseSelection
  PLATFORM = /\A[a-zA-Z0-9_][a-zA-Z0-9_.+-]*(?:=[a-zA-Z0-9_.+-]+(?:,[a-zA-Z0-9_]+=[a-zA-Z0-9_.+-]+)*)?\z/

  def initialize(package, registration, runtime:, platform:)
    @package, @registration, @runtime, @platform = package, registration, runtime, platform
  end

  def evidence(version, compatibility:, build:)
    release = @registration.fetch("versions").fetch(version)
    tree = release["git-tree-sha1"]
    registry = @registration.dig("registry", "uuid")
    fields = @package.catalog_metadata.fetch("release_fields", []).find do |entry|
      entry.values_at("registry", "version", "tree") == [registry, version, tree]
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

    matched = if @platform&.include?("=")
      selectors = @platform.split(",").map { |pair| pair.split("=", 2) }
      entries.select { |entry| selectors.all? { |key, value| entry.dig("selectors", key) == value } }
    elsif @platform
      entries.select { |entry| entry["platform"] == @platform }
    else
      []
    end
    status =
      if @platform.nil?
        "indexed"
      elsif matched.any?
        "declared_entries"
      elsif entries.any? { |entry| @platform.include?("=") ? entry.key?("selectors") : entry.key?("platform") }
        "no_matching_indexed_entry"
      else
        "unknown"
      end
    { status: status, platform: @platform, indexed_entries: entries.size, matches: matched,
      locator: evidence["platform_source"], source: source }
  end
end
