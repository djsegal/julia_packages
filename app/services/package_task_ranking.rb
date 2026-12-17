class PackageTaskRanking
  ALTERNATIVE = /\b(?:alternatives? to|instead of|rather than|besides|replac(?:e|ing))\s+([\p{L}][\p{L}\p{N}_]*)(?:\.jl)?\b/i
  METADATA = <<~SQL.squish.freeze
    setweight(to_tsvector('simple', coalesce(packages.name::text, '')), 'A') ||
    setweight(to_tsvector('simple', coalesce(packages.description::text, '')), 'B')
  SQL
  BOILERPLATE = %w[across anoth appli comput creat differ find gener get high julia larg librari
                   load long mani matrix need new number obtain onli open packag read relat
                   serv set small solut time us use value work write].to_set.freeze
  TECH_SHORT_TOKENS = %w[c r 2d 3d ip io].to_set.freeze
  QUERY_STOP_NAMES = %w[julia package packages file files time times data make use read write load and for with the from that this].to_set.freeze

  def self.search(scope, query, port: nil)
    return unless query.match?(/\p{L}\s+\p{L}/) && !query.match?(/[`@!]/)

    alternatives = ALTERNATIVE.match(query)
    return unless alternatives || PackageTaskSearch.task?(query) || EvidencePassage.short_topic?(query.downcase)

    rows = PackagePassageCache.fetch("task-ranking-v5", scope, query) { rank(scope, query, alternatives) }
    if port.present? && !alternatives
      rows = PackagePassageCache.fetch("task-fusion-v1-#{port}", scope, query) do
        dense, packages = PackageSearch.semantic_matches(scope, query, port)
        fuse_passages(rows, dense.map { |uuid, passage| [packages.fetch(uuid), passage] })
      end
    end
    return if rows.empty?

    ids = rows.map(&:first)
    passages = rows.filter_map { |id, passage| [id, passage] if passage }.to_h
    connection = Package.connection
    reasons = "CASE WHEN packages.id IN (#{passages.keys.join(', ')}) THEN 'Pinned release evidence' " \
      "ELSE 'Package purpose and capability' END" if passages.any?
    result = scope.where(id: ids).in_order_of(:id, ids, filter: false)
      .select("packages.*", "#{reasons || "'Package purpose and capability'"} AS search_reason")
    return result if passages.empty?

    cases = passages.map { |id, passage| "WHEN #{id} THEN #{connection.quote(passage)}" }
    result.select("CASE packages.id #{cases.join(' ')} END AS search_passage_id")
  end

  def self.fuse_passages(lexical, dense)
    return lexical if dense.empty?

    # Keep the strongest lexical results and reserve room for semantic matches.
    evidence = dense.to_h
    ids = (lexical.first(4) + dense.first(2) + lexical + dense).map(&:first).uniq
    evidence.merge!(lexical.to_h.compact)
    ids.map { |id| [id, evidence[id]] }
  end

  def self.specific_tasks(scope, query)
    connection = Package.connection
    words = connection.select_values(<<~SQL)
      SELECT unnest(tsvector_to_array(to_tsvector('english', #{connection.quote(query)})))
    SQL
    words = words.grep(/\A[a-z0-9_]{2,48}\z/) - %w[julia packag]
    short_tech = query.downcase.scan(/\b([a-z0-9]{1,2})\b/).flatten.select { |t| TECH_SHORT_TOKENS.include?(t) }
    words = (words + short_tech).uniq
    return unless words.size.between?(2, 18)

    scope = scope.except(:order, :limit, :offset, :select)
    name = "to_tsvector('english', array_to_string(#{PackageSearch::NAME_COMPONENTS}, ' '))"
    hits = words.map do |word|
      term = "to_tsquery('simple', #{connection.quote(word)})"
      if word.length <= 2
        # Uses existing GIN index index_packages_on_shallow_search (simple regconfig on name || description).
        scope.where("(#{METADATA}) @@ #{term}")
          .reselect("packages.id", "#{term} AS token", "true AS direct", "count(*) OVER () AS frequency").to_sql
      else
        scope.where("packages.catalog_rank_vector @@ #{term}")
          .reselect("packages.id", "#{term} AS token", "packages.description_vector @@ #{term} AS direct",
            "count(*) OVER () AS frequency").to_sql
      end
    end
    rows = connection.select_rows(<<~SQL)
      WITH hits AS MATERIALIZED (
        SELECT id, token, direct, ln((1 + (SELECT count(*) FROM packages))::float8 / (1 + frequency)) AS rarity
        FROM (#{hits.join(' UNION ALL ')}) matches
      ), scores AS (
        SELECT id, sum(rarity * CASE WHEN direct THEN 1.0 ELSE 0.4 END) AS relevance,
               count(*) AS match_count, sum(rarity) AS raw_rarity
        FROM hits GROUP BY id HAVING count(*) >= 2
      ), shortlist AS MATERIALIZED (
        SELECT packages.id, packages.uuid, packages.name, packages.registered,
          scores.match_count, scores.raw_rarity,
          relevance + CASE WHEN registered THEN 4 ELSE 0 END
            + 0.8 * log(1 + greatest(packages.stars, 0)::float8)
          AS base
        FROM scores JOIN packages USING (id)
        ORDER BY base DESC, packages.id LIMIT 200
      ), features AS MATERIALIZED (
        SELECT shortlist.*, #{name} AS parts,
          0.36 * log(1 + greatest(#{PackageDiscovery::DOWNLOADS}, 0)::float8) AS usage_score
        FROM shortlist JOIN packages USING (id)
      )
      SELECT id, uuid, name, registered,
        (bool_or(direct OR parts @@ token) OR (registered AND match_count >= 3 AND raw_rarity >= 18.0)) AS matched
      FROM features JOIN hits USING (id)
      GROUP BY id, uuid, name, registered, match_count, raw_rarity, base, usage_score
      ORDER BY base + usage_score + sum(
        CASE WHEN parts @@ token THEN rarity * CASE WHEN direct THEN 0.25 ELSE 0.85 END ELSE 0 END
      ) DESC, id
      LIMIT 10
    SQL

    rows.filter_map { |id, uuid, _nm, _reg, matched| [id, uuid] if matched }
  end

  def self.passage_candidates(scope, words)
    return [] if words.size < 2

    connection = Package.connection
    longest = words.sort_by { |w| -w.length }
    queries = []
    queries << longest.first(3).join(" & ") if longest.size >= 3
    queries << longest.first(2).join(" & ")
    queries.uniq.each do |expr|
      tsq = "to_tsquery('simple', #{connection.quote(expr)})"
      rows = connection.select_rows(<<~SQL)
        WITH ep AS (
          SELECT package_uuid, max(ts_rank_cd(excerpt_vector, #{tsq}, 32)) AS r
          FROM evidence_passages
          WHERE excerpt_vector @@ #{tsq}
          GROUP BY package_uuid
          ORDER BY r DESC
          LIMIT 25
        )
        SELECT packages.id, packages.uuid
        FROM ep
        JOIN packages ON packages.uuid = ep.package_uuid
        WHERE packages.id IN (#{scope.reselect(:id).to_sql}) AND packages.registered
        ORDER BY ep.r * (1.0 + 0.15 * log(1 + greatest(coalesce(packages.stars, 0), 0)::float8)) DESC, packages.id
        LIMIT 10
      SQL
      return rows if rows.any?
    end
    []
  end

  def self.rank(scope, query, alternatives)
    connection = Package.connection
    anchor = if alternatives
      PackageSearch.identity(Package.where.not(uuid: nil), alternatives[1]).first
    end
    query = query.sub(alternatives[0], "") if anchor
    topics = PackageTaskTopics.match(query)
    expanded = PackageTaskTopics.capabilities(query)
    concepts = expanded.empty? ? [] : significant_terms(EvidencePassage.task_terms(" #{expanded}")).first(10)
    words = (concepts + significant_terms(EvidencePassage.task_terms(query.downcase))).uniq.first(10)
    return [] if words.empty? && topics.empty? && !anchor

    scope = scope.except(:order, :limit, :offset, :select)
    scope = scope.where.not(id: anchor.id) if anchor
    labels = Label.where.not(catalog_evidence: nil)
    explicit_topics = Category.where(name: topics).pluck(:id)
    anchor_labels = labels.where(package_id: anchor.id) if anchor
    shared_topics = anchor_labels ? anchor_labels.where(category_id: Category.where(name: $sub_category_map.keys))
      .distinct.pluck(:category_id) : []
    anchor_words = if anchor_labels
      significant_terms(anchor_labels.pluck(Arel.sql("tsvector_to_array(#{PackageTaskSearch::VECTOR})")).flatten.uniq).first(16)
    else
      []
    end
    candidates = []
    words_sql = connection.quote(words.join(" | "))
    terms = "to_tsquery('simple', #{words_sql})"
    name = "to_tsvector('english', array_to_string(#{PackageSearch::NAME_COMPONENTS}, ' '))"
    description = "packages.description_vector"
    label_vector = PackageTaskSearch::VECTOR
    text_vector = PackageSearch::VECTOR
    label_capability = "ts_rank(#{label_vector}, #{terms}, 32)"
    if words.any?
      groups = words.one? ? words : words.combination(2).map { |left, right| "(#{left} & #{right})" }
      predicate = "to_tsquery('simple', #{connection.quote(groups.join(' | '))})"
      prefixes = groups.join(" | ").gsub(/[a-z0-9_]+/) { |word| "#{word}:*" }
      metadata_query = "to_tsquery('simple', #{connection.quote(prefixes)})"
      candidates << scope.where("(#{METADATA}) @@ #{metadata_query}").reselect(:id).to_sql
      named = scope.where("packages.registered AND lower(packages.name) IN (#{quoted_words("#{query} #{expanded}")})")
      candidates << named.reselect(:id).to_sql
      if topics.empty? && words.size >= 2
        focused = words.sort_by { |word| -word.length }.first(3).join(" & ")
        candidates << scope.where("#{text_vector} @@ to_tsquery('simple', ?)", focused).reselect(:id).to_sql
      end
      candidates << labels.where("#{label_vector} @@ #{predicate}").reselect(:package_id).to_sql
    end
    if (topic_ids = explicit_topics | shared_topics).any?
      candidates << labels.where(category_id: topic_ids).reselect(:package_id).to_sql
    end
    return [] if candidates.empty?

    shares = topic_weight(shared_topics)
    topic = topic_weight(explicit_topics)
    adoption = "log(1 + greatest(coalesce(packages.stars, 0), 0))"
    usage = "log(1 + greatest(coalesce(#{PackageDiscovery::DOWNLOADS}, 0), 0))"
    primary = "(4 * ts_rank(#{name}, #{terms}, 32) + 3 * ts_rank(#{description}, #{terms}, 32))"
    text = "ts_rank(ARRAY[0.035, 0.1, 0.55, 1.0]::real[], #{text_vector}, #{terms}, 32)"
    education = PackageTaskSearch::EDUCATIONAL.match?(query) || (topics & ["Benchmarking", "Examples and tutorials"]).any?
    penalize = "(CASE WHEN #{PackageTaskSearch::DESCRIPTION} AND #{!education} THEN 0.65 " \
      "WHEN coalesce(packages.description, '') ~* '^deprecated' THEN 0.35 ELSE 0 END)"
    named = "CASE WHEN packages.registered AND lower(packages.name) IN (#{quoted_words("#{query} #{expanded}")}) THEN 0.45 ELSE 0 END"
    if concepts.any?
      coverage = concepts.map do |word|
        term = "to_tsquery('simple', #{connection.quote(word)})"
        "CASE WHEN (#{name} || #{description}) @@ #{term} THEN 1 ELSE 0 END"
      end
      expanded_score = "(#{coverage.join(' + ')}) * 0.70 / #{coverage.size}"
    end
    verified = "CASE WHEN packages.registered OR #{PackageSearch::STDLIB} THEN 0.17 ELSE 0 END"
    score = "#{primary} + (#{named}) + (#{expanded_score || 0}) + (#{verified}) + 0.14 * #{adoption} + 0.075 * #{usage} - #{penalize}"
    shared_weight = topics.empty? ? 0.32 : 0.10
    overlap = if anchor_words.any?
      anchor_query = "to_tsquery('simple', #{connection.quote(anchor_words.join(' | '))})"
      "0.8 * coalesce(max(ts_rank(#{label_vector}, #{anchor_query}, 32)), 0)"
    else
      "0"
    end
    shortlist = scope.where("packages.id IN (#{candidates.join(' UNION ')})")
      .reselect("packages.id", "packages.uuid", "packages.name", "packages.registered", "(#{score}) AS score")
      .joins("LEFT JOIN labels ON labels.package_id = packages.id AND labels.catalog_evidence IS NOT NULL")
      .group("packages.id")
      .order(Arel.sql("(#{score}) + 0.60 * max(#{topic}) + #{shared_weight} * max(#{shares}) DESC, packages.id"))
      .limit(50)
    reranked = <<~SQL.squish
      SELECT shortlist.id, shortlist.uuid,
        shortlist.score + 0.60 * coalesce(max(#{topic}), 0)
          + #{shared_weight} * coalesce(max(#{shares}), 0)
          + coalesce(max(#{label_capability}), 0) * 2 + #{overlap} + 0.55 * #{text} AS relevance,
        tsvector_to_array(#{name} || #{description}) AS direct_terms,
        shortlist.name, shortlist.registered
      FROM (#{shortlist.to_sql}) shortlist
      JOIN packages ON packages.id = shortlist.id
      LEFT JOIN labels ON labels.package_id = shortlist.id AND labels.catalog_evidence IS NOT NULL
      GROUP BY shortlist.id, shortlist.uuid, shortlist.score, shortlist.name, shortlist.registered, packages.id
      ORDER BY relevance DESC, shortlist.id
    SQL
    rows = connection.select_all(reranked).cast_values
    rows = diversify_matches(rows, words) unless anchor
    if !alternatives && PackageTaskSearch.task?(query)
      direct = specific_tasks(scope, query).to_a
      if direct.any?
        rows = fuse_direct(rows, direct, expanded: expanded.present?, topics: topics.any?)
      else
        rows = deduplicate_unregistered(rows.first(50).map { |r| [r[0], r[1], r[4], r[5]] })
      end
    else
      rows = deduplicate_unregistered(rows.first(50).map { |r| [r[0], r[1], r[4], r[5]] })
    end
    # Sparse-result fallback: supplement from GIN-indexed documentation passages when fewer than 5 results match.
    if !anchor && rows.size < 5
      query_words = significant_terms(EvidencePassage.task_terms(query.downcase)).uniq
      if query_words.size >= 2
        seen = rows.map(&:first).to_set
        passage_candidates(scope, query_words).each do |pid, puuid|
          next if seen.include?(pid)

          seen.add(pid)
          rows << [pid, puuid]
          break if rows.size >= 10
        end
      end
    end
    return [] if rows.empty?

    passages = documentation(scope, rows.first(5).map { |row| row[1] }.compact, words)
    rows.map { |id, uuid| [id, passages[uuid]] }
  end

  def self.fuse_direct(rows, direct, expanded:, topics:)
    lead = rows.first(1).map { |r| [r[0], r[1], r[4], r[5]] }
    lead_ids = lead.map(&:first).to_set

    w_main = 1.0
    w_spec = expanded ? 1.15 : (topics ? 1.20 : 1.35)
    k_rrf = 4.0
    fused = {}
    meta = {}
    main_order = {}
    rows.first(50).each_with_index do |r, idx|
      id, uuid, _rel, _terms, nm, reg = r
      next if lead_ids.include?(id)

      fused[id] = (fused[id] || 0.0) + w_main / (k_rrf + idx + 1)
      meta[id] ||= [id, uuid, nm, reg]
      main_order[id] ||= idx
    end
    direct_ids = direct.map(&:first) - meta.keys - lead_ids.to_a
    extra_meta = direct_ids.empty? ? {} : Package.where(id: direct_ids).pluck(:id, :name, :registered).each_with_object({}) { |(id, nm, reg), h| h[id] = [nm, reg] }
    direct.each_with_index do |d, idx|
      id, uuid = d[0], d[1]
      next if lead_ids.include?(id)

      fused[id] = (fused[id] || 0.0) + w_spec / (k_rrf + idx + 1)
      unless meta[id]
        nm, reg = d.size >= 4 ? [d[2], d[3]] : extra_meta.fetch(id, [nil, true])
        meta[id] = [id, uuid, nm, reg]
      end
    end
    # Deterministic tie-break: RRF score DESC, registered DESC, main rank ASC, id ASC.
    ordered = lead + fused.keys.sort_by do |id|
      [-fused[id], meta[id][3] ? 0 : 1, main_order.fetch(id, 999), id]
    end.map { |id| meta[id] }
    deduplicate_unregistered(ordered)
  end

  def self.deduplicate_unregistered(ordered)
    seen_ids = {}
    seen_unreg = {}
    deduped = []
    ordered.each do |id, uuid, nm, reg|
      next if seen_ids[id]

      seen_ids[id] = true
      if !reg && nm
        key = nm.downcase
        next if seen_unreg[key]

        seen_unreg[key] = true
      end
      deduped << [id, uuid]
      break if deduped.size >= 50
    end
    deduped
  end

  # Preserve the leading pair and every distinct term represented in the
  # first five results. A specialist can replace one redundant result if
  # its name or description covers an otherwise missing part of the task.
  def self.diversify_matches(rows, words)
    return rows if rows.size <= 5 || words.size < 2

    matches = rows.map { |_, _, _, terms| words & terms }
    covered = matches.first(5).flatten.tally
    slot = 4.downto(2).find { |i| matches[i].all? { |word| covered[word] > 1 } }
    return rows unless slot

    weights = matches.flatten.tally.transform_values { |n| Math.log((rows.size + 1.0) / n) }
    scale = weights.values.sum
    return rows if scale.zero?

    best = rows[slot][2].to_f
    winner = nil
    (5...rows.size).each do |i|
      next if matches[i].size < 2

      additional = matches[i].sum { |word| covered.key?(word) ? 0.0 : weights.fetch(word) }
      next if additional.zero?

      score = rows[i][2].to_f + 0.5 * additional / scale
      next unless score > best

      best = score
      winner = i
    end
    return rows unless winner

    reordered = rows.dup
    specialist = reordered.delete_at(winner)
    displaced = reordered.delete_at(slot)
    reordered.insert(4, specialist, displaced)
  end

  def self.significant_terms(words)
    words.reject { |word| PackageTaskSearch::QUERY_FILLER.include?(word) || BOILERPLATE.include?(word) || word.length < 2 }
  end

  def self.topic_weight(ids)
    ids.empty? ? "0" : "CASE WHEN labels.category_id IN (#{ids.join(', ')}) THEN 1 ELSE 0 END"
  end

  def self.quoted_words(query)
    tokens = query.downcase.scan(/[a-z][a-z0-9_]{2,}/).uniq - QUERY_STOP_NAMES.to_a
    (tokens.empty? ? [""] : tokens).map { |token| Package.connection.quote(token) }.join(", ")
  end

  def self.documentation(scope, uuids, words)
    return {} if uuids.empty? || words.size < 2

    compound = words.sort_by { |word| -word.length }.first(3).join(" & ")
    terms = "to_tsquery('simple', #{Package.connection.quote(compound)})"
    score = "ts_rank_cd(excerpt_vector, #{terms}, 32)"
    hits = EvidencePassage.topic_matches(terms).where(package_uuid: uuids)
    # OFFSET 0 keeps the text and UUID filters together before release joins.
    # For unregistered packages, let the planner reject missing releases first.
    hits = hits.offset(0) unless scope.where_values_hash["registered"] == false
    EvidencePassage.release_scope(scope.where(uuid: uuids).except(:order), nil)
      .from(hits, :evidence_passages)
      .select("DISTINCT ON (evidence_passages.package_uuid) evidence_passages.package_uuid, evidence_passages.id")
      .order(Arel.sql("evidence_passages.package_uuid, #{score} DESC, evidence_passages.id"))
      .map { |passage| [passage.package_uuid, passage.id] }.to_h
  end
end
