require "csv"

namespace :catalog do
  desc "Stage and atomically import exact registered release passages"
  task :passages, [:batch] => :environment do |_, arguments|
    paths = if arguments[:batch] == "publisher_citations"
      [[Rails.root.join("docs/evidence/1377zn/public-citations.jsonl"), "3697cd4dd326b7ddf6b6d7239b41d848a92cac4a3a0335ed3cb33e0cb23362cc"]]
    elsif (input = ENV["JULIAPACKAGES_PASSAGES"])
      [[input, ENV["JULIAPACKAGES_PASSAGE_SHA256"]]]
    elsif (manifest = ENV["JULIAPACKAGES_PASSAGE_MANIFEST"])
      File.foreach(manifest, chomp: true).reject(&:blank?).map do |line|
        checksum, path = line.split(/\s+/, 2)
        abort "Expected SHA-256 and shard path in #{manifest}" unless /\A[a-f0-9]{64}\z/.match?(checksum) && path.present?

        [File.expand_path(path, File.dirname(manifest)), checksum]
      end
    else
      %w[1377j/guided-passages 1377k/guided-passages 1377y/task-passages 1377z/task-passages
         1377zb/task-passages 1377zc/task-passages 1377zd/task-passages 1377ze/task-passages 1377zf/task-passages
         1377zh/task-passages 1377zi/task-passages 1377zj/task-passages 1377zl/task-passages
         1377zn/nonstandard-passages 1377zo/task-passages 1377zo/selected-source-passages
         1377zv/public-bindings 1377zv/task-passages 1377zx/searchgraph-declarations
         1377zy/pinned-passages 1377zy/frontier-passages
         1377zz/prepared-passages 1377zz/checked-passages 1377zzd/task-passages
         1377zzg/arrow-docstrings 1377zzg/tensoralgebra-passages 1377zzm/task-passages
         1377zzn/task-passages 1377zzn/source-passages 1377zzo/task-passages 1377zzp/task-passages
         1377zzq/publisher-readmes 1377zzq/task-passages 1377zzr/task-passages
         1377zzs/publisher-readmes 1377zzs/task-passages 1377zzt/publisher-readmes 1377zzt/task-passages
         1377zzu/workflow-passages 1377zzw/workflow-passages owner-bayesian-inference/task-passages
         comparison-sources].map do |shard|
        [Rails.root.join("docs/evidence", "#{shard}.jsonl"), nil]
      end + {
        "exact-release-readmes.jsonl" => "ec2dd4c13d3d57da37b93ec9daa7a32975d6cec94dfac8d6fce931c7923bca36",
        "publisher-readmes-a.jsonl" => "bb4281433ad539e5f8ae9e758daa320ff3fffdc9b07e10cce4793b19c430bcf8",
        "publisher-readmes-b.jsonl" => "0fb8f37b8f8354b49ead251ed94624c4dfb6fa385a0e55261bcfad3bd7baa08f",
        "publisher-readmes-c.jsonl" => "1f450bc309f8123ce0808c1b6706be5a024f31ae0c89bc1dedd98a8533e5fcfb"
      }.map do |shard, checksum|
        [Rails.root.join("docs/evidence/owner-publisher-readme-37c93170", shard), checksum]
      end
    end
    abort "No passage shards" if paths.empty?
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    bytes = paths.sum { |path, _| File.size(path) }
    connection = EvidencePassage.connection
    counts = EvidencePassage.transaction(requires_new: true) do
      connection.execute("SELECT pg_advisory_xact_lock(hashtext('catalog:passages'))")
      connection.execute(<<~SQL)
        CREATE TEMP TABLE passage_intake (LIKE evidence_passages, versioned_id text NOT NULL) ON COMMIT DROP
      SQL
      columns = "id, package_uuid, tree, kind, symbol, excerpt, locator"
      corrections = {}
      postgres = connection.raw_connection
      postgres.copy_data("COPY passage_intake (#{columns}, versioned_id) FROM STDIN WITH (FORMAT CSV)") do
        paths.each do |path, checksum|
          hasher = checksum && Digest::SHA256.new
          File.open(path, "r:UTF-8") do |file|
            while (line = file.gets(65_537))
              begin
                raise ArgumentError, "Passage exceeds 64 KiB" if line.bytesize > 65_536

                hasher&.update(line)
                evidence = JSON.parse(line)
                identity = evidence.values_at(*EvidencePassage::COORDINATE_FIELDS)
                uuid, registry, tree, blob, kind, source_path, first_line, last_line = identity
                excerpt = evidence.fetch("excerpt")
                version = evidence["version"]
                source_only = evidence["source_scope"] == "verified_publisher_commit"
                package_readme = source_only && evidence["review_scope"] == "package_readme"
                oid_pattern = EvidencePassage.git_oid_pattern(evidence)
                valid_scope = if source_only
                  repository, commit, project_blob, readme_blob = evidence.values_at("repository", "commit", "project_blob", "readme_blob")
                  registry.nil? && version.nil? && (package_readme || evidence["task"].present?) &&
                    [commit, project_blob, readme_blob].all? { |value| oid_pattern.match?(value) } &&
                    ((repository.to_s.match?(%r{\Ahttps://github\.com/[\w.-]+/[\w.-]+\z}) &&
                      evidence["source"] == "#{repository}/blob/#{commit}/#{source_path}#L#{first_line}-L#{last_line}") ||
                      (package_readme && (EvidencePassage.explicit_gitlab_locator?(evidence) || EvidencePassage.codeberg_readme_locator?(evidence))))
                else
                  PackageSearch::UUID.match?(registry) && /\A\d[\w.+-]{0,62}\z/.match?(version)
                end
                unless PackageSearch::UUID.match?(uuid) && valid_scope &&
                       [tree, blob].all? { |hash| oid_pattern.match?(hash) } &&
                       %w[declaration example export heading paragraph public].include?(kind) &&
                       source_path.is_a?(String) && source_path.split("/", -1).none? { |part| ["", ".", ".."].include?(part) } &&
                       first_line.is_a?(Integer) && last_line.is_a?(Integer) && first_line.positive? && last_line >= first_line &&
                       excerpt.is_a?(String) && evidence.fetch("sha256") == Digest::SHA256.hexdigest(excerpt)
                  raise ArgumentError, "Invalid release passage coordinate or excerpt"
                end
                if package_readme
                  unless %w[example heading paragraph].include?(kind) && File.basename(source_path).casecmp?("README.md") &&
                         source_path.match?(%r{\A[\w./-]+\z}) && blob == evidence["readme_blob"] &&
                         oid_pattern.match?(evidence["module_blob"]) &&
                         [true, false].include?(evidence["searchable"]) &&
                         (evidence.keys & %w[registry version julia_version compat task composition symbol source_role]).empty?
                    raise ArgumentError, "Invalid package README passage"
                  end
                  identity.concat(["package_readme", commit])
                end
                if evidence.key?("start_byte") || evidence.key?("end_byte")
                  first, last = evidence.values_at("start_byte", "end_byte")
                  unless first.is_a?(Integer) && last.is_a?(Integer) && first >= 0 &&
                         last - first == excerpt.bytesize && last_line - first_line == excerpt.count("\n")
                    raise ArgumentError, "Invalid release passage byte span"
                  end
                  identity.concat([first, last])
                end
                locator = evidence.except("uuid", "tree", "kind", "symbol", "excerpt")
                if locator["source_role"] == "qualified_docstring" &&
                   !(kind == "paragraph" && evidence["name"].present? && source_path.start_with?("src/") &&
                     evidence["symbol"].to_s.start_with?("#{evidence['name']}.") &&
                     EvidencePassage::QUALIFIED_SYMBOL.match?(evidence["symbol"]) && evidence.key?("start_byte"))
                  raise ArgumentError, "Invalid qualified docstring"
                end
                if (scope = locator["declaration_namespace"])
                  unless kind == "declaration" && evidence["name"].present? &&
                         /\A#{Regexp.escape(evidence["name"])}(?:\.[\p{L}_][\p{L}\p{N}_]*)*\z/.match?(scope)
                    raise ArgumentError, "Invalid declaration namespace"
                  end
                end
                if locator["source"].to_s.start_with?("https://gitlab.com/") && locator["commit"] &&
                   !EvidencePassage.explicit_gitlab_locator?(locator)
                  raise ArgumentError, "Invalid pinned GitLab file locator"
                end
                id = Digest::SHA256.hexdigest(identity.to_json)
                versioned_id = Digest::SHA256.hexdigest([*identity, version].to_json)
                if (rules = PassageLineCorrections::FILES[blob]) && (rule = rules[[versioned_id, locator["sha256"]]])
                  raise ArgumentError, "Conflicting passage source" unless rule.accepts_source?(locator, versioned_id)

                  id = versioned_id = rule.id
                  locator.merge!(rule.locator)
                  excerpt = rule.replacement || excerpt
                  corrections[rule.previous_id] = rule
                elsif rules && PassageLineCorrections::COORDINATES.include?(versioned_id)
                  raise ArgumentError, "Conflicting passage excerpt"
                elsif PassageLineCorrections::ALIASES.key?(id)
                  id = versioned_id
                end
                postgres.put_copy_data(CSV.generate_line([id, uuid, tree, kind, evidence["symbol"], excerpt,
                                                          locator.to_json, versioned_id]))
              rescue JSON::ParserError, KeyError, TypeError, ArgumentError => error
                raise ArgumentError, "#{path}:#{file.lineno}: #{error.message}"
              end
            end
          end
          raise ArgumentError, "Checksum mismatch for #{path}" if checksum && hasher.hexdigest != checksum
        end
      end
      connection.execute("CREATE UNIQUE INDEX ON passage_intake (versioned_id)")
      connection.execute("ANALYZE passage_intake")
      # One statement sees one registry snapshot, without locking the published catalog rows.
      eligibility = <<~SQL
        WITH coordinates AS MATERIALIZED (
          SELECT DISTINCT package_uuid, tree, locator->>'registry' AS registry, locator->>'version' AS version
          FROM passage_intake
        ), releases AS MATERIALIZED (
          SELECT coordinates.*, packages.catalog_metadata->>'latest_version' = coordinates.version
            AND #{Package.release_identity_conflict_sql("packages", "coordinates.registry",
                                                        "coordinates.version", "coordinates.tree::text")} IS NOT TRUE AS current
          FROM coordinates JOIN packages ON packages.uuid = coordinates.package_uuid
          WHERE NOT packages.fixture_excluded AND packages.canonical_package_id IS NULL AND EXISTS (
            SELECT 1 FROM jsonb_array_elements(packages.catalog_metadata->'registrations') AS registration
            WHERE registration->'registry'->>'uuid' = coordinates.registry
              AND registration->'versions'->coordinates.version->>'git-tree-sha1' = coordinates.tree
              AND registration->'versions'->coordinates.version->>'yanked' IS DISTINCT FROM 'true'
          )
          UNION ALL
          SELECT DISTINCT intake.package_uuid, intake.tree, NULL, NULL, true
          FROM passage_intake AS intake JOIN packages ON packages.uuid = intake.package_uuid
          WHERE #{EvidencePassage.source_commit_match_sql("packages", "intake")}
        ), eligible AS (
          SELECT CASE
                   WHEN versioned.id IS NOT NULL THEN intake.versioned_id
                   WHEN legacy.id IS NOT NULL AND legacy.locator->>'version' IS NOT DISTINCT FROM releases.version THEN intake.id
                   WHEN legacy.id IS NULL AND row_number() OVER (PARTITION BY intake.id ORDER BY releases.version) = 1
                     THEN intake.id
                   ELSE intake.versioned_id
                 END AS id,
                 legacy.id AS legacy_id, versioned.id AS versioned_id,
                 intake.package_uuid, intake.tree, intake.kind, intake.symbol, intake.excerpt, intake.locator, releases.current
          FROM passage_intake AS intake JOIN releases
            ON intake.package_uuid = releases.package_uuid AND intake.tree = releases.tree
           AND intake.locator->>'registry' IS NOT DISTINCT FROM releases.registry
           AND intake.locator->>'version' IS NOT DISTINCT FROM releases.version
          LEFT JOIN evidence_passages AS legacy ON legacy.id = intake.id
          LEFT JOIN evidence_passages AS versioned ON versioned.id = intake.versioned_id
          WHERE releases.registry IS NOT NULL OR EXISTS (
            SELECT 1 FROM packages WHERE packages.uuid = intake.package_uuid
              AND #{EvidencePassage.source_commit_match_sql("packages", "intake")}
          )
        )
      SQL
      repaired = 0
      insert = if ENV["JULIAPACKAGES_PASSAGE_AUDIT"] == "1"
        "SELECT NULL AS id, false AS new_row WHERE false"
      else
        repaired = PassageLineCorrections.upgrade(connection, eligibility, corrections)
        pinned_file_upgrade = <<~SQL.squish
          evidence_passages.locator->>'commit' IS NULL
          AND EXCLUDED.locator->>'commit' ~ '^[0-9a-f]{40}$'
          AND EXCLUDED.locator->>'source_scope' = 'exact_release_locator'
          AND (EXCLUDED.locator->>'archive_source' IS NULL OR
               EXCLUDED.locator->>'archive_source' = evidence_passages.locator->>'source')
          AND (
            EXCLUDED.locator->>'source' LIKE 'https://github.com/%/blob/' || (EXCLUDED.locator->>'commit') || '/%'
            OR EXCLUDED.locator->>'source' LIKE 'https://gitlab.com/%/-/blob/' || (EXCLUDED.locator->>'commit') || '/%'
          )
        SQL
        reviewed_task_upgrade = <<~SQL.squish
          evidence_passages.locator->>'task' IS NULL
          AND EXCLUDED.locator->>'task' IS NOT NULL
          AND evidence_passages.locator->>'commit' = EXCLUDED.locator->>'commit'
          AND evidence_passages.locator->>'source' = EXCLUDED.locator->>'source'
        SQL
        archived_directory_upgrade = <<~SQL.squish
          evidence_passages.locator->>'source_scope' IN ('exact_local_archive', 'exact_bare_tree')
          AND evidence_passages.locator->>'commit' IS NULL
          AND EXCLUDED.locator->>'source_scope' = 'verified_software_heritage_directory'
          AND EXCLUDED.locator->>'source' = 'https://archive.softwareheritage.org/api/1/directory/' || EXCLUDED.tree || '/'
          AND EXISTS (
            SELECT 1 FROM packages
            WHERE packages.uuid = EXCLUDED.package_uuid AND packages.canonical_package_id IS NULL
              AND packages.catalog_metadata->'release_observations' @> jsonb_build_array(jsonb_build_object(
                'registry', EXCLUDED.locator->>'registry', 'version', EXCLUDED.locator->>'version', 'tree', EXCLUDED.tree,
                'status', 'verified_exact_tree', 'acquisition', 'verified_software_heritage_directory',
                'source', EXCLUDED.locator->>'source'))
          )
        SQL
        namespace_upgrade = <<~SQL.squish
          evidence_passages.locator->>'declaration_namespace' IS NULL
          AND EXCLUDED.locator->>'declaration_namespace' IS NOT NULL
        SQL
        docstring_upgrade = <<~SQL.squish
          evidence_passages.locator->>'source_role' IS NULL
          AND EXCLUDED.locator->>'source_role' = 'qualified_docstring'
        SQL
        readme_search_retirement = <<~SQL.squish
          EXCLUDED.locator->>'review_scope' = 'package_readme'
          AND EXCLUDED.locator->>'searchable' = 'false'
          AND evidence_passages.locator->>'searchable' = 'true'
          AND (evidence_passages.locator - 'searchable') = (EXCLUDED.locator - 'searchable')
        SQL
        locator_upgrade = [pinned_file_upgrade, reviewed_task_upgrade, archived_directory_upgrade].map { |check| "(#{check})" }.join(" OR ")
        <<~SQL
          INSERT INTO evidence_passages (#{columns}) SELECT #{columns} FROM eligible
          ON CONFLICT (id) DO UPDATE SET symbol = COALESCE(EXCLUDED.symbol, evidence_passages.symbol),
            locator = CASE WHEN (#{archived_directory_upgrade}) AND evidence_passages.locator->>'source_scope' = 'exact_bare_tree'
                           THEN evidence_passages.locator || EXCLUDED.locator || jsonb_build_object(
                             'source_observation', 'exact_bare_tree', 'bare_tree_source', evidence_passages.locator->'source')
                           WHEN #{locator_upgrade} THEN evidence_passages.locator || EXCLUDED.locator
                           WHEN #{docstring_upgrade} THEN evidence_passages.locator || jsonb_build_object(
                             'source_role', EXCLUDED.locator->'source_role')
                           WHEN #{namespace_upgrade} THEN evidence_passages.locator || jsonb_build_object(
                             'declaration_namespace', EXCLUDED.locator->'declaration_namespace')
                           WHEN #{readme_search_retirement} THEN evidence_passages.locator || jsonb_build_object('searchable', false)
                           ELSE evidence_passages.locator END
          WHERE evidence_passages.locator->'parser' IS NOT DISTINCT FROM EXCLUDED.locator->'parser'
            AND evidence_passages.excerpt = EXCLUDED.excerpt
            AND ((EXCLUDED.symbol IS NOT NULL AND evidence_passages.symbol IS DISTINCT FROM EXCLUDED.symbol)
                 OR #{locator_upgrade} OR #{namespace_upgrade} OR #{docstring_upgrade} OR #{readme_search_retirement})
          RETURNING id, (xmax = 0) AS new_row
        SQL
      end
      counts = connection.select_one(<<~SQL)
        #{eligibility}, written AS (#{insert})
        SELECT (SELECT count(*) FROM passage_intake) AS staged,
               count(*) AS eligible, count(*) FILTER (WHERE current) AS current,
               count(DISTINCT eligible.package_uuid) FILTER (WHERE current) AS current_uuids,
               count(*) FILTER (WHERE id = legacy_id OR id = versioned_id) AS already_present,
               (SELECT count(*) FROM written WHERE new_row) AS inserted,
               (SELECT count(*) FROM written WHERE NOT new_row) AS updated
        FROM eligible
      SQL
      counts["updated"] += repaired
      if ENV["JULIAPACKAGES_PASSAGE_CURRENT_ONLY"] == "1" && counts["staged"] != counts["current"]
        abort "Passage batch no longer matches the current catalog"
      end
      if counts["inserted"].positive? || counts["updated"].positive?
        Package.connection_pool.internal_metadata[DiscoverySignals::PROJECTION_KEY] = nil
      end
      connection.execute("DROP TABLE passage_intake")
      counts
    end
    puts counts.merge(bytes: bytes, shards: paths.size,
                      wall_seconds: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(3)).to_json
  end

  desc "List ordinary owners with a current registered release and no current passage"
  task passage_gaps: :environment do
    after = ENV["JULIAPACKAGES_PASSAGE_AFTER"]
    binds = [
      ActiveRecord::Relation::QueryAttribute.new("after", after.presence, ActiveRecord::Type::String.new),
      ActiveRecord::Relation::QueryAttribute.new("limit", after ? 256 : nil, ActiveRecord::Type::Integer.new)
    ]
    sql = Rails.root.join("db/passage_gaps.sql").read
    row = JSON.parse(EvidencePassage.connection.select_value(sql, "Passage gaps", binds))
    puts (after ? row : row.fetch("missing")).to_json
  end

  desc "Count exact source passages and their registered release coverage"
  task passage_coverage: :environment do
    counts = JSON.parse(EvidencePassage.connection.select_value(Rails.root.join("db/passage_coverage.sql").read))
    readmes = EvidencePassage.publisher_readmes(Package.all)
    measures = ["count(*)", "count(DISTINCT evidence_passages.package_uuid)", "COALESCE(sum(octet_length(excerpt)), 0)",
                "count(*) FILTER (WHERE locator->>'searchable' = 'true')"]
    current, owners, bytes, searchable = readmes.pick(*measures.map { |sql| Arel.sql(sql) })
    puts counts.merge(publisher_readmes: { current_passages: current, current_uuids: owners,
      excerpt_bytes: bytes, searchable_passages: searchable }).to_json
  end

  desc "Measure current projected passage coverage for a pinned catalog snapshot"
  task current_passage_coverage: :environment do
    expected = ENV.fetch("JULIAPACKAGES_PASSAGE_SNAPSHOT")
    receipt = Pathname.new(ENV.fetch("JULIAPACKAGES_DATA")).join("maintenance/catalog-refresh.json")
    active = -> { JSON.parse(receipt.read).fetch("catalog_sha256") }
    abort "Catalog snapshot differs from requested snapshot" unless expected == active.call

    counts = EvidencePassage.current_coverage
    abort "Catalog snapshot changed during measurement" unless expected == active.call

    puts({ catalog_revision: expected, cohorts: counts }.to_json)
  end
end
