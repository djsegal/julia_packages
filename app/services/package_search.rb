class PackageSearch
  VECTOR = "packages.catalog_rank_vector".freeze
  # Keep this expression equivalent to the GIN index in IndexPackageNameComponents.
  NAME_COMPONENTS = <<~'SQL'.squish.freeze
    regexp_split_to_array(
      lower(regexp_replace(regexp_replace(packages.name,
        '([[:upper:]])([[:upper:]][[:lower:]])', '\1 \2', 'g'),
        '([[:lower:][:digit:]])([[:upper:]])', '\1 \2', 'g')),
      '[^[:alnum:]]+')
  SQL
  UUID = /\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z/i
  GENERAL = { registrations: [{ registry: { uuid: "23338594-aafe-5451-b93e-139f81909106" } }] }.to_json.freeze
  STDLIB = "packages.catalog_metadata->'stdlib' IS NOT NULL".freeze
  UNRESOLVED_SOURCE = "packages.catalog_metadata #>> '{source_authority,status}' = 'unresolved'".freeze
  NAME_OR_SLUG = /\A[\p{L}\p{N}_-]+\z/

  def self.permalink_match(slug)
    exact = "packages.slug = #{Package.connection.quote(slug)}"
    canonical_id = Package.aliases.where(slug: slug).pick(:canonical_package_id)
    canonical_id ? "(#{exact} OR packages.id = #{canonical_id})" : exact
  end

  def self.publisher_alias_match(token)
    "(packages.catalog_metadata ? 'publisher_alias' AND " \
      "lower(packages.catalog_metadata #>> '{publisher_alias,name}') = #{Package.connection.quote(token)})"
  end

  def self.identity(scope, query, fields: "packages.*")
    if UUID.match?(query)
      return scope.where(packages: { uuid: query.downcase }).select(*fields, "'UUID match' AS search_reason")
    end

    token = query.downcase
    if token.start_with?("/p/")
      record = Package.find_permalink(token.delete_prefix("/p/"))
      return scope.where(packages: { id: record&.id }).select(*fields, "'Package permalink' AS search_reason")
    end

    token = token.delete_suffix(".jl")
    return scope.none unless NAME_OR_SLUG.match?(token)

    connection = Package.connection
    exact = "lower(packages.name) = #{connection.quote(token)}"
    exact_case = "packages.name = #{connection.quote(query.sub(/\.jl\z/i, ''))}"
    alias_match = permalink_match(token)
    publisher_match = publisher_alias_match(token)
    matches = scope.where("#{exact} OR #{alias_match} OR #{publisher_match}")
    canonical = "packages.catalog_metadata @> #{connection.quote(GENERAL)}::jsonb"
    priority = <<~SQL.squish
      CASE WHEN #{exact} AND #{STDLIB} THEN 0
           WHEN #{exact} AND #{canonical} THEN 1
           WHEN #{exact} AND packages.uuid IS NOT NULL AND packages.registered THEN 2
           WHEN #{exact} AND #{UNRESOLVED_SOURCE} THEN 4
           WHEN #{exact} AND packages.uuid IS NOT NULL THEN 3
           WHEN #{exact} THEN 5
           WHEN #{publisher_match} THEN 6
           WHEN packages.uuid IS NOT NULL THEN 7 ELSE 8 END
    SQL
    matches.select(*fields, "#{priority} AS identity_priority",
                   "CASE WHEN #{exact} AND #{UNRESOLVED_SOURCE} THEN 'Exact disputed package name' " \
                   "WHEN #{exact} THEN 'Exact name' WHEN #{publisher_match} THEN 'Verified publisher name' " \
                   "ELSE 'Package permalink' END AS search_reason")
      .order(Arel.sql("identity_priority, CASE WHEN #{exact_case} THEN 0 ELSE 1 END, packages.id"))
  end

  def self.explicit_identity?(query)
    UUID.match?(query) || query.start_with?("/p/")
  end

  def self.join_matching_ids(scope, predicates, extra_sources: [])
    sources = predicates.reject { |predicate| predicate == "false" }.map do |predicate|
      Package.unscoped.where(predicate).select(:id).to_sql
    end
    joined = (sources + extra_sources).join(" UNION ALL ")
    scope.joins("INNER JOIN (SELECT DISTINCT id FROM (#{joined}) AS hits) AS package_matches ON package_matches.id = packages.id")
  end

  def self.adjacent_names(token)
    token.chars.each_cons(2).with_index.filter_map do |(first, second), index|
      next if first == second

      token[0...index] + second + first + token[(index + 2)..]
    end
  end

  def self.disputed_claim_match(token)
    normalized = Package.connection.quote(token)
    if token.length >= 3 && Package.connection_pool.schema_cache.indexes("packages").any? { |index|
      index.name == "index_packages_on_disputed_claim_text" && index.valid?
    }
      needle = Package.connection.quote("%#{Package.sanitize_sql_like(token)}%")
      candidate = "AND lower((packages.catalog_metadata #> '{source_authority,claims}')::text) LIKE #{needle}"
    end
    <<~SQL.squish
      (NOT packages.registered AND #{UNRESOLVED_SOURCE} #{candidate} AND EXISTS (
        SELECT FROM jsonb_array_elements(
          CASE WHEN #{UNRESOLVED_SOURCE} THEN packages.catalog_metadata #> '{source_authority,claims}' END
        ) AS claim
        WHERE lower(claim->>'name') = #{normalized} AND claim->>'revision' ~ '^[a-f0-9]{40}$'
      ))
    SQL
  end

  def self.call(scope, query, shallow:, sorted:, runtime: nil, filtered: false)
    return identity(scope, query) if explicit_identity?(query)
    return scope.none if RuntimeManual.malformed_qualification?(query)

    connection = Package.connection
    token = query.downcase.delete_suffix(".jl")
    normalized = connection.quote(token)
    exact = "lower(packages.name) = #{normalized}"
    if (command = query.downcase.match(/\Aapp:\s*([a-z0-9_][a-z0-9_.-]*)\z/))
      names = connection.quote([command[1]].to_json)
      return scope.where("packages.catalog_metadata->'pkg_app_names' @> #{names}::jsonb")
        .select("packages.*", "'Declared Pkg app executable' AS search_reason").order(:id)
    end
    if !sorted && NAME_OR_SLUG.match?(token)
      matches = identity(scope, query)
      return matches if matches.exists?
    end
    claim = "false"
    if NAME_OR_SLUG.match?(token)
      claim = disputed_claim_match(token)
      claims = scope.where(claim)
      if !sorted && claims.exists?
        return claims.select("packages.*", "'Exact disputed source claim' AS search_reason").order(:id)
      end
      claim = "false" unless sorted
    end
    alias_match = permalink_match(token)
    publisher_match = NAME_OR_SLUG.match?(token) ? publisher_alias_match(token) : "false"

    manual_match = "false"
    manual_query = RuntimeManual.task_symbol(query) || query.delete_suffix(".jl")
    if !shallow && !runtime && manual_query.include?(".")
      manual_uuid = scope.merge(Package.with_stdlib_symbol(manual_query)).pick(:uuid)
      if manual_uuid
        manual_match = "packages.uuid = #{connection.quote(manual_uuid)}"
        original = connection.quote(manual_query)
        scope = scope.select("packages.*", "CASE WHEN #{manual_match} THEN #{original} END AS stdlib_symbol_key")
      end
    end

    terms = "plainto_tsquery('english', #{connection.quote(token)})"
    description = "to_tsvector('english', coalesce(packages.description, '')) @@ #{terms}"
    component_match = if token.match?(/\A[\p{L}][\p{L}\p{N}]{1,62}\z/)
      "#{NAME_COMPONENTS} @> ARRAY[#{normalized}]"
    else
      "false"
    end
    # Keep the indexed README scan independent of name-prefix and typo predicates.
    text_match = "packages.id IN (SELECT packages.id FROM packages WHERE #{VECTOR} @@ #{terms})"
    name_prefix = "false"
    typo = "false"
    similarity = "0"
    if token.match?(/\A[\p{L}][\p{L}\p{N}_]{2,62}\z/)
      name_prefix = "lower(packages.name) LIKE #{connection.quote(Package.sanitize_sql_like(token) + "%")}"
      similarity = "similarity(lower(packages.name), #{normalized})"
      unless shallow
        typo = "(lower(packages.name) % #{normalized} AND #{similarity} >= 0.45 " \
                "AND abs(char_length(packages.name) - #{token.length}) <= 2)"
      end
    end

    unsupported_task = !filtered && EvidencePassage.unsupported_task?(query)
    passages = if !shallow && (token.match?(/\s/) || token.match?(/[.!@]/))
      evidence_candidates(scope, query, runtime: runtime, abstain: unsupported_task)
    else
      []
    end
    evidence_match = "false"
    source_match = "false"
    if passages.any?
      passages = EvidencePassage.prefer_concrete_examples(passages, token)
      ids = passages.map { |passage| connection.quote(passage.package_uuid) }
      evidence_match = "packages.uuid IN (#{ids.join(", ")})"
      source_ids = passages.select(&:source_only?).map { |passage| connection.quote(passage.package_uuid) }
      source_match = "packages.uuid IN (#{source_ids.join(", ")})" if source_ids.any?
      passage_cases = passages.map { |entry| "WHEN #{connection.quote(entry.package_uuid)} THEN #{connection.quote(entry.id)}" }
      scope = scope.select("packages.*", "CASE packages.uuid #{passage_cases.join(" ")} END AS search_passage_id")
    end
    symbol = manual_uuid || EvidencePassage::QUALIFIED_SYMBOL.match?(token) ||
      (token.match?(/\A[\p{L}\p{N}_.!@]+\z/) && token.match?(/[.!@]/))
    if !shallow
      # For an exact operation described in prose, a metadata mention alone
      # cannot establish the requested precision.
      exact_operation = token.match?(/\A\p{L}+\s.+\b(?:as an? exact|exactly as)\b/)
      matches = if EvidencePassage::POINT_DISTANCE_TASK.match?(query) || unsupported_task || exact_operation
        scope.where(evidence_match)
      elsif symbol && (passages.any? || manual_uuid)
        scope.where("#{evidence_match} OR #{manual_match}")
      else
        predicates = [exact, claim, alias_match, publisher_match, name_prefix, component_match,
                      typo, "#{VECTOR} @@ #{terms}", evidence_match]
        if NAME_OR_SLUG.match?(token)
          join_matching_ids(scope, predicates)
        else
          scope.where("#{exact} OR #{claim} OR #{alias_match} OR #{publisher_match} OR #{name_prefix} OR #{component_match} OR #{typo} OR #{text_match} OR #{evidence_match}")
        end
      end
    end
    if shallow
      narrow = Package.shallow_search(query).reorder(nil).select(:id)
      matches = join_matching_ids(scope, [exact, claim, alias_match, publisher_match, component_match],
                                  extra_sources: [narrow.to_sql])
    end
    reason = <<~SQL.squish
      CASE WHEN #{exact} THEN 'Exact name'
           WHEN #{claim} THEN 'Exact disputed source claim'
           WHEN #{publisher_match} THEN 'Verified publisher name'
           WHEN #{alias_match} THEN 'Package permalink'
           WHEN #{name_prefix} THEN 'Name prefix'
           WHEN #{manual_match} THEN 'Official Julia manual'
           WHEN #{source_match} THEN 'Pinned publisher source'
           WHEN #{evidence_match} THEN 'Pinned release evidence'
           WHEN #{component_match} THEN 'Name component'
           WHEN #{description} THEN 'Description match'
           WHEN #{typo} THEN 'Similar name'
           ELSE #{shallow ? "'Name or description'" : "'Package text match'"} END
    SQL
    matches = matches.select("packages.*", "#{reason} AS search_reason")
    return matches.order("packages.id") if sorted

    adjacent_match = "false"
    if !shallow && token.match?(/\A[a-z][a-z0-9_]{5,62}\z/)
      swaps = adjacent_names(token)
      corrections = scope.where(registered: true).where("lower(packages.name) IN (?)", swaps)
        .reorder(nil).limit(2).pluck(:id) unless swaps.empty?
      if corrections&.one?
        adjacent_match = "packages.id = #{connection.quote(corrections.first)} AND #{typo}"
      end
    end

    rank = shallow ? "0" : "ts_rank_cd(packages.catalog_rank_vector, #{terms}, 32)"
    evidence_first = symbol || !EvidencePassage.reviewed_task_ids(token).empty? ||
      EvidencePassage.task_query(token) || EvidencePassage.task_concepts(token).size >= 2 ||
      EvidencePassage::TASK_VERB.match?(token) || EvidencePassage.writer_search_format(token) ||
      token.match?(/\bstiff (?:odes?|differential equations?)\b|\A(?:read|load|open) \S+ .*\bmissing values?\b/)
    passage_order = if passages.any?
      positions = passages.each_with_index.map { |entry, index| "WHEN #{connection.quote(entry.package_uuid)} THEN #{index}" }
      "CASE packages.uuid #{positions.join(" ")} END,"
    end
    matches.order(Arel.sql(<<~SQL.squish))
      CASE WHEN #{manual_match} THEN -1
           WHEN #{exact} THEN 0
           WHEN #{adjacent_match} THEN 0
           WHEN #{typo} AND (#{similarity}) >= 0.60 THEN 0
           WHEN #{name_prefix} THEN 1
           WHEN #{component_match} THEN 2
           WHEN #{evidence_match} THEN #{evidence_first ? 3 : 4}
           WHEN #{description} THEN #{evidence_first ? 4 : 3}
           WHEN #{typo} THEN 5 ELSE 6 END,
      #{passage_order}
      CASE WHEN #{adjacent_match} THEN 0 ELSE 1 END,
      (#{similarity} + #{rank}) DESC, packages.updated DESC NULLS LAST, packages.id
    SQL
  end
  def self.named_evidence_packages(scope, query)
    # JSON Lines is a format name. Keep the requested Tables workflow across package owners.
    return [] if EvidencePassage::REVIEWED_TASKS.fetch("json_lines_table").all? { |pattern| pattern.match?(query) }

    name = query[/\A(?:read|write|load|open) (?:an? )?([A-Z][A-Za-z0-9_]{2,62})(?= )/i, 1]
    return [] unless name&.match?(/\A[A-Z]/) && !query.match?(/\b(?:alternatives?|compare|versus|vs\.?|or)\b/i)
    return [] if name.casecmp?("NetCDF") && query.match?(/\bcalendar\b/i)

    scope.where(registered: true).where("lower(packages.name) = ?", name.downcase)
      .where.not(uuid: nil).distinct.limit(5).pluck(:uuid)
  end

  def self.evidence_candidates(scope, query, runtime: nil, abstain: false)
    return [] if abstain

    uuids = named_evidence_packages(scope, query)
    reviewed = EvidencePassage.reviewed_task(query, version: nil, packages: scope.reorder(nil), runtime: runtime)
    return reviewed if reviewed.any? || EvidencePassage::POINT_DISTANCE_TASK.match?(query)

    if uuids.any?
      matches = EvidencePassage.search(query, packages: scope.where(uuid: uuids), package_uuids: uuids,
                                       distinct_packages: true, runtime: runtime).limit(5).to_a
      return matches if matches.any?
    end
    EvidencePassage.search(query, packages: scope, distinct_packages: true, runtime: runtime).limit(15).to_a
  end
end
