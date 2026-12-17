class PackageDiscovery
  LIST_COLUMNS = %w[id name slug description stars registered uuid user_id fixture_excluded updated created repository_url catalog_metadata]
    .map { |column| "packages.#{column}" }.freeze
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
      PackageTaskSearch::EXPLICIT_REFERENCE.match?(query) ||
      token.match?(/\A[@\p{L}_][\p{L}\p{N}_.]*!?\z/) && token.match?(/[.!@]/) ||
      EvidencePassage.reviewed_task_ids(query).any? || EvidencePassage.task_query(token).present? ||
      (token.match?(/\s/) && EvidencePassage::TASK_VERB.match?(token)) ||
      token.match?(/\A(?:wrap|call)\s+\S+\s+\S/) ||
      token.match?(/\bstiff (?:odes?|differential equations?)\b/)
  end

  def self.spelling_candidate?(query)
    query.downcase.delete_suffix(".jl").match?(/\A[\p{L}][\p{L}\p{N}_]{2,62}\z/)
  end

  def self.search(scope, query, fields: LIST_COLUMNS, include_evidence: false, result_limit: nil)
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
    terms = "plainto_tsquery('english', #{quoted})"
    name_match = PackageSearch.field_match("name", terms)
    description = PackageSearch.field_match("description", terms)
    subject = PackageSearch.reviewed_subject_match(token)
    readme_passages = if include_evidence && query.match?(/\A[\p{L}\p{N}]+(?: +[\p{L}\p{N}]+){1,4}\z/)
      PackagePassageCache.fetch("publisher-phrase", scope, query) do
        EvidencePassage.search_publisher_readmes(query, scope, distinct_packages: true, exact_phrase: true)
          .limit(5).pluck(:package_uuid, :id)
      end
    else
      []
    end
    release_passages = if include_evidence && EvidencePassage.short_topic?(token)
      PackagePassageCache.fetch("release-phrase", scope, query) do
        EvidencePassage.release_phrase_candidates(query, scope).limit(3).pluck(:package_uuid, :id)
      end
    else
      []
    end
    readme_match = passage_owner_match(readme_passages)
    release_match = passage_owner_match(release_passages)
    release_rank = readme_passages.empty? ? 4 : 7
    passages = release_passages + readme_passages
    if passages.any?
      connection = Package.connection
      locators = passages.map do |uuid, id|
        "WHEN #{connection.quote(uuid)} THEN #{connection.quote(id)}"
      end
      fields = [*fields, "CASE packages.uuid #{locators.join(' ')} END AS search_passage_id"]
    end
    capability = PackageTaskSearch.match(include_evidence ? PackageTaskSearch.reviewed_ids(scope, query) : [])
    education = "WHEN #{PackageTaskSearch::DESCRIPTION} THEN 11" if PackageTaskSearch.demote?(query)
    sources = [metadata.to_sql]
    predicates = [prefix, component, adjacent, typo, capability, readme_match, release_match]
    if result_limit && EvidencePassage.short_topic?(token)
      # A subject alone ranks below name and description hits. Retain English
      # stems even when the simple prefix search missed them.
      higher = scope.where(id: metadata).where("#{name_match} OR #{description}")
      higher = higher.where.not(PackageTaskSearch::DESCRIPTION) if education
      enough = higher.reorder(nil).reselect("packages.id").distinct.limit(1).offset(result_limit - 1)
      english = Package.unscoped.where("catalog_rank_vector @@ #{terms}").select(:id)
      eligible = PackageSearch.reviewed_subjects(token)
        .where("NOT EXISTS (#{enough.to_sql}) OR labels.package_id IN (#{english.to_sql})")
      sources << eligible.select("labels.package_id AS id").to_sql
    else
      predicates << subject
    end
    matches = PackageSearch.join_matching_ids(scope, predicates, extra_sources: sources)
    reason = <<~SQL.squish
      CASE WHEN #{prefix} THEN 'Name prefix'
           WHEN #{component} THEN 'Name component'
           WHEN #{adjacent} OR (#{typo}) THEN 'Similar name'
           WHEN #{name_match} THEN 'Name match'
           WHEN #{release_match} THEN 'Pinned release evidence'
           WHEN #{readme_match} THEN 'Pinned publisher source'
           WHEN #{description} THEN 'Description match'
           WHEN #{subject} THEN 'Reviewed subject'
           WHEN #{capability} THEN 'Reviewed capability'
           ELSE 'Name or description' END
    SQL
    matches.select(*fields, "#{reason} AS search_reason")
      .reorder(Arel.sql(<<~SQL.squish))
        CASE WHEN #{prefix} THEN 0
             WHEN #{adjacent} THEN 1
             WHEN #{component} THEN 2
             WHEN #{typo} AND #{similarity || "0"} >= 0.55 THEN 3
             WHEN #{name_match} THEN 3
             #{education}
             WHEN #{capability} THEN 4
             WHEN #{release_match} THEN #{release_rank}
             WHEN #{description} AND packages.registered THEN 5
             WHEN #{readme_match} THEN 6
             WHEN #{description} THEN 8
             WHEN #{subject} THEN 9 ELSE 10 END,
        #{"#{similarity} DESC," if similarity} packages.registered DESC NULLS LAST, packages.stars DESC NULLS LAST, packages.id
      SQL
  end

  def self.passage_owner_match(passages)
    return "false" if passages.empty?

    owners = passages.map { |uuid, _| Package.connection.quote(uuid) }.join(", ")
    "packages.uuid IN (#{owners})"
  end
  private_class_method :passage_owner_match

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
    # Namesakes share one suggestion link. Break distance ties before limiting.
    scope.group("packages.name").reorder(Arel.sql(distance), :name).limit(limit).pluck(:name)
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
