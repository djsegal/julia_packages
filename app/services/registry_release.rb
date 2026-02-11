class RegistryRelease
  FIELDS = %w[compat dependencies weak_dependencies weak_compat].freeze
  BOUND = /\A(?:\*|v?\d+(?:\.\d+){0,2})\z/

  def self.declarations(registration, version)
    release = version[/\Av?(\d+(?:\.\d+){0,2})(?:-[\w.-]+)?(?:\+[\w.-]+)?\z/, 1]
    parts = fill(release.to_s.split(".").map { |part| Integer(part, 10) })
    FIELDS.to_h do |field|
      ranges = registration.fetch(field, {})
      unparsed = []
      matching = ranges.select do |range, _|
        lower, upper, extra = range.split("-", 3).map(&:strip)
        upper ||= lower
        if release.nil? || extra || !BOUND.match?(lower) || !BOUND.match?(upper)
          unparsed << range
          next false
        end
        lower, upper = [lower, upper].map do |bound|
          bound == "*" ? [] : bound.delete_prefix("v").split(".").map { |part| Integer(part, 10) }
        end
        lower = upper if fill(lower) == fill(upper)
        (parts.take(lower.size) <=> lower) >= 0 && (parts.take(upper.size) <=> upper) <= 0
      end
      claims = matching.flat_map { |range, values| values.map { |name, value| [name, { range: range, value: value }] } }
      [field, { entries: claims.group_by(&:first).sort.to_h.transform_values { |rows| rows.map(&:last) },
                unparsed_ranges: unparsed }]
    end
  end

  def self.fill(bound)
    bound + [0] * (3 - bound.size)
  end
  private_class_method :fill
end
