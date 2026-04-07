class PackageSearch
  # Keep the qualified expression equivalent to the GIN index in IndexCatalogSearch.
  VECTOR = <<~SQL.squish.freeze
    (setweight(to_tsvector('english', coalesce(packages.name, '')), 'A') ||
     setweight(to_tsvector('english', coalesce(packages.description, '')), 'B') ||
     setweight(to_tsvector('english', regexp_replace(left(coalesce(packages.search, ''), 65536), '[^[:space:]]{128}[^[:space:]]*', ' ', 'g')), 'D'))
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

  def self.identity(scope, query)
    if UUID.match?(query)
      return scope.where(packages: { uuid: query.downcase }).select("packages.*", "'UUID match' AS search_reason")
    end

    token = query.downcase
    if token.start_with?("/p/")
      record = Package.find_permalink(token.delete_prefix("/p/"))
      return scope.where(packages: { id: record&.id }).select("packages.*", "'Package permalink' AS search_reason")
    end

    token = token.delete_suffix(".jl")
    return scope.none unless NAME_OR_SLUG.match?(token)

    connection = Package.connection
    exact = "lower(packages.name) = #{connection.quote(token)}"
    alias_match = permalink_match(token)
    matches = scope.where("#{exact} OR #{alias_match}")
    canonical = "packages.catalog_metadata @> #{connection.quote(GENERAL)}::jsonb"
    priority = <<~SQL.squish
      CASE WHEN #{exact} AND #{STDLIB} THEN 0
           WHEN #{exact} AND #{canonical} THEN 1
           WHEN #{exact} AND packages.uuid IS NOT NULL AND packages.registered THEN 2
           WHEN #{exact} AND #{UNRESOLVED_SOURCE} THEN 4
           WHEN #{exact} AND packages.uuid IS NOT NULL THEN 3
           WHEN packages.uuid IS NOT NULL THEN 4
           WHEN #{exact} THEN 5 ELSE 6 END
    SQL
    matches.select("packages.*", "#{priority} AS identity_priority",
                   "CASE WHEN #{exact} AND #{UNRESOLVED_SOURCE} THEN 'Exact disputed package name' " \
                   "WHEN #{exact} THEN 'Exact name' ELSE 'Package permalink' END AS search_reason")
      .order(Arel.sql("identity_priority, packages.id"))
  end

  def self.explicit_identity?(query)
    UUID.match?(query) || query.start_with?("/p/")
  end

  def self.call(scope, query, shallow:, sorted:)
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
      claim = <<~SQL.squish
        NOT packages.registered AND #{UNRESOLVED_SOURCE}
        AND EXISTS (
          SELECT FROM jsonb_array_elements(packages.catalog_metadata #> '{source_authority,claims}') AS claim
          WHERE lower(claim->>'name') = #{normalized} AND claim->>'revision' ~ '^[a-f0-9]{40}$'
        )
      SQL
      claims = scope.where(claim)
      if !sorted && claims.exists?
        return claims.select("packages.*", "'Exact disputed source claim' AS search_reason").order(:id)
      end
    end
    alias_match = permalink_match(token)

    manual_match = "false"
    if !shallow && token.include?(".")
      manual_uuid = scope.merge(Package.with_stdlib_symbol(token)).pick(:uuid)
      if manual_uuid
        manual_match = "packages.uuid = #{connection.quote(manual_uuid)}"
        original = connection.quote(query.delete_suffix(".jl"))
        scope = scope.select("packages.*", "CASE WHEN #{manual_match} THEN #{original} END AS stdlib_symbol_key")
      end
    end

    terms = "plainto_tsquery('english', #{connection.quote(token)})"
    description = "to_tsvector('english', coalesce(packages.description, '')) @@ #{terms}"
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

    passages = if !shallow && (token.match?(/\s/) || token.match?(/[.!@]/))
      evidence_candidates(scope, query)
    else
      []
    end
    evidence_match = "false"
    if passages.any?
      passages = EvidencePassage.prefer_concrete_examples(passages, token)
      ids = passages.map { |passage| connection.quote(passage.package_uuid) }
      evidence_match = "packages.uuid IN (#{ids.join(", ")})"
      passage_cases = passages.map { |entry| "WHEN #{connection.quote(entry.package_uuid)} THEN #{connection.quote(entry.id)}" }
      scope = scope.select("packages.*", "CASE packages.uuid #{passage_cases.join(" ")} END AS search_passage_id")
    end
    symbol = manual_uuid || EvidencePassage::QUALIFIED_SYMBOL.match?(token) ||
      (token.match?(/\A[\p{L}\p{N}_.!@]+\z/) && token.match?(/[.!@]/))
    if !shallow
      matches = if symbol && (passages.any? || manual_uuid)
        scope.where("#{evidence_match} OR #{manual_match}")
      else
        scope.where("#{exact} OR #{claim} OR #{alias_match} OR #{name_prefix} OR #{typo} OR #{text_match} OR #{evidence_match}")
      end
    end
    if shallow
      narrow = Package.shallow_search(query).reorder(nil).select(:id)
      matches = scope.where(exact).or(scope.where(claim)).or(scope.where(alias_match)).or(scope.where(id: narrow))
    end
    reason = <<~SQL.squish
      CASE WHEN #{exact} THEN 'Exact name'
           WHEN #{claim} THEN 'Exact disputed source claim'
           WHEN #{alias_match} THEN 'Package permalink'
           WHEN #{name_prefix} THEN 'Name prefix'
           WHEN #{manual_match} THEN 'Official Julia manual'
           WHEN #{evidence_match} THEN 'Pinned release evidence'
           WHEN #{description} THEN 'Description match'
           WHEN #{typo} THEN 'Similar name'
           ELSE #{shallow ? "'Name or description'" : "'Package text match'"} END
    SQL
    matches = matches.select("packages.*", "#{reason} AS search_reason")
    return matches.order("packages.id") if sorted

    rank = shallow ? "0" : "ts_rank_cd(#{VECTOR}, #{terms}, 32)"
    evidence_first = symbol || EvidencePassage.task_query(token) || EvidencePassage.task_concepts(token).size >= 2 ||
      EvidencePassage::TASK_VERB.match?(token) ||
      token.match?(/\bstiff (?:odes?|differential equations?)\b|\A(?:read|load|open) \S+ .*\bmissing values?\b/)
    passage_order = if passages.any?
      positions = passages.each_with_index.map { |entry, index| "WHEN #{connection.quote(entry.package_uuid)} THEN #{index}" }
      "CASE packages.uuid #{positions.join(" ")} END,"
    end
    matches.order(Arel.sql(<<~SQL.squish))
      CASE WHEN #{manual_match} THEN -1
           WHEN #{exact} THEN 0
           WHEN #{typo} AND (#{similarity}) >= 0.60 THEN 0
           WHEN #{name_prefix} THEN 1
           WHEN #{evidence_match} THEN #{evidence_first ? 2 : 3}
           WHEN #{description} THEN #{evidence_first ? 3 : 2}
           WHEN #{typo} THEN 4 ELSE 5 END,
      #{passage_order}
      (#{similarity} + #{rank}) DESC, packages.updated DESC NULLS LAST, packages.id
    SQL
  end
  def self.named_evidence_packages(scope, query)
    name = query[/\A(?:read|write|load|open) (?:an? )?([A-Z][A-Za-z0-9_]{2,62})(?= )/i, 1]
    return [] unless name&.match?(/\A[A-Z]/) && !query.match?(/\b(?:alternatives?|compare|versus|vs\.?|or)\b/i)

    scope.where(registered: true).where("lower(packages.name) = ?", name.downcase)
      .where.not(uuid: nil).distinct.limit(5).pluck(:uuid)
  end

  def self.evidence_candidates(scope, query)
    uuids = named_evidence_packages(scope, query)
    if uuids.any?
      matches = EvidencePassage.search(query, packages: scope.where(uuid: uuids), package_uuids: uuids,
                                       distinct_packages: true).limit(5).to_a
      return matches if matches.any?
    end
    EvidencePassage.search(query, packages: scope, distinct_packages: true).limit(15).to_a
  end
end
