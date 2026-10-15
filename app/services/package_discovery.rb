class PackageDiscovery
  LIST_COLUMNS = %w[id name slug description stars registered uuid updated created catalog_metadata].map { |column| "packages.#{column}" }.freeze
  PREVIEW_COLUMNS = %w[packages.id packages.name packages.slug packages.description].freeze

  DOWNLOADS = "(packages.catalog_metadata #>> '{downloads,successful_user_requests}')::bigint".freeze
  RELEASE_DATE = <<~SQL.squish.freeze
    CASE WHEN coalesce(packages.catalog_metadata->>'subdir', '') = ''
         THEN packages.catalog_metadata #>> '{forge,latestRelease,publishedAt}' END
  SQL
  SORTS = {
    "relevance" => "Relevance", "downloads" => "Downloads", "release" => "Recent release",
    "name" => "Name", "stars" => "Stars", "updated" => "Repository push", "created" => "Repository creation"
  }.freeze

  def self.evidence_query?(query)
    token = query.downcase.delete_suffix(".jl")
    token.start_with?("app:") || RuntimeManual.malformed_qualification?(query) ||
      EvidencePassage::QUALIFIED_SYMBOL.match?(token) ||
      token.match?(/\A[@\p{L}_][\p{L}\p{N}_.]*!?\z/) && token.match?(/[.!@]/) ||
      EvidencePassage.reviewed_task_ids(query).any? || EvidencePassage.task_query(token).present? ||
      (token.match?(/\s/) && EvidencePassage::TASK_VERB.match?(token)) ||
      token.match?(/\bstiff (?:odes?|differential equations?)\b/)
  end

  def self.spelling_candidate?(query)
    query.downcase.delete_suffix(".jl").match?(/\A[\p{L}][\p{L}\p{N}_]{2,62}\z/)
  end

  def self.search(scope, query, fields: LIST_COLUMNS)
    return scope.none if RuntimeManual.malformed_qualification?(query)

    identities = PackageSearch.identity(scope, query, fields: fields)
    return identities if PackageSearch.explicit_identity?(query) || identities.exists?

    token = query.downcase.delete_suffix(".jl")
    name_query = PackageSearch::NAME_OR_SLUG.match?(token)
    if name_query && disputed_claims_indexed?
      claims = scope.where(PackageSearch.disputed_claim_match(token))
      if claims.exists?
        return claims.select(*fields, "'Exact disputed source claim' AS search_reason").reorder(:id)
      end
    end

    quoted = Package.connection.quote(token)
    name = "lower(packages.name)"
    prefix = name_query ? "#{name} LIKE #{Package.connection.quote(Package.sanitize_sql_like(token) + '%')}" : "false"
    component = name_query ? "#{PackageSearch::NAME_COMPONENTS} @> ARRAY[#{quoted}]" : "false"
    similarity = "similarity(#{name}, #{quoted})" if name_query && token.length >= 3
    typo = similarity ? "#{name} % #{quoted} AND #{similarity} >= 0.34 AND abs(length(packages.name) - #{token.length}) <= 3" : "false"
    swaps = PackageSearch.adjacent_names(token) if token.match?(/\A[a-z][a-z0-9_]{3,62}\z/)
    adjacent = if swaps.present?
      "#{name} IN (#{swaps.map { |variant| Package.connection.quote(variant) }.join(', ')})"
    else
      "false"
    end
    metadata = Package.shallow_search(token).reorder(nil).select(:id)
    matches = PackageSearch.join_matching_ids(scope, [prefix, component, adjacent, typo], extra_sources: [metadata.to_sql])
    reason = <<~SQL.squish
      CASE WHEN #{prefix} THEN 'Name prefix'
           WHEN #{component} THEN 'Name component'
           WHEN #{adjacent} OR (#{typo}) THEN 'Similar name'
           ELSE 'Name or description' END
    SQL
    matches.select(*fields, "#{reason} AS search_reason")
      .reorder(Arel.sql(<<~SQL.squish))
        CASE WHEN #{prefix} THEN 0
             WHEN #{adjacent} THEN 1
             WHEN #{component} THEN 2
             WHEN #{typo} AND #{similarity || "0"} >= 0.55 THEN 3
             ELSE 4 END,
        #{"#{similarity} DESC," if similarity} packages.registered DESC NULLS LAST, packages.stars DESC NULLS LAST, packages.id
      SQL
  end

  # During staged activation, avoid a catalog-wide JSON scan before the index is live.
  def self.disputed_claims_indexed?
    Package.connection_pool.schema_cache.indexes("packages").any? { |index|
      index.name == "index_packages_on_unresolved_source" && index.valid?
    }
  end

  def self.nearest(scope, query, limit: 3)
    token = query.downcase.delete_suffix(".jl")
    return [] unless token.length >= 3 && token.match?(/[\p{L}\p{N}]/)

    distance = "lower(packages.name) <-> #{Package.connection.quote(token)}"
    scope.reorder(Arel.sql(distance)).limit(limit).pluck(:name)
  end

  def self.categories(packages)
    return {} if packages.empty?

    Label.joins(:category).where(package_id: packages.map(&:id))
      .order(Arel.sql("labels.catalog_evidence IS NULL"), "categories.name", "categories.id")
      .pluck(:package_id, "categories.name").uniq(&:first).to_h
  end

  def self.top_categories
    Category.joins(:labels).where.not(labels: { catalog_evidence: nil })
      .group("categories.id").order(Arel.sql("count(*) DESC"), :name, :id).limit(5).pluck(:name, :slug)
  end
end
