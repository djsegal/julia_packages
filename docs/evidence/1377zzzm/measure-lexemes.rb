# Compare exact keyword matching with a bounded any-lexeme fallback.
controls = JSON.parse(File.read(ARGV.fetch(0))).fetch("cases")
connection = EvidencePassage.connection
results = controls.select { |row| %w[direct unsupported].include?(row.fetch("kind")) }.map do |control|
  uuid, query = control.values_at("uuid", "query")
  owner = Package.where(uuid: uuid)
  query_sql = connection.quote(query.downcase)
  words = connection.select_value("SELECT to_tsvector('english', #{query_sql})::text").scan(/'([a-z0-9_]+)':/).flatten
  any = connection.quote(words.join(" | "))
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  matches = EvidencePassage.publisher_readmes(owner).where(package_uuid: uuid)
    .where(EvidencePassage::PUBLISHER_README_SEARCHABLE)
    .where("to_tsvector('english', excerpt) @@ to_tsquery('english', ?)", words.join(" | "))
    .order(Arel.sql("ts_rank_cd(to_tsvector('english', excerpt), to_tsquery('english', #{any}), 32) DESC, evidence_passages.id"))
    .limit(3).to_a
  elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000
  required = control.fetch("required")
  cited = required.select do |line|
    matches.any? { |match| line.between?(*match.locator.values_at("first_line", "last_line")) }
  end
  control.slice("kind", "uuid", "query", "required").merge(
    "matched_lines" => cited, "sources" => matches.map { |match| match.locator.fetch("source") },
    "milliseconds" => elapsed.round(3))
end
puts JSON.pretty_generate(results)
