class RuntimeManual
  QUALIFIED_OPERATOR = /\A([\p{L}_][\p{L}\p{N}_]*)\.(?::\(([^\p{L}\p{N}\s()]+)\)|:?([^\p{L}\p{N}\s():]+))\z/

  def self.operator?(query)
    QUALIFIED_OPERATOR.match?(query)
  end

  def self.operator_spellings(query)
    match = QUALIFIED_OPERATOR.match(query)
    return [query] unless match

    namespace, parenthesized, bare = match.captures
    symbol = parenthesized || bare
    [query, "#{namespace}.:#{symbol}", "#{namespace}.:(#{symbol})"].uniq
  end

  def self.qualified?(query)
    query&.start_with?("Base.", "Core.")
  end

  def self.malformed_qualification?(query)
    query.match?(/\A[\p{L}_][\p{L}\p{N}_]*\.(?:\z|:[^\s]*\z)/) && !operator?(query)
  end

  def self.data_path(filename)
    Pathname.new(ENV.fetch("JULIAPACKAGES_JULIA_ROOT", Rails.root.join("../JuliaPackages.jl").to_s)).join("data", filename)
  end

  def self.shipped_uuids
    @shipped_uuids ||= begin
      path = data_path("stdlib-sources.json")
      path.file? ? JSON.parse(path.read).fetch("packages").pluck("uuid").freeze : []
    end
  end

  def self.task_symbol(query)
    return if query.blank? || query.match?(/\b(?:without|guarantee\w*|distributed|timeouts?|gpu|locale|timezone)\b/i)

    if query.match?(/\b(?:concurrent tasks?|task concurrency)\b/i) && query.match?(/\bsemaphores?\b/i)
      "Base.Semaphore"
    elsif query.match?(/\Aparse\b.*\b(?:dates?|time) strings?\b.*\b(?:date|time) formats?\b/i)
      "Dates.DateFormat"
    end
  end

  def self.lookup(query, version: nil)
    return if query.blank?

    path = data_path("runtime-manual.json")
    return unless path.file?

    # The inventory is pinned to one Julia release and replaced with the app release.
    @inventory ||= JSON.parse(path.read)
    return if version && version != @inventory.fetch("julia")

    @symbols ||= @inventory.fetch("symbols").index_by { |entry| entry.fetch("binding") }
    aliases = @inventory.fetch("verified_aliases")
    binding = operator_spellings(task_symbol(query) || query).map { |form| aliases.fetch(form, form) }
      .find { |form| @symbols.key?(form) }
    record = @symbols[binding]
    return unless record

    record.merge("kind" => "runtime_manual", "scope" => "shipped_runtime",
                 "symbol" => binding, "julia_version" => @inventory.fetch("julia"),
                 "julia_revision" => @inventory.fetch("julia_revision"), "url" => record.fetch("manual"))
  end
end
