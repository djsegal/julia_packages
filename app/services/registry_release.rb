class RegistryRelease
  FIELDS = %w[compat dependencies weak_dependencies weak_compat].freeze
  BOUND = /\A(?:\*|v?\d+(?:\.\d+){0,2})\z/
  RUNTIME = /\A\d{1,10}\.\d{1,10}\.\d{1,10}\z/
  MAX_COMPONENT = 2**32 - 1

  def self.runtime?(value)
    value.is_a?(String) && RUNTIME.match?(value) && value.split(".").all? { |part| part.to_i <= MAX_COMPONENT }
  end

  def self.julia_compatibility(registration, version, runtime)
    rows = registration.fetch("compat", {}).select { |_, claims| claims.key?("julia") }
    release = version_parts(version)
    selected = rows.filter_map do |range, values|
      result = contains?(range, release)
      return { status: "unparsed" } if result.nil?
      { range: range, value: values.fetch("julia") } if result
    end
    status =
      if selected.empty?
        "unknown"
      elsif selected.size > 1
        "conflicting"
      elsif runtime
        claim = selected.first.fetch(:value)
        matching = (claim.is_a?(Array) ? claim : [claim]).map { |range| contains?(range, version_parts(runtime)) }
        matching.include?(nil) ? "unparsed" : (matching.any? ? "declared_match" : "declared_mismatch")
      else
        "declared"
      end
    { status: status, claims: selected }
  end

  def self.julia_bounds(registration, version)
    declared = julia_compatibility(registration, version, nil)
    return [] unless declared[:status] == "declared"

    intervals = Array(declared[:claims].first.fetch(:value)).map do |range|
      bounds = parse_bounds(range)
      next unless bounds

      lower, upper = bounds
      [bound_key(fill(lower)), bound_key(upper + [MAX_COMPONENT] * (3 - upper.size))]
    end
    intervals.any?(&:nil?) ? [] : intervals
  end

  def self.runtime_key(runtime)
    bound_key(version_parts(runtime))
  end

  def self.declarations(registration, version)
    parts = version_parts(version)
    FIELDS.to_h do |field|
      ranges = registration.fetch(field, {})
      unparsed = []
      matching = ranges.select do |range, _|
        result = contains?(range, parts)
        unparsed << range if result.nil?
        result
      end
      claims = matching.flat_map { |range, values| values.map { |name, value| [name, { range: range, value: value }] } }
      [field, { entries: claims.group_by(&:first).sort.to_h.transform_values { |rows| rows.map(&:last) },
                unparsed_ranges: unparsed }]
    end
  end

  def self.dependency_matches(registration, depender_version, dependency_uuid, dependency_version)
    declarations = declarations(registration, depender_version)
    target = version_parts(dependency_version)
    { "dependencies" => "compat", "weak_dependencies" => "weak_compat" }.flat_map do |field, compat_field|
      dependencies, compatibility = declarations.values_at(field, compat_field)
      next [] if dependencies[:unparsed_ranges].any? || compatibility[:unparsed_ranges].any?

      dependencies[:entries].filter_map do |name, claims|
        next unless claims.pluck(:value).uniq == [dependency_uuid]

        bounds = compatibility[:entries][name]
        next unless bounds && bounds.pluck(:value).uniq.one?
        checks = Array(bounds.first[:value]).map { |range| contains?(range, target) }
        next unless checks.any? && !checks.include?(nil)

        { name: name, kind: field == "dependencies" ? "direct" : "weak",
          dependency_ranges: claims.pluck(:range), compatibility: bounds }
      end
    end
  end

  def self.ordered_versions(versions)
    versions.sort_by do |version|
      base, build = version.split("+", 2)
      components = build.to_s.split(".").map do |component|
        number = Integer(component, exception: false)
        number ? [0, number] : [1, component]
      end
      [Gem::Version.new(base), components]
    end.reverse
  end

  def self.older_julia_match(registration, current, runtime)
    versions = registration.fetch("versions", {})
    return unless versions.key?(current)

    ordered_versions(versions.keys).drop_while { |version| version != current }.drop(1).find do |version|
      release = versions.fetch(version)
      !version.include?("-") && release["yanked"] != true && release["git-tree-sha1"].to_s.match?(/\A[a-f0-9]{40}\z/) &&
        julia_compatibility(registration, version, runtime)[:status] == "declared_match"
    end
  end

  def self.version_parts(version)
    release = version[/\Av?(\d+(?:\.\d+){0,2})(?:-[\w.-]+)?(?:\+[\w.-]+)?\z/, 1]
    fill(release.split(".").map(&:to_i)) if release
  end

  # Registry VersionRange bounds compare only the number of components they specify.
  def self.contains?(range, parts)
    return unless parts && (bounds = parse_bounds(range))

    lower, upper = bounds
    (parts.take(lower.size) <=> lower) >= 0 && (parts.take(upper.size) <=> upper) <= 0
  end

  def self.parse_bounds(range)
    return unless range.is_a?(String)

    lower, upper, extra = range.split("-", 3).map(&:strip)
    upper ||= lower
    return if extra || !BOUND.match?(lower) || !BOUND.match?(upper)

    lower, upper = [lower, upper].map do |bound|
      bound == "*" ? [] : bound.delete_prefix("v").split(".").map(&:to_i)
    end
    return if (lower + upper).any? { |component| component > MAX_COMPONENT }
    lower = upper if fill(lower) == fill(upper)
    [lower, upper]
  end

  def self.bound_key(parts)
    parts.reduce(0) { |key, part| (key << 32) + part }
  end

  def self.fill(bound)
    bound + [0] * (3 - bound.size)
  end
  private_class_method :fill, :contains?, :version_parts, :parse_bounds, :bound_key
end
