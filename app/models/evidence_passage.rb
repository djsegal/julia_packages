class EvidencePassage < ApplicationRecord
  DEPRECATION_PATH = "(^|/)deprecat[^/]*(/|$)"
  # Reviewed against the exact Tables 1.14.0 archive and current extractor.
  DOCUMENTATION_CORRECTIONS = {
    "935cfa99d33bee8e2292f4de93646e3cefd059494a9a2e598c7db2d414f8c324" => nil,
    "61b9d1f57bc1c421d28744a8d2856872bc0729288fea16975cb1c3e6677615dd" => "Tables.rows"
  }.merge(Rails.root.join("config/syntax_documentation_corrections.jsonl").each_line.to_h do |line|
    row = JSON.parse(line)
    [row.fetch("id"), row.fetch("symbol")]
  end).freeze
  QUALIFIED_SYMBOL = /\A([\p{L}_][\p{L}\p{N}_]*)\.(@?[\p{L}_][\p{L}\p{N}_.]*!?|:[^\p{L}\p{N}\s]+)\z/
  # Query wording varies from release documentation. Keep these expansions small and auditable.
  TASK_QUERIES = {
    /(?=.*\b(?:reproject\w*|resampl\w*|sinusoidal)\b)(?=.*\b(?:crs|coordinate reference systems?)\b)/ =>
      "(reproject | resampl:* | sinusoidal) & (crs | coordinate <-> reference <-> system)",
    /(?=.*\b(?:imput\w*|missing values?|substitut\w*|non.numeric values?)\b)(?=.*\b(?:most frequent categor\w*|statistical mode|modal categor\w*)\b)/ =>
      "(imput:* | missing | substitut:*) & (mode | most <-> frequent) & (non <-> numeric | nonnumeric | categor:*)",
    /\bbit flags?\b.*\b(?:enum|enumeration)\b/ => "bit <-> flag & (enum | enumeration)",
    /\binteger (?:linear )?programming\b/ => "integer & (linear <-> programming | mixed <-> integer)",
    /\btoml\b.*\bconfig(?:uration)?\b/ => "toml & (config | configuration | option) & (read | parse)",
    /\b(?:ode|differential equation) solvers?\b.*\bevents?\b/ => "(ode | differential <-> equation) & (event | callback)",
    /\bcsv\b.*\b(?:streaming|stream)\b/ => "csv & (stream | streaming | row <-> iteration)",
    /\b(?:praat|textgrids?)\b/ => ["textgrid | textgrids | praat", %w[textgrids]],
    /(?=.*\bparquet\b)(?=.*\bcolumn(?:s)?\b)(?=.*\b(?:select(?:ed)?|specific|projection)\b)/ =>
      ["column & (select | specific | projection) & (load | read)", %w[parquet parquet2]],
    /(?=.*\barrow\b)(?=.*\bipc\b)/ =>
      ["ipc & (write | stream)", %w[arrow]],
    /(?=.*\bfinite[- ]element\b)(?=.*\bpoisson\b)/ => "poisson & (mesh | triangulation | finite <-> element)",
    /(?=.*\bphylogenetic networks?\b)(?=.*\bhybrid\w*\b)/ => "phylogenetic & network & (hybrid | hybridization)",
    /(?=.*\bvideo\b)(?=.*\bframes?\b)(?=.*\b(?:encode|compressed|mp4)\b)/ =>
      "(video | mp4) & frame & (encode | write | compress)",
    /\bderivative[- ]free\b.*\boptimi[sz]/ => "optim & (derivative | differentiable)",
  }.freeze
  TASK_VERB = /\A(?:assemble|build|calculate|compute|convert|encode|estimate|extract|find|fit|group|integrate|interpolate|load|map|open|parse|plot|read|reshape|solve|write)\b/
  # Independent concepts combine across tasks. Each group matches documented vocabulary.
  TASK_CONCEPTS = {
    /\b(?:read\w*|open\w*|load\w*|input)\b/ => "(read | open | load | input | pars:*)",
    /\b(?:zero[- ]cop\w*|(?:no|without|avoid\w*) (?:\w+ ){0,2}(?:cop\w*|allocat\w*))\b/ =>
      "(zero <-> cop:* | extra <-> memory | (view & raw & bytes))",
    /\b(?:memory.map\w*|mmap\w*)\b/ => "(mmap:* | memory <-> map:*)",
    /\b(?:views? (?:over|into)|raw bytes)\b/ => "(view | raw <-> bytes)",
    /\b(?:forecasts?|predict\w*)\b/ => "(forecast | predict:*)",
    /\b(?:seasonal\w*|seasonality|sarima)\b/ => "(seasonal | sarima)",
    /\b(?:differencing|autoregress\w*|arima|sarima)\b/ => "(differenc:* | autoregress:* | arima | seasonal_order)",
    /\b(?:classes|classif\w*)\b/ => "(classifi:* | classif:* | classifier)",
    /\b(?:ensembles?|forests?)\b/ => "(ensemble | forest)",
    /\b(?:sample|sampl\w*|draw\w*)\b/ => "(sample | draw)",
    /\b(?:unequal|weights?|weighted|probabilit\w*)\b/ => "(weight | probability | weightsvector)",
    /\b(?:without replacement|no duplicates|prohibit duplicates|distinct draws)\b/ =>
      "(replacement | replace <-> false | withoutrep:*)",
    /\b(?:groups?|grouped|grouping|groupby)\b/ => "(group | groupby)",
    /\b(?:aggregate\w*|summari[sz]\w*|summaries)\b/ => "(aggregat:* | summar:* | combine)",
    /\b(?:derivatives?|differentiat\w*|jacobians?)\b/ => "(differenti:* | jacobian | deriv:*)",
    /(?=.*\b(?:derivatives?|differentiat\w*|jacobians?)\b)(?=.*\b(?:vectors?|jacobians?)\b)/ => "(vector | jacobian)",
    /\b(?:dual numbers?|automatic differentiation)\b/ => "(dual | automatic <-> differentiation)",
    /\b(?:column types?|typed columns?|types specified|explicit schema)\b/ => "(type | schema)",
    /\b(?:csv|delimit\w*)\b/ => "(csv | delimiter | delimited)",
    /\b(?:stiff)\b/ => "stiff",
    /\b(?:ode|odes|differential equations?)\b/ => "(ode | differential <-> equation)",
    /\b(?:root events?|callbacks?|zero crossings?)\b/ => "(root | callback | event)",
    /\b(?:adaptive|gauss.kronrod)\b/ => "(adaptive | gauss <-> kronrod | quadgk)",
    /\b(?:quadrature|integrat\w*)\b/ => "(quadrature | integration | quadgk)",
    /\b(?:custom table|tabular interface|table source)\b/ => "(table | tabular)",
    /\b(?:row\w* (?:iteration|access)|iterate rows|row interface)\b/ => "(row | rowaccess | rows)"
  }.freeze

  def self.task_concepts(normalized)
    TASK_CONCEPTS.filter_map { |pattern, expression| expression if pattern.match?(normalized) }
  end

  def self.task_query(normalized)
    TASK_QUERIES.find { |pattern, _| pattern.match?(normalized) }&.last
  end

  def self.task_terms(normalized)
    return [] unless normalized.include?(" ")

    text = TASK_VERB.match?(normalized) ? normalized.sub(/\A\w+ /, "") : normalized
    lexemes = connection.select_value("SELECT to_tsvector('english', #{connection.quote(text)})::text")
    lexemes.scan(/'([a-z0-9_]+)':/).flatten
  end

  def self.search(query, version: nil, packages: Package.all, distinct_packages: false, package_uuids: nil)
    packages = packages.except(:select, :order, :limit, :offset)
    uuids_for_name = lambda do |name|
      ids = packages.where("lower(packages.name) = ?", name).where.not(uuid: nil).distinct.pluck(:uuid)
      ids.empty? ? "false" : "evidence_passages.package_uuid IN (#{ids.map { |uuid| connection.quote(uuid) }.join(', ')})"
    end
    normalized = query.downcase
    token = connection.quote(normalized)
    tsquery = "plainto_tsquery('english', #{token})"
    vector = "to_tsvector('english', excerpt)"
    stiff_vector = nil
    matches = "lower(symbol) = #{token}"
    owner_match = "false"
    owner_symbol_match = "false"
    if (qualified = QUALIFIED_SYMBOL.match(normalized))
      namespace, symbol = qualified.captures
      exported = "(kind = 'export' AND #{literal_match(symbol)})"
      own_symbol = "(#{matches} OR lower(symbol) = #{connection.quote(symbol)})"
      owner = uuids_for_name.call(namespace)
      owner_symbol_match = "(#{owner} AND #{own_symbol})"
      owner_match = "(#{owner} AND (#{own_symbol} OR #{exported} OR #{literal_match(normalized)}))"
      matches = "(#{matches} OR #{owner_match})"
    elsif normalized.match?(/\A(?:@[\p{L}_][\p{L}\p{N}_]*|[\p{L}_][\p{L}\p{N}_]*!)\z/)
      matches = "(#{matches} OR #{literal_match(normalized)})"
    end
    prose = "#{vector} @@ #{tsquery}"
    preferred = "false"
    if (task = normalized.match(/\A(?:read|write|load|open) ([a-z0-9_]+) (.+)\z/))
      subject = uuids_for_name.call(task[1])
      terms = connection.quote(task[2])
      prose = "(#{prose} OR (#{subject} AND #{vector} @@ plainto_tsquery('english', #{terms})))"
      if task[2].match?(/\bmissing values?\b/)
        preferred = "#{subject} AND #{vector} @@ to_tsquery('english', 'missingstring')"
        prose = "(#{prose} OR (#{preferred}))"
      end
    end
    if normalized.match?(/\bstiff (?:odes?|differential equations?)\b/)
      tsquery = "to_tsquery('english', 'stiff & (ode | (differential <-> equation))')"
      stiff_vector = "to_tsvector('english', regexp_replace(excerpt, 'non[- ]stiff', '', 'gi'))"
      prose = "(#{vector} @@ #{tsquery} AND #{stiff_vector} @@ #{tsquery})"
    end
    expanded, package_names = task_query(normalized)
    if expanded
      tsquery = "to_tsquery('english', #{connection.quote(expanded)})"
      prose = "#{vector} @@ #{tsquery} AND kind IN ('heading', 'paragraph', 'example')"
      if package_names
        names = package_names.map { |name| connection.quote(name) }.join(", ")
        prose = "(#{prose} AND lower(packages.name) IN (#{names}))"
      end
    elsif !normalized.match?(/\b[a-z0-9]{2,}\.[a-z0-9]{2,4}\b/) && (terms = task_terms(normalized)).size.between?(3, 9)
      # Allow more paraphrase when a recognized action anchors a longer request.
      omitted = terms.size >= 6 && TASK_VERB.match?(normalized) ? 2 : 1
      clauses = terms.combination([terms.size - omitted, 3].max).map { |group| "(#{group.join(' & ')})" }
      fallback = "to_tsquery('simple', #{connection.quote(clauses.join(' | '))})"
      prose = "(#{prose} OR (#{vector} @@ #{fallback} AND kind IN ('heading', 'paragraph', 'example')))"
      preferred = "(#{preferred} OR #{vector} @@ #{tsquery})"
      tsquery = "to_tsquery('simple', #{connection.quote(terms.join(' | '))})"
    end
    concepts = task_concepts(normalized)
    named_subject = normalized[/\A[a-z][a-z0-9_]*(?= )/] if concepts.size == 1
    short_action = TASK_VERB.match?(normalized) && normalized.split.size <= 3
    if !expanded && !short_action && (concepts.size >= 2 || named_subject)
      concept_query = "to_tsquery('english', #{connection.quote(concepts.join(' & '))})"
      complete = ["#{vector} @@ #{concept_query}", "kind IN ('heading', 'paragraph', 'example')"]
      complete << "#{stiff_vector} @@ #{concept_query}" if stiff_vector
      complete << uuids_for_name.call(named_subject) if named_subject
      complete = "(#{complete.join(' AND ')})"
      preferred = "(#{preferred} OR #{complete})"
      prose = "(#{prose} OR #{complete})"
      tsquery = "to_tsquery('english', #{connection.quote(concepts.join(' | '))})"
    end
    if QUALIFIED_SYMBOL.match?(normalized.split("-tuple{", 2).first) ||
       (normalized.match?(/\A[\p{L}\p{N}_.!@]+\z/) && normalized.match?(/[.!@]/))
      prose = "false"
    end
    release_version = version ? connection.quote(version) : "packages.catalog_metadata->>'latest_version'"
    with_current_release = joins("INNER JOIN packages ON packages.uuid = evidence_passages.package_uuid")
      .where(packages: { id: packages.reselect(:id) })
      .where(<<~SQL.squish)
        #{release_version} = evidence_passages.locator->>'version' AND EXISTS (
          SELECT 1 FROM jsonb_array_elements(packages.catalog_metadata->'registrations') AS registration
          WHERE registration->'registry'->>'uuid' = evidence_passages.locator->>'registry'
          AND registration->'versions'->(evidence_passages.locator->>'version')->>'git-tree-sha1' = evidence_passages.tree
          AND registration->'versions'->(evidence_passages.locator->>'version')->>'yanked' IS DISTINCT FROM 'true'
        )
      SQL
    with_current_release = with_current_release.where(evidence_passages: { package_uuid: package_uuids }) if package_uuids
    priority = <<~SQL.squish
        CASE WHEN kind = 'declaration' AND lower(locator->>'path') ~ '#{DEPRECATION_PATH}' THEN 9
             WHEN #{owner_symbol_match} AND kind = 'paragraph' THEN -3
             WHEN #{owner_match} AND kind = 'declaration' THEN -2
             WHEN #{owner_match} AND kind = 'export' THEN -1
             WHEN #{owner_match} AND kind IN ('heading', 'paragraph') THEN 0
             WHEN #{matches} AND kind = 'declaration' THEN 1
             WHEN #{matches} THEN 2
             WHEN #{preferred} AND locator->>'path' LIKE '%reading%' THEN 3
             WHEN #{preferred} THEN 4 ELSE 5 END
    SQL
    score = "ts_rank_cd(#{vector}, #{tsquery}, 32)"
    rows = with_current_release.where("#{matches} OR #{prose}")
    return rows.order(Arel.sql("#{priority}, #{score} DESC, evidence_passages.id")) unless distinct_packages

    best = rows.select(Arel.sql("DISTINCT ON (evidence_passages.package_uuid) evidence_passages.id, " \
                              "evidence_passages.package_uuid, #{priority} AS priority, #{score} AS score"))
      .order(Arel.sql("evidence_passages.package_uuid, priority, score DESC, evidence_passages.id"))
    from(best, :evidence_passages).select(:id, :package_uuid).order(Arel.sql("priority, score DESC, id"))
  end

  def self.literal_match(symbol)
    pattern = "(^|[^[:alnum:]_!])#{Regexp.escape(symbol)}($|[^[:alnum:]_!])"
    "lower(excerpt) ~ #{connection.quote(pattern)}"
  end

  def self.for_results(packages)
    ids = packages.filter_map { |package| package.try(:search_passage_id) }
    ids.empty? ? {} : where(id: ids).index_by(&:id)
  end

  def self.prefer_concrete_examples(passages, query)
    return passages unless query.match?(/\A[a-z]{2,20} [a-z]{2,20}\z/)

    originals = where(id: passages.map(&:id)).select(:package_uuid, :tree, :locator, :excerpt, :kind)
    type = query.split.map(&:capitalize).join
    phrase = connection.quote("\\m#{query}\\M")
    identifier = connection.quote("\\m#{type}\\M")
    replacements = joins(<<~SQL.squish)
      INNER JOIN (#{originals.to_sql}) original
        ON original.package_uuid = evidence_passages.package_uuid AND original.tree = evidence_passages.tree
       AND original.locator->>'registry' = evidence_passages.locator->>'registry'
       AND original.locator->>'version' = evidence_passages.locator->>'version'
    SQL
      .where(kind: "example")
      .where("original.excerpt !~ #{identifier} AND (original.kind <> 'example' OR lower(original.excerpt) !~ #{phrase})")
      .where("length(evidence_passages.excerpt) >= 40 AND (evidence_passages.excerpt ~ #{identifier} OR lower(evidence_passages.excerpt) ~ #{phrase})")
      .select("DISTINCT ON (evidence_passages.package_uuid) evidence_passages.id, evidence_passages.package_uuid")
      .order(Arel.sql("evidence_passages.package_uuid, (evidence_passages.excerpt ~ #{identifier}) DESC, " \
                      "length(evidence_passages.excerpt), evidence_passages.id"))
      .index_by(&:package_uuid)
    passages.map { |passage| replacements.fetch(passage.package_uuid, passage) }
  end

  def evidence
    correction = corrected_documentation? ? { "original_kind" => kind, "original_symbol" => symbol } : {}
    locator.merge(correction).merge("uuid" => package_uuid, "tree" => tree, "kind" => evidence_kind, "symbol" => evidence_symbol,
                  "excerpt" => excerpt, "evidence_role" => evidence_role, "deprecation_source" => deprecation_source?,
                  "source" => public_source, "source_scope" => source_scope,
                  "url" => Rails.application.routes.url_helpers.evidence_path(id))
  end

  def corrected_documentation?
    DOCUMENTATION_CORRECTIONS.key?(id)
  end

  def evidence_kind
    corrected_documentation? ? "paragraph" : kind
  end

  def evidence_symbol
    DOCUMENTATION_CORRECTIONS.fetch(id, symbol)
  end

  def public_source
    source, commit = locator.values_at("source", "commit")
    if /\A[a-f0-9]{40}\z/.match?(commit) &&
       source.to_s.match?(%r{\Ahttps://github\.com/[^/]+/[^/]+/blob/#{commit}/})
      source
    elsif locator["source_scope"] == "verified_public_archive" &&
          source == "https://storage.julialang.net/package/#{package_uuid}/#{tree}"
      source
    end
  end

  def source_scope
    return locator["commit"] ? "pinned_forge_file" : "verified_public_archive" if public_source

    locator["source_scope"].presence_in(%w[exact_local_archive exact_bare_tree]) || "exact_release_locator"
  end

  def evidence_role
    return evidence_symbol ? "api_documentation" : "documentation" if corrected_documentation?

    if (syntax_kind = locator.dig("parser", "kind")).in?(%w[function type])
      return "syntax_#{syntax_kind}_declaration"
    end

    namespace = symbol.split(".", 2).first if symbol&.include?(".")
    return "qualified_method_declaration" if kind == "declaration" && namespace && !namespace.casecmp?(locator["name"])
    return "api_documentation" if kind == "paragraph" && symbol

    { "heading" => "documentation", "paragraph" => "documentation", "example" => "documented_example",
      "declaration" => "declaration", "export" => "export" }.fetch(kind, kind)
  end

  def deprecation_source?
    kind == "declaration" && locator.fetch("path", "").downcase.match?(Regexp.new(DEPRECATION_PATH))
  end
end
