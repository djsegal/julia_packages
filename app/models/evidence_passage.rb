class EvidencePassage < ApplicationRecord
  # Query wording varies from release documentation. Keep these expansions small and auditable.
  TASK_QUERIES = {
    /\bbit flags?\b.*\b(?:enum|enumeration)\b/ => "bit <-> flag & (enum | enumeration)",
    /\binteger (?:linear )?programming\b/ => "integer & (linear <-> programming | mixed <-> integer)",
    /\btoml\b.*\bconfig(?:uration)?\b/ => "toml & (config | configuration | option) & (read | parse)",
    /\b(?:ode|differential equation) solvers?\b.*\bevents?\b/ => "(ode | differential <-> equation) & (event | callback)",
    /\bcsv\b.*\b(?:streaming|stream)\b/ => "csv & (stream | streaming | row <-> iteration)",
    /\b(?:praat|textgrids?)\b/ => ["textgrid | textgrids | praat", %w[textgrids]],
    /(?=.*\bparquet\b)(?=.*\bcolumn(?:s)?\b)(?=.*\b(?:select(?:ed)?|specific|projection)\b)/ =>
      ["column & (select | specific | projection) & (load | read)", %w[parquet parquet2]],
    /(?=.*\barrow\b)(?=.*\bipc\b)/ =>
      ["ipc & (write | stream)", %w[arrow]]
  }.freeze

  def self.task_query(normalized)
    TASK_QUERIES.find { |pattern, _| pattern.match?(normalized) }&.last
  end

  def self.search(query, version: nil)
    normalized = query.downcase
    token = connection.quote(normalized)
    tsquery = "plainto_tsquery('english', #{token})"
    vector = "to_tsvector('english', excerpt)"
    matches = "lower(symbol) = #{token}"
    if normalized.match?(/\A[\p{L}\p{N}_]+\.[\p{L}\p{N}_.!@]+\z/)
      namespace, _, symbol = normalized.partition(".")
      exported = "(kind = 'export' AND #{literal_match(symbol)})"
      matches = "(#{matches} OR (lower(packages.name) = #{connection.quote(namespace)} " \
                "AND (lower(symbol) = #{connection.quote(symbol)} OR #{exported} OR #{literal_match(normalized)})))"
    elsif normalized.match?(/\A(?:@[\p{L}_][\p{L}\p{N}_]*|[\p{L}_][\p{L}\p{N}_]*!)\z/)
      matches = "(#{matches} OR #{literal_match(normalized)})"
    end
    prose = "#{vector} @@ #{tsquery}"
    preferred = "false"
    if (task = normalized.match(/\A(?:read|write|load|open) ([a-z0-9_]+) (.+)\z/))
      subject, terms = task.captures.map { |value| connection.quote(value) }
      prose = "(#{prose} OR (lower(packages.name) = #{subject} AND #{vector} @@ plainto_tsquery('english', #{terms})))"
      if task[2].match?(/\bmissing values?\b/)
        preferred = "lower(packages.name) = #{subject} AND #{vector} @@ to_tsquery('english', 'missingstring')"
        prose = "(#{prose} OR (#{preferred}))"
      end
    end
    if normalized.match?(/\bstiff (?:odes?|differential equations?)\b/)
      tsquery = "to_tsquery('english', 'stiff & (ode | (differential <-> equation))')"
      vector = "to_tsvector('english', regexp_replace(excerpt, 'non[- ]stiff', '', 'gi'))"
      prose = "#{vector} @@ #{tsquery}"
    end
    expanded, package_names = task_query(normalized)
    if expanded
      tsquery = "to_tsquery('english', #{connection.quote(expanded)})"
      prose = "#{vector} @@ #{tsquery} AND kind IN ('heading', 'paragraph', 'example')"
      if package_names
        names = package_names.map { |name| connection.quote(name) }.join(", ")
        prose = "(#{prose} AND lower(packages.name) IN (#{names}))"
      end
    end
    prose = "false" if normalized.match?(/\A[\p{L}\p{N}_.!@]+\z/) && normalized.match?(/[.!@]/)
    release_version = version ? connection.quote(version) : "packages.catalog_metadata->>'latest_version'"
    with_current_release = joins("INNER JOIN packages ON packages.uuid = evidence_passages.package_uuid")
      .where(<<~SQL.squish)
        #{release_version} = evidence_passages.locator->>'version' AND EXISTS (
          SELECT 1 FROM jsonb_array_elements(packages.catalog_metadata->'registrations') AS registration
          WHERE registration->'registry'->>'uuid' = evidence_passages.locator->>'registry'
          AND registration->'versions'->(evidence_passages.locator->>'version')->>'git-tree-sha1' = evidence_passages.tree
          AND registration->'versions'->(evidence_passages.locator->>'version')->>'yanked' IS DISTINCT FROM 'true'
        )
      SQL
    with_current_release.where("#{matches} OR #{prose}")
      .order(Arel.sql(<<~SQL.squish))
        CASE WHEN #{matches} AND kind = 'declaration' THEN 0
             WHEN #{matches} AND kind = 'export' THEN 1 WHEN #{matches} THEN 2
             WHEN #{preferred} AND locator->>'path' LIKE '%reading%' THEN 3
             WHEN #{preferred} THEN 4 ELSE 5 END,
        ts_rank_cd(#{vector}, #{tsquery}, 32) DESC, evidence_passages.id
      SQL
  end

  def self.literal_match(symbol)
    pattern = "(^|[^[:alnum:]_!])#{Regexp.escape(symbol)}($|[^[:alnum:]_!])"
    "lower(excerpt) ~ #{connection.quote(pattern)}"
  end

  def self.for_results(packages)
    ids = packages.filter_map { |package| package.try(:search_passage_id) }
    ids.empty? ? {} : where(id: ids).index_by(&:id)
  end

  def evidence
    locator.merge("uuid" => package_uuid, "tree" => tree, "kind" => kind, "symbol" => symbol, "excerpt" => excerpt)
  end
end
