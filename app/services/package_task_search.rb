class PackageTaskSearch
  VECTOR = <<~SQL.squish.freeze
    jsonb_to_tsvector('english', jsonb_path_query_array(labels.catalog_evidence,
      '$[*].keyvalue() ? (@.key == "subcategory" || @.key == "rationale").value'), '["string"]'::jsonb)
  SQL
  QUERY_FILLER = %w[also anoth ani basic best can could data do execut function handle help
                    instead juli julia let like look make mani need numeric observ obtain
                    packag perform possibl replac result show support tool tri use want way would].to_set.freeze
  EDUCATIONAL = /\b(?:tutorials?|workshops?|benchmarks?|courseware)\b/i
  DESCRIPTION = <<~SQL.squish.freeze
    (packages.name ~* '(tutorial|workshop|benchmarks?)'
      OR coalesce(packages.description, '') ~* '^(a |an )?(tutorial|workshop|benchmark (suite|collection))\y')
  SQL
  EXPLICIT_REFERENCE = /\A(?<binding>[\p{L}_][\p{L}\p{N}_]*\.@?[\p{L}_][\p{L}\p{N}_.]*!?)(?:\(.*\)|\{.*\})\z/m

  def self.task?(query)
    query.scan(/[\p{L}\p{N}]+/).length >= 4
  end

  def self.reviewed_ids(scope, query)
    return [] unless task?(query) && Package.connection_pool.schema_cache.indexes("labels").any? { |index|
      index.name == "index_labels_on_reviewed_capability" && index.valid?
    }

    text = query.sub(/\A(?:what|which) (?:else )?(?:can|could|should) (?:i |we )?/i, "")
      .sub(/\Aalternative to [\p{L}\p{N}_]+(?:\.jl)? for /i, "")
      .sub(/\b(?:rather than|instead of|besides|where)\s+[\p{L}\p{N}_]+(?:\.jl)?\b.*\z/i, "")
    words = EvidencePassage.task_terms(text.downcase).uniq.reject { |word| QUERY_FILLER.include?(word) || word.length < 2 }
    return [] unless words.size.between?(2, 12)

    # Demand multiple distinct reviewed terms. Keep a single generic word
    # from turning a task query into a catalog-wide label scan.
    connection = Package.connection
    pairs = words.combination(2).map { |a, b| "(#{a} & #{b})" }
    predicate = "to_tsquery('simple', #{connection.quote(pairs.join(' | '))})"
    relevance = "max(ts_rank_cd(#{VECTOR}, #{predicate}, 32))"
    adoption = "1 + log(1 + greatest(max(packages.stars), 0))"
    score = "#{relevance} * (#{adoption})"
    visible = scope.except(:order, :limit, :offset).reselect(:id)
    PackagePassageCache.fetch("reviewed-capability", scope, query) do
      Label.joins(:package).where.not(catalog_evidence: nil).where(labels: { package_id: visible })
        .where("#{VECTOR} @@ #{predicate}")
        .group(:package_id).order(Arel.sql("#{score} DESC, package_id")).limit(3).pluck(:package_id)
    end
  end

  def self.demote?(query)
    query.match?(/\p{L}\s+\p{L}/) && !EDUCATIONAL.match?(query)
  end

  def self.match(ids)
    return "false" if ids.empty?

    "packages.id IN (#{ids.map { |id| Package.connection.quote(id) }.join(', ')})"
  end
end
