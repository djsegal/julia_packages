require "net/http"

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

  def self.reviewed_subjects(token)
    Label.joins(:category).where.not(catalog_evidence: nil)
      .where("to_tsvector('english', categories.name) @@ plainto_tsquery('english', ?)", token)
  end

  def self.reviewed_subject_match(token)
    "packages.id IN (#{reviewed_subjects(token).select(:package_id).to_sql})"
  end

  def self.field_match(field, terms)
    "packages.#{field}_vector @@ #{terms}"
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

  def self.call(scope, query, shallow:, sorted:, runtime: nil, filtered: false, result_limit: nil)
    search = lambda do |preference = nil|
      ranked_search(scope, query, shallow: shallow, sorted: sorted, runtime: runtime, filtered: filtered,
                    preference: preference)
    end
    if ENV["JULIAPACKAGES_TASK_RANKING"] == "1" && !shallow && !sorted && !runtime && !filtered &&
        semantic_port(query).blank? &&
        query.match?(/\p{L}\s+\p{L}/) && !query.match?(/[.!`@]/) &&
        Rails.application.config.action_controller.perform_caching && CatalogCacheVersion.read
      return cached_prose(scope, query, result_limit: result_limit, &search)
    end

    search.call
  end

  def self.cached_prose(scope, query, result_limit: nil)
    rows = PackagePassageCache.fetch("ordered-prose-v2-#{result_limit}", scope, query) do
      preference = {}
      relation = yield(preference)
      columns = %w[reason passage_id].map do |name|
        Arel.sql(relation.select_values.grep(/ AS search_#{name}\z/).last || "NULL")
      end
      relation = relation.limit(result_limit) if result_limit
      rows = relation.pluck(Arel.sql("packages.id"), *columns, :uuid)
      if (phrases = preference[:phrases])
        # Exact phrases can introduce owners outside the lexical window. Fetch only
        # those missing owners, without evaluating the lexical search a second time.
        leading = rows.first(2).map(&:last).compact
        missing = phrases.keys - rows.map(&:last)
        scope.where(uuid: missing).pluck(:id, :uuid).each do |id, uuid|
          rows << [id, "Pinned release evidence", phrases.fetch(uuid), uuid]
        end
        preferred = (leading + phrases.keys).uniq
        rows = rows.each_with_index.sort_by { |row, index| [preferred.index(row.last) || preferred.size, index] }.map(&:first)
        rows = rows.first(result_limit) if result_limit
      end
      rows.map { |row| row.first(3) }
    end
    return scope.none if rows.empty?

    ids, reasons, passages = rows.transpose
    connection = Package.connection
    reasons = reasons.map { |reason| connection.quote(reason) }.join(", ")
    passages = passages.map { |passage| connection.quote(passage) }.join(", ")
    scope.joins(<<~SQL.squish)
      INNER JOIN unnest(ARRAY[#{ids.join(', ')}]::bigint[], ARRAY[#{reasons}]::text[],
        ARRAY[#{passages}]::text[]) WITH ORDINALITY AS ranked(id, reason, passage_id, position)
      ON ranked.id = packages.id
    SQL
      .select("packages.*", "ranked.reason AS search_reason", "ranked.passage_id AS search_passage_id")
      .reorder(Arel.sql("ranked.position"))
  end

  def self.ranked_search(scope, query, shallow:, sorted:, runtime:, filtered:, preference: nil)
    return identity(scope, query) if explicit_identity?(query)
    return scope.none if RuntimeManual.malformed_qualification?(query)

    if !shallow && (expression = PackageTaskSearch::EXPLICIT_REFERENCE.match(query))
      query = expression[:binding]
    end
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
    name = field_match("name", terms)
    description = field_match("description", terms)
    subject = reviewed_subject_match(token)
    component_match = if token.match?(/\A[\p{L}][\p{L}\p{N}]{1,62}\z/)
      "#{NAME_COMPONENTS} @> ARRAY[#{normalized}]"
    else
      "false"
    end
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

    adjacent_match = "false"
    if !shallow && !sorted && token.match?(/\A[a-z][a-z0-9_]{3,62}\z/)
      swaps = adjacent_names(token)
      corrections = scope.where(registered: true).where("lower(packages.name) IN (?)", swaps)
        .reorder(nil).limit(2).pluck(:id) unless swaps.empty?
      if corrections&.one?
        adjacent_match = "packages.id = #{connection.quote(corrections.first)}"
      end
    end

    unsupported_task = !filtered && EvidencePassage.unsupported_task?(query)
    if ENV["JULIAPACKAGES_TASK_RANKING"] == "1" &&
        !shallow && !sorted && !runtime && !expression && !unsupported_task &&
        (EvidencePassage.reviewed_task_ids(token).empty? ||
          (EvidencePassage.short_topic?(token) &&
           EvidencePassage.reviewed_task(token, version: nil, packages: scope.reorder(nil)).empty?)) &&
        !EvidencePassage.task_query(token) && !EvidencePassage.writer_search_format(token) &&
        !EvidencePassage::POINT_DISTANCE_TASK.match?(query) &&
        !token.match?(/\b(?:as an? exact|exactly as)\b/) &&
        named_evidence_packages(scope, query).empty?
      ranked = PackageTaskRanking.search(scope, query, port: (semantic_port(query) unless filtered))
      return ranked if ranked
    end
    passages = if !shallow && !unsupported_task && token.match?(/[\s.!@]/)
      rows = PackagePassageCache.fetch("deep", scope, query, runtime: runtime) do
        candidates = evidence_candidates(scope, query, runtime: runtime)
        candidates = EvidencePassage.prefer_concrete_examples(candidates, token) if candidates.any?
        candidates.map(&:attributes)
      end
      rows.map { |attributes| EvidencePassage.instantiate(attributes) }
    else
      []
    end
    evidence_match = "false"
    source_match = "false"
    passage_cases = []
    if passages.any?
      ids = passages.map { |passage| connection.quote(passage.package_uuid) }
      evidence_match = "packages.uuid IN (#{ids.join(", ")})"
      source_ids = passages.select(&:source_only?).map { |passage| connection.quote(passage.package_uuid) }
      source_match = "packages.uuid IN (#{source_ids.join(", ")})" if source_ids.any?
      passage_cases = passages.map { |entry| "WHEN #{connection.quote(entry.package_uuid)} THEN #{connection.quote(entry.id)}" }
    end
    symbol = manual_uuid || EvidencePassage::QUALIFIED_SYMBOL.match?(token) ||
      (token.match?(/\A[\p{L}\p{N}_.!@]+\z/) && token.match?(/[.!@]/))
    exact_operation = token.match?(/\A\p{L}+\s.+\b(?:as an? exact|exactly as)\b/)
    reviewed_ids = if !shallow && !sorted && !symbol && !unsupported_task && !exact_operation &&
        EvidencePassage.reviewed_task_ids(token).empty? && !EvidencePassage.task_query(token) &&
        EvidencePassage.task_concepts(token).size < 2 && !EvidencePassage.writer_search_format(token) &&
        !EvidencePassage::POINT_DISTANCE_TASK.match?(query)
      PackageTaskSearch.reviewed_ids(scope, query)
    else
      []
    end
    capability = PackageTaskSearch.match(reviewed_ids)
    if !shallow
      # For an exact operation described in prose, a metadata mention alone
      # cannot establish the requested precision.
      matches = if EvidencePassage::POINT_DISTANCE_TASK.match?(query) || unsupported_task || exact_operation
        scope.where(evidence_match)
      elsif symbol && (passages.any? || manual_uuid)
        scope.where("#{evidence_match} OR #{manual_match}")
      else
        predicates = [exact, claim, alias_match, publisher_match, name_prefix, component_match,
                      typo, adjacent_match, "#{VECTOR} @@ #{terms}", evidence_match, subject, capability]
        # Keep each candidate source eligible for its own index, including on prose queries.
        join_matching_ids(scope, predicates)
      end
    end
    if shallow
      narrow = Package.shallow_search(query).reorder(nil).select(:id)
      matches = join_matching_ids(scope, [exact, claim, alias_match, publisher_match, component_match, subject],
                                  extra_sources: [narrow.to_sql])
    end
    reason = <<~SQL.squish
      CASE WHEN #{exact} THEN 'Exact name'
           WHEN #{claim} THEN 'Exact disputed source claim'
           WHEN #{publisher_match} THEN 'Verified publisher name'
           WHEN #{alias_match} THEN 'Package permalink'
           WHEN #{name_prefix} THEN 'Name prefix'
           WHEN #{component_match} THEN 'Name component'
           WHEN #{name} THEN 'Name match'
           WHEN #{manual_match} THEN 'Official Julia manual'
           WHEN #{source_match} THEN 'Pinned publisher source'
           WHEN #{evidence_match} THEN 'Pinned release evidence'
           WHEN #{description} THEN 'Description match'
           WHEN #{subject} THEN 'Reviewed subject'
           WHEN #{capability} THEN 'Reviewed capability'
           WHEN #{adjacent_match} OR #{typo} THEN 'Similar name'
           ELSE #{shallow ? "'Name or description'" : "'Package text match'"} END
    SQL
    if sorted
      return with_search_evidence(matches, reason, passage_cases).order("packages.id")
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
    education = "WHEN #{PackageTaskSearch::DESCRIPTION} THEN 8" if PackageTaskSearch.demote?(query)
    reviewed_order = if reviewed_ids.any?
      positions = reviewed_ids.each_with_index.map { |id, index| "WHEN #{connection.quote(id)} THEN #{index}" }
      "CASE packages.id #{positions.join(' ')} END,"
    end
    order = Arel.sql(<<~SQL.squish)
      CASE WHEN #{manual_match} THEN -1
           WHEN #{exact} THEN 0
           WHEN #{adjacent_match} THEN 0
           WHEN #{typo} AND (#{similarity}) >= 0.60 THEN 0
           WHEN #{name_prefix} THEN 1
           WHEN #{component_match} OR #{name} THEN 2
           #{education}
           WHEN #{capability} THEN 3
           WHEN #{evidence_match} THEN #{evidence_first ? 3 : 4}
           WHEN #{description} THEN #{evidence_first ? 4 : 3}
           WHEN #{typo} THEN 5
           WHEN #{subject} THEN 6 ELSE 7 END,
      #{reviewed_order}
      #{passage_order}
      CASE WHEN #{adjacent_match} THEN 0 ELSE 1 END,
      (#{similarity} + #{rank}) DESC, packages.updated DESC NULLS LAST, packages.id
    SQL
    port = semantic_port(query)
    if port.blank? && !shallow && !runtime && !symbol && !unsupported_task && !exact_operation &&
        EvidencePassage.short_topic?(token) && EvidencePassage.reviewed_task_ids(token).empty?
      phrase_passages = PackagePassageCache.fetch("release-phrase", scope, query) do
        EvidencePassage.release_phrase_candidates(query, scope).limit(3).pluck(:package_uuid, :id)
      end
      if phrase_passages.any?
        exact_uuids = phrase_passages.map { |uuid, _| connection.quote(uuid) }
        if preference
          deferred = { phrases: phrase_passages.to_h }
        else
          lexical_ids = matches.reselect("packages.id").reorder(nil)
          leading = matches.order(order).limit(2).pluck(:uuid)
          preferred = (leading.compact.map { |uuid| connection.quote(uuid) } + exact_uuids).uniq
          positions = preferred.each_with_index.map { |uuid, index| "WHEN #{uuid} THEN #{index}" }
          order = [Arel.sql("CASE packages.uuid #{positions.join(' ')} END"), order]
          matches = scope.where("packages.id IN (#{lexical_ids.to_sql}) OR packages.uuid IN (#{exact_uuids.join(', ')})")
        end
        reason = "CASE WHEN packages.uuid IN (#{exact_uuids.join(', ')}) THEN 'Pinned release evidence' ELSE (#{reason}) END"
        passage_cases = phrase_passages.map { |uuid, id| "WHEN #{connection.quote(uuid)} THEN #{connection.quote(id)}" } + passage_cases
      end
    end
    if port.present? && !shallow && !filtered && !runtime && !symbol && !unsupported_task &&
        !exact_operation && !EvidencePassage::POINT_DISTANCE_TASK.match?(query) && query.match?(/\p{L}.*\s+\p{L}/)
      if (fusion = fuse_task(scope, matches, order, query, port))
        matches, preferred, semantic_passages = fusion
        positions = preferred.each_with_index.map { |id, index| "WHEN #{id} THEN #{index}" }
        order = [Arel.sql("CASE packages.id #{positions.join(' ')} END"), order]
        semantic_ids = semantic_passages.keys - passages.map(&:package_uuid)
        if semantic_ids.any?
          ids = semantic_ids.map { |uuid| connection.quote(uuid) }.join(", ")
          reason = "CASE WHEN packages.uuid IN (#{ids}) THEN 'Semantic release evidence' ELSE (#{reason}) END"
        end
        passage_cases += semantic_passages.map { |uuid, id| "WHEN #{connection.quote(uuid)} THEN #{connection.quote(id)}" }
      end
    end
    if expression && !matches.exists?
      owner = expression[:binding].split(".", 2).first
      return identity(scope, owner)
    end
    preference&.merge!(deferred) if deferred
    with_search_evidence(matches, reason, passage_cases).order(*order)
  end

  def self.with_search_evidence(matches, reason, passage_cases)
    matches = matches.select("packages.*", "#{reason} AS search_reason")
    return matches if passage_cases.empty?

    matches.select("CASE packages.uuid #{passage_cases.join(' ')} END AS search_passage_id")
  end

  def self.fuse_task(scope, matches, order, query, port)
    lexical = matches.order(order).limit(20).pluck("packages.id")

    semantic, packages = semantic_matches(scope, query, port)
    return if semantic.empty?

    scores = Hash.new(0.0)
    [lexical, semantic.keys.map { |uuid| packages.fetch(uuid) }].each do |ranking|
      ranking.each_with_index { |id, index| scores[id] += 1.0 / (61 + index) }
    end
    preferred = scores.keys.sort_by.with_index { |id, index| [-scores[id], index] }
    return if preferred.empty?

    combined = if lexical.empty?
      scope.where(packages: { id: preferred })
    else
      lexical_ids = matches.reselect("packages.id").reorder(nil)
      scope.where(packages: { id: lexical_ids }).or(scope.where(packages: { id: preferred }))
    end
    [combined, preferred, semantic]
  end

  def self.semantic_port(query)
    # Short topics and file formats depend on exact lexical evidence.
    ENV["JULIAPACKAGES_SEMANTIC_PORT"] if ENV["JULIAPACKAGES_TASK_RANKING"] != "1" || PackageTaskSearch.task?(query)
  end

  def self.semantic_matches(scope, query, port)
    candidates = semantic_candidates(query, port)
    return [{}, {}] if candidates.empty?

    passages = EvidencePassage.release_scope(scope, nil).where(id: candidates)
      .pluck(:id, :package_uuid).to_h
    packages = scope.where(uuid: passages.values).pluck(:uuid, :id).to_h
    semantic = {}
    candidates.each do |passage_id|
      uuid = passages[passage_id]
      semantic[uuid] ||= passage_id if packages.key?(uuid)
    end
    [semantic, packages]
  end

  def self.semantic_candidates(query, port)
    data = ENV.fetch("JULIAPACKAGES_DATA") { Rails.root.join("data").to_s }
    receipt = File.join(data, "maintenance", "catalog-refresh.json")
    snapshot = JSON.parse(File.read(receipt)).fetch("catalog_sha256")
    return [] unless snapshot.is_a?(String) && snapshot.match?(/\A[a-f0-9]{64}\z/)

    path = "/#{snapshot}?#{URI.encode_www_form(q: query)}"
    response = Net::HTTP.start("127.0.0.1", Integer(port), nil, open_timeout: 0.2, read_timeout: 8,
                               max_retries: 0) { |http| http.get(path) }
    return [] unless response.is_a?(Net::HTTPOK) && JSON.parse(File.read(receipt))["catalog_sha256"] == snapshot

    rows = JSON.parse(response.body)
    return [] unless rows.is_a?(Array) && rows.size <= 20

    rows.filter_map do |row|
      id = row["passage_id"] if row.is_a?(Hash)
      id if id.is_a?(String) && id.match?(/\A[a-f0-9]{64}\z/)
    end.uniq
  rescue SystemCallError, IOError, Timeout::Error, Net::ProtocolError, JSON::ParserError, KeyError, ArgumentError, TypeError
    []
  end
  def self.short_named_task(query)
    query[/\A(?:read|write) (?:an? )?([a-z][a-z0-9_]{2,62})(?:\.jl)?\z/i, 1]
  end

  def self.named_evidence_packages(scope, query, short_name: nil)
    # JSON Lines is a format name. Keep the requested Tables workflow across package owners.
    return [] if EvidencePassage::REVIEWED_TASKS.fetch("json_lines_table").all? { |pattern| pattern.match?(query) }

    name = short_name || query[/\A(?i:read|write|load|open) (?i:an? )?([A-Z][A-Za-z0-9_]{2,62})(?= )/, 1]
    return [] unless name && !query.match?(/\b(?:alternatives?|compare|versus|vs\.?|or)\b/i)
    return [] if name.casecmp?("NetCDF") && query.match?(/\bcalendar\b/i)

    scope.where(registered: true).where("lower(packages.name) = ?", name.downcase)
      .where.not(uuid: nil).distinct.limit(5).pluck(:uuid)
  end

  def self.evidence_candidates(scope, query, runtime: nil)
    short_name = short_named_task(query)
    uuids = named_evidence_packages(scope, query, short_name: short_name)
    reviewed = EvidencePassage.reviewed_task(query, version: nil, packages: scope.reorder(nil), runtime: runtime)
    return reviewed if reviewed.any? || EvidencePassage::POINT_DISTANCE_TASK.match?(query)

    evidence_query = short_name ? query.sub(/\.jl\z/i, "") : query
    preferred = if uuids.any?
      EvidencePassage.search(evidence_query, packages: scope.where(uuid: uuids), package_uuids: uuids,
                             distinct_packages: true, runtime: runtime).limit(5).to_a
    else
      []
    end
    return preferred if preferred.any? && !short_name

    query = evidence_query if preferred.any?
    broader = EvidencePassage.search(query, packages: scope, distinct_packages: true, runtime: runtime).limit(15).to_a
    release_matches = (preferred + broader).uniq(&:package_uuid).first(15)
    return release_matches if runtime || !query.match?(/\p{L}.*\s+\p{L}/)

    readmes = EvidencePassage.search_publisher_readmes(query, scope, distinct_packages: true).limit(5).to_a
    leading_releases = release_matches.first(5)
    if preferred.empty? && readmes.any? && query.scan(/[\p{L}\p{N}]+/).length.between?(2, 5)
      candidates = leading_releases + readmes
      phrase_ids = EvidencePassage.where(id: candidates.map(&:id))
        .where("excerpt_vector @@ phraseto_tsquery('english', ?)", query).pluck(:id)
      unless leading_releases.any? { |passage| phrase_ids.include?(passage.id) }
        if (exact_readme = readmes.find { |passage| phrase_ids.include?(passage.id) })
          readmes.delete(exact_readme)
          return [exact_readme, *leading_releases, *readmes, *release_matches.drop(5)]
        end
      end
    end
    leading_releases + readmes + release_matches.drop(5)
  end
end
