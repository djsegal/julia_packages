# Run from Rails with bundle exec rails runner docs/evidence/1377d/replay.rb.
# Point JULIAPACKAGES_BASELINE_SEARCH at git show e79d1214:app/services/package_search.rb.
path = ENV.fetch("JULIAPACKAGES_BASELINE_SEARCH")
baseline = Module.new.module_eval(File.read(path) + "\nPackageSearch\n", path)
cohort = File.foreach("docs/evidence/1377c/search-baseline.jsonl").filter_map do |line|
  row = JSON.parse(line)
  row.values_at("intent", "query") if row["query"]
end
if File.file?("docs/evidence/1377d/held-out.tsv")
  File.foreach("docs/evidence/1377d/held-out.tsv").drop(1).each do |line|
    intent, query = line.split("\t", 3)
    cohort << [intent, query]
  end
end
engines = { baseline: baseline, passages: PackageSearch }
Package.transaction(isolation: :repeatable_read) do
  revision = JSON.parse(File.read(File.join(ENV.fetch("JULIAPACKAGES_DATA"), "maintenance", "catalog-refresh.json")))
  puts JSON.generate(revision.merge("rows" => Package.count, "verified" => Package.where.not(uuid: nil).count,
                                    "passages" => EvidencePassage.count))
  Package.uncached do
    cohort.each_with_index do |(intent, query), index|
      order = index.even? ? engines.to_a : engines.to_a.reverse
      order.each do |name, engine|
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        rows = engine.call(Package.all, query, shallow: false, sorted: false).limit(5).to_a
        evidence = EvidencePassage.for_results(rows)
        ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1_000
        puts JSON.generate(engine: name, intent: intent, query: query, ms: ms.round(1),
                           slugs: rows.map(&:slug),
                           evidence: rows.map { |row| evidence[row.try(:search_passage_id)]&.evidence&.slice(
                             "uuid", "version", "tree", "path", "first_line", "last_line", "blob", "kind", "symbol") })
      end
    end
  end
end
