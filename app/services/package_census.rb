# Campaign outcomes include policy decisions and carried results. Keep them
# separate from direct runtime evidence used to verify an install command.
class PackageCensus
  DIRECT = %w[verified coverage_gap unsupported general_resolver_rejected resolver_rejected
              resolver_job_error resolver_timeout source_or_manifest_proof_failed runtime_job_error
              artifact_metadata_failed upstream_test_failed resolved_only].freeze
  PHASE_FAILURE = /\A(?:install|precompile|load|test)_(?:worker_exit|timeout|job_quota|manifest_changed|registry_changed)\z/
  INFRASTRUCTURE_ERRORS = %w[resolver_job_error precompile_job_quota runtime_job_error
                             install_job_quota load_job_quota test_job_quota].freeze
  POLICY_OUTCOMES = %w[not_built_no_observed_use exercised_by_dependent].freeze

  def self.outcome_class(value)
    label = value.to_s
    return :verified if label == "verified"
    return :policy if POLICY_OUTCOMES.include?(label)
    return :platform_unsupported if label == "unsupported" || label.start_with?("unsupported:")
    return :coverage_gap if label == "coverage_gap" || label.start_with?("coverage_gap:")
    return :infrastructure_error if INFRASTRUCTURE_ERRORS.include?(label) || label.end_with?("_job_quota")

    :package_failure
  end

  def self.infrastructure_or_coverage?(value)
    %i[coverage_gap infrastructure_error].include?(outcome_class(value))
  end

  def self.outcome_breakdown(tier_outcomes)
    return unless tier_outcomes.is_a?(Hash) && tier_outcomes.any?

    counts = {
      "verified" => 0,
      "policy_only" => 0,
      "package_failures" => 0,
      "platform_unsupported" => 0,
      "coverage_gaps" => 0,
      "infrastructure_errors" => 0
    }
    tier_outcomes.each_value do |reasons|
      next unless reasons.is_a?(Hash)

      reasons.each do |name, count|
        next unless count.is_a?(Integer) && count >= 0

        case outcome_class(name)
        when :verified then counts["verified"] += count
        when :policy then counts["policy_only"] += count
        when :platform_unsupported then counts["platform_unsupported"] += count
        when :coverage_gap then counts["coverage_gaps"] += count
        when :infrastructure_error then counts["infrastructure_errors"] += count
        else counts["package_failures"] += count
        end
      end
    end
    counts["infrastructure_or_coverage"] = counts["coverage_gaps"] + counts["infrastructure_errors"]
    counts
  end

  def self.throughput_summary(census)
    return unless census.is_a?(Hash)

    rate = census["roots_per_hour"]
    attempted = census["attempted"]
    return unless rate.is_a?(Numeric) && rate.positive? && attempted.is_a?(Integer) && attempted.positive?

    started = parse_timestamp(census["started_at"])
    observed = parse_timestamp(census["observed_at"])
    return unless started && observed && observed > started

    {
      "roots_per_hour" => rate.to_f,
      "attempted" => attempted,
      "started_at" => started,
      "observed_at" => observed
    }
  end

  def self.parse_timestamp(value)
    return value.utc if value.is_a?(Time)
    return Time.iso8601(value).utc if value.is_a?(String) && !value.empty?

    nil
  rescue ArgumentError
    nil
  end
  private_class_method :parse_timestamp

  def self.digest?(value)
    value.is_a?(String) && ReleaseSelection::SNAPSHOT.match?(value)
  end

  def self.read(root, package, generation)
    uuid = package.uuid
    version = package.catalog_metadata["latest_version"]
    return unless version.present? && PackageSearch::UUID.match?(uuid.to_s)

    bucket = Digest::SHA256.hexdigest(uuid)[0, 2]
    report = ReleaseSelection.campaign_coverage(root, generation: generation, bucket: bucket)
    checksum = report&.fetch("package_checksum", nil)
    return unless digest?(checksum)

    directory = Pathname.new(root).join("build-census/campaign-1377zzzs/packages")
    bytes = nil
    ["#{bucket}.json", "#{bucket}-next.json"].each do |name|
      path = directory.join(name)
      next unless path.file?

      body = path.binread
      next unless Digest::SHA256.hexdigest(body) == checksum

      bytes = body
      break
    end
    return unless bytes

    rows = JSON.parse(bytes)
    return unless rows.is_a?(Array) && rows.all?(Hash)

    matches = rows.select { |row| row["uuid"] == uuid }
    return unless matches.one?

    row = matches.first
    return unless row.values_at("name", "version") == [package.name, version] &&
      row["tree"].is_a?(String) && /\A[0-9a-f]{40}\z/.match?(row["tree"]) &&
      PackageSearch::UUID.match?(row["registry_uuid"].to_s) &&
      package.build_registrations(version).any? { |reg|
        [reg.dig("registry", "uuid"), reg.dig("versions", version, "git-tree-sha1")] ==
          row.values_at("registry_uuid", "tree")
      }
    return unless [1, 2, 3].include?(row["tier"]) && row["status"].is_a?(String) &&
      /\A[a-z0-9_]+\z/.match?(row["status"])

    fields = %w[uuid name version registry_uuid tree tier status]
    case row["status"]
    when "pending"
      scope = "pending"
    when "not_built_no_observed_use"
      return unless row["tier"] == 3 && row["window"].is_a?(Hash) && row["window"] == report["observation_window"]
      first, last = row["window"].values_at("start", "end")
      return unless [first, last].all? { |date| date.is_a?(String) && Date.iso8601(date).iso8601 == date } && first <= last

      fields << "window"
      scope = "policy"
    else
      primary = platform_result(row, uuid, generation)
      return unless primary

      others = row.fetch("other_platforms", [])
      return unless others.is_a?(Array) && others.all?(Hash)

      platforms = [primary["platform"]]
      additional = others.map do |other|
        result = platform_result(other, uuid, generation)
        return unless result && (other.keys - result.keys.excluding("scope")).empty?
        return if platforms.include?(result["platform"])
        return if result["status"] == "verified" && primary["status"] != "verified"
        return if primary["scope"] == "policy" && result["scope"] != "policy"

        platforms << result["platform"]
        result
      end
      primary["other_platforms"] = additional if additional.any?
      return row.slice(*fields).merge(primary, "registry_generation" => generation,
        "published_at" => report["published_at"])
    end
    return if row.key?("other_platforms")

    row.slice(*fields).merge("scope" => scope, "registry_generation" => generation,
                             "published_at" => report["published_at"])
  rescue Errno::ENOENT, JSON::ParserError, Date::Error
    nil
  end

  def self.platform_result(row, uuid, generation)
    return unless row["platform"].is_a?(String) && row["platform"].present? &&
      digest?(row["receipt_sha256"]) && row["status"].is_a?(String)

    fields = %w[status platform receipt_sha256]
    if row["status"] == "exercised_by_dependent"
      return unless PackageSearch::UUID.match?(row["dependent_uuid"].to_s) && row["dependent_uuid"] != uuid &&
        digest?(row["manifest_sha256"])

      fields += %w[dependent_uuid manifest_sha256]
      scope = "policy"
    else
      observed = row["observed_generation"]
      return unless observed.nil? || digest?(observed)
      return unless DIRECT.include?(row["status"]) || PHASE_FAILURE.match?(row["status"])
      reason = row["reason"]
      return unless reason.nil? || (reason.is_a?(String) && /\A#{row["status"]}(?:: [a-z0-9_]+)?\z/.match?(reason))

      fields += %w[observed_generation reason]
      scope = observed == generation ? "current" : "historical_or_unknown"
    end
    row.slice(*fields).merge("scope" => scope)
  end
  private_class_method :platform_result
end
