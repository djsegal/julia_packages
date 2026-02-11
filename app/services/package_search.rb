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
           WHEN #{exact} AND packages.uuid IS NOT NULL THEN 3
           WHEN packages.uuid IS NOT NULL THEN 4
           WHEN #{exact} THEN 5 ELSE 6 END
    SQL
    matches.select("packages.*", "#{priority} AS identity_priority",
                   "CASE WHEN #{exact} THEN 'Exact name' ELSE 'Package permalink' END AS search_reason")
      .order(Arel.sql("identity_priority, packages.id"))
  end

  def self.explicit_identity?(query)
    UUID.match?(query) || query.start_with?("/p/")
  end

  def self.call(scope, query, shallow:, sorted:)
    return identity(scope, query) if explicit_identity?(query)

    connection = Package.connection
    token = query.downcase.delete_suffix(".jl")
    normalized = connection.quote(token)
    exact = "lower(packages.name) = #{normalized}"
    if !sorted && NAME_OR_SLUG.match?(token)
      matches = identity(scope, query)
      return matches if matches.exists?
    end
    alias_match = permalink_match(token)

    manual_match = "false"
    if !shallow && (qualified = token.match(/\A([a-z][a-z0-9_]*)\.[a-z][a-z0-9_]*!?\z/))
      manual_uuid = scope.where("lower(packages.name) = ? AND packages.catalog_metadata->'stdlib'->'symbols'->? IS NOT NULL",
                                qualified[1], token).pick(:uuid)
      if manual_uuid
        manual_match = "packages.uuid = #{connection.quote(manual_uuid)}"
        scope = scope.select("packages.*", "CASE WHEN #{manual_match} THEN #{normalized} END AS stdlib_symbol_key")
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
      EvidencePassage.search(query).limit(120).to_a.uniq(&:package_uuid).first(15)
    else
      []
    end
    evidence_match = "false"
    if passages.any?
      ids = passages.map { |passage| connection.quote(passage.package_uuid) }
      evidence_match = "packages.uuid IN (#{ids.join(", ")})"
      passage_cases = passages.map { |entry| "WHEN #{connection.quote(entry.package_uuid)} THEN #{connection.quote(entry.id)}" }
      scope = scope.select("packages.*", "CASE packages.uuid #{passage_cases.join(" ")} END AS search_passage_id")
    end
    symbol = token.match?(/\A[\p{L}\p{N}_.!@]+\z/) && token.match?(/[.!@]/)
    if !shallow
      matches = if symbol && (passages.any? || manual_uuid)
        scope.where("#{evidence_match} OR #{manual_match}")
      else
        scope.where("#{exact} OR #{alias_match} OR #{name_prefix} OR #{typo} OR #{text_match} OR #{evidence_match}")
      end
    end
    if shallow
      narrow = Package.shallow_search(query).reorder(nil).select(:id)
      matches = scope.where(exact).or(scope.where(alias_match)).or(scope.where(id: narrow))
    end
    reason = <<~SQL.squish
      CASE WHEN #{exact} THEN 'Exact name'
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
    evidence_first = symbol || EvidencePassage.task_query(token) ||
      token.match?(/\bstiff (?:odes?|differential equations?)\b|\A(?:read|load|open) \S+ .*\bmissing values?\b/)
    passage_order = if passages.any?
      positions = passages.each_with_index.map { |entry, index| "WHEN #{connection.quote(entry.package_uuid)} THEN #{index}" }
      "CASE packages.uuid #{positions.join(" ")} END,"
    end
    matches.order(Arel.sql(<<~SQL.squish))
      CASE WHEN #{manual_match} THEN -1
           WHEN #{typo} AND (#{similarity}) >= 0.60 THEN 0
           WHEN #{name_prefix} THEN 1
           WHEN #{evidence_match} THEN #{evidence_first ? 2 : 3}
           WHEN #{description} THEN #{evidence_first ? 3 : 2}
           WHEN #{typo} THEN 4 ELSE 5 END,
      #{passage_order}
      (#{similarity} + #{rank}) DESC, packages.updated DESC NULLS LAST, packages.id
    SQL
  end
end
