require "csv"

namespace :catalog do
  desc "Stage and atomically import exact registered release passages"
  task passages: :environment do
    paths = if (input = ENV["JULIAPACKAGES_PASSAGES"])
      [[input, ENV["JULIAPACKAGES_PASSAGE_SHA256"]]]
    elsif (manifest = ENV["JULIAPACKAGES_PASSAGE_MANIFEST"])
      File.foreach(manifest, chomp: true).reject(&:blank?).map do |line|
        checksum, path = line.split(/\s+/, 2)
        abort "Expected SHA-256 and shard path in #{manifest}" unless /\A[a-f0-9]{64}\z/.match?(checksum) && path.present?

        [File.expand_path(path, File.dirname(manifest)), checksum]
      end
    else
      %w[1377j 1377k].map { |checkpoint| [Rails.root.join("docs/evidence", checkpoint, "guided-passages.jsonl"), nil] }
    end
    abort "No passage shards" if paths.empty?
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    bytes = paths.sum { |path, _| File.size(path) }
    connection = EvidencePassage.connection
    counts = EvidencePassage.transaction(requires_new: true) do
      connection.execute(<<~SQL)
        CREATE TEMP TABLE passage_intake (LIKE evidence_passages) ON COMMIT DROP
      SQL
      columns = "id, package_uuid, tree, kind, symbol, excerpt, locator"
      postgres = connection.raw_connection
      postgres.copy_data("COPY passage_intake (#{columns}) FROM STDIN WITH (FORMAT CSV)") do
        paths.each do |path, checksum|
          hasher = checksum && Digest::SHA256.new
          File.open(path, "r:UTF-8") do |file|
            while (line = file.gets(65_537))
              begin
                raise ArgumentError, "Passage exceeds 64 KiB" if line.bytesize > 65_536

                hasher&.update(line)
                evidence = JSON.parse(line)
                identity = evidence.values_at("uuid", "registry", "tree", "blob", "kind", "path", "first_line", "last_line")
                uuid, registry, tree, blob, kind, source_path, first_line, last_line = identity
                excerpt = evidence.fetch("excerpt")
                version = evidence.fetch("version")
                unless [uuid, registry].all? { |key| PackageSearch::UUID.match?(key) } &&
                       [tree, blob].all? { |hash| /\A[a-f0-9]{40}\z/.match?(hash) } &&
                       /\A\d[\w.+-]{0,62}\z/.match?(version) &&
                       %w[declaration example export heading paragraph].include?(kind) &&
                       source_path.is_a?(String) && source_path.split("/", -1).none? { |part| ["", ".", ".."].include?(part) } &&
                       first_line.is_a?(Integer) && last_line.is_a?(Integer) && first_line.positive? && last_line >= first_line &&
                       excerpt.is_a?(String) && evidence.fetch("sha256") == Digest::SHA256.hexdigest(excerpt)
                  raise ArgumentError, "Invalid release passage coordinate or excerpt"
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
                postgres.put_copy_data(CSV.generate_line([Digest::SHA256.hexdigest(identity.to_json),
                  uuid, tree, kind, evidence["symbol"], excerpt, locator.to_json]))
              rescue JSON::ParserError, KeyError, TypeError, ArgumentError => error
                raise ArgumentError, "#{path}:#{file.lineno}: #{error.message}"
              end
            end
          end
          raise ArgumentError, "Checksum mismatch for #{path}" if checksum && hasher.hexdigest != checksum
        end
      end
      connection.execute("CREATE UNIQUE INDEX ON passage_intake (id)")
      connection.execute("ANALYZE passage_intake")
      # One statement sees one registry snapshot, without locking the published catalog rows.
      eligibility = <<~SQL
        WITH coordinates AS MATERIALIZED (
          SELECT DISTINCT package_uuid, tree, locator->>'registry' AS registry, locator->>'version' AS version
          FROM passage_intake
        ), releases AS MATERIALIZED (
          SELECT coordinates.*, packages.catalog_metadata->>'latest_version' = coordinates.version AS current
          FROM coordinates JOIN packages ON packages.uuid = coordinates.package_uuid
          WHERE NOT packages.fixture_excluded AND packages.canonical_package_id IS NULL AND EXISTS (
            SELECT 1 FROM jsonb_array_elements(packages.catalog_metadata->'registrations') AS registration
            WHERE registration->'registry'->>'uuid' = coordinates.registry
              AND registration->'versions'->coordinates.version->>'git-tree-sha1' = coordinates.tree
              AND registration->'versions'->coordinates.version->>'yanked' IS DISTINCT FROM 'true'
          )
        ), eligible AS (
          SELECT intake.*, releases.current
          FROM passage_intake AS intake JOIN releases
            ON intake.package_uuid = releases.package_uuid AND intake.tree = releases.tree
           AND intake.locator->>'registry' = releases.registry AND intake.locator->>'version' = releases.version
        )
      SQL
      insert = if ENV["JULIAPACKAGES_PASSAGE_AUDIT"] == "1"
        "SELECT NULL AS id, false AS new_row WHERE false"
      else
        <<~SQL
          INSERT INTO evidence_passages (#{columns}) SELECT #{columns} FROM eligible
          ON CONFLICT (id) DO UPDATE SET symbol = EXCLUDED.symbol
          WHERE evidence_passages.locator->'parser' = EXCLUDED.locator->'parser'
            AND evidence_passages.excerpt = EXCLUDED.excerpt
            AND evidence_passages.symbol IS DISTINCT FROM EXCLUDED.symbol
          RETURNING id, (xmax = 0) AS new_row
        SQL
      end
      counts = connection.select_one(<<~SQL)
        #{eligibility}, written AS (#{insert})
        SELECT (SELECT count(*) FROM passage_intake) AS staged,
               count(*) AS eligible, count(*) FILTER (WHERE current) AS current,
               count(DISTINCT eligible.package_uuid) FILTER (WHERE current) AS current_uuids,
               count(stored.id) AS already_present, (SELECT count(*) FROM written WHERE new_row) AS inserted,
               (SELECT count(*) FROM written WHERE NOT new_row) AS updated
        FROM eligible LEFT JOIN evidence_passages AS stored ON stored.id = eligible.id
      SQL
      connection.execute("DROP TABLE passage_intake")
      counts
    end
    puts counts.merge(bytes: bytes, shards: paths.size,
                      wall_seconds: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(3)).to_json
  end

  desc "Count exact source passages and their registered release coverage"
  task passage_coverage: :environment do
    counts = EvidencePassage.connection.select_value(Rails.root.join("db/passage_coverage.sql").read)
    puts counts
  end
end
