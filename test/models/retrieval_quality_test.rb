require "test_helper"
require "open3"

class RetrievalQualityTest < ActiveSupport::TestCase
  test "phrase winners respect exact registry conflicts, version, path, scope and ties" do
    package = packages(:one)
    first, second = SecureRandom.uuid, SecureRandom.uuid
    tree = "a" * 40
    registrations = [first, second].map do |registry|
      { "registry" => { "uuid" => registry }, "versions" => { "1.0" => { "git-tree-sha1" => tree } } }
    end
    conflict = { "registry" => first, "version" => "1.0", "tree" => tree }
    package.update!(catalog_metadata: { "latest_version" => "1.0", "registrations" => registrations,
                                        "release_identity_conflicts" => [conflict] })
    locator = { "registry" => second, "version" => "1.0", "path" => "docs/topic.md" }
    query = "elliptic filters"
    variants = { "conflict" => { "registry" => first }, "past" => { "version" => "0.9" },
                 "path" => { "path" => "src/topic.jl" }, "task" => { "review_scope" => "task" },
                 "tie-b" => {}, "tie-a" => {} }
    variants.each do |id, overrides|
      EvidencePassage.create!(id: id, package_uuid: package.uuid, tree: tree, kind: "paragraph",
                              excerpt: overrides.empty? ? query : "#{query} and #{query}",
                              locator: locator.merge(overrides))
    end
    candidates = ->(scope) { EvidencePassage.release_phrase_candidates(query, scope).limit(3).pluck(:package_uuid, :id) }
    assert_equal [[package.uuid, "tie-a"]], candidates.call(Package.all)
    evidence = ->(scope, uuid) { PackageTaskRanking.documentation(scope, [uuid], %w[ellipt filter]) }
    assert_equal({ package.uuid => "tie-a" }, evidence.call(Package.all, package.uuid))
    assert_empty evidence.call(Package.where.not(id: package.id), package.uuid)
    assert_empty evidence.call(Package.all, SecureRandom.uuid)
    assert_empty candidates.call(Package.where.not(id: package.id))
    package.update!(catalog_metadata: package.catalog_metadata.except("release_identity_conflicts"))
    assert_equal [[package.uuid, "conflict"]], candidates.call(Package.all)
    assert_equal({ package.uuid => "conflict" }, evidence.call(Package.all, package.uuid))
  end

  test "relevance ranks identity, name, description, and reviewed subject" do
    names = %w[Zebra ZebraTools PlainTools ReviewedTools LegacyTools]
    rows = names.map do |name|
      Package.create!(name: name, user_id: users(:one).id, uuid: SecureRandom.uuid, registered: true)
    end
    exact, named, described, reviewed, legacy = rows
    described.update!(description: "Zebra processing tools")
    category = Category.create!(name: "Zebra")
    reviewed.labels.create!(category: category, catalog_evidence: [{ "category" => "Zebra" }])
    legacy.labels.create!(category: category)
    scope = Package.where(id: rows.map(&:id))
    assert_equal exact, PackageDiscovery.search(scope, "Zebra.jl").first
    assert_equal exact, PackageSearch.call(scope, exact.uuid, shallow: false, sorted: false).first
    scope = scope.where.not(id: exact.id)
    [PackageDiscovery.search(scope, "Zebra"),
     PackageSearch.call(scope, "Zebra", shallow: false, sorted: false)].each do |relation|
      assert_equal [named.id, described.id, reviewed.id], relation.map(&:id)
      assert_equal ["Name prefix", "Description match", "Reviewed subject"], relation.map(&:search_reason)
    end
    assert_equal reviewed, PackageDiscovery.search(scope.where(id: reviewed.id), "Zebra").first
  end

  test "bounded discovery preserves English stems and falls back for a sparse scope" do
    category = Category.create!(name: "Zebra models")
    rows = %w[Stems Direct Also Other Tail].zip(["Zebra model", "Zebra models", "Zebra models", "Zebra models", nil]).map do |name, text|
      package = Package.create!(name: name, description: text, user_id: users(:one).id, registered: true,
                                uuid: SecureRandom.uuid, stars: name == "Stems" ? 100 : 0)
      package.labels.create!(category: category, catalog_evidence: [{}])
      package
    end
    query = "zebra models"
    scope = Package.where(id: rows.map(&:id))
    assert_not_includes Package.shallow_search(query).pluck(:id), rows.first.id
    full = PackageDiscovery.search(scope, query).to_a
    assert_equal rows.first.id, full.first.id
    assert_equal rows.last.id, full.last.id
    [scope, scope.where(id: [rows.first.id, rows.last.id]), scope.where.not(id: rows.first.id)].each do |visible|
      [1, 2, 3, 5].each do |limit|
        expected = PackageDiscovery.search(visible, query).limit(limit)
        actual = PackageDiscovery.search(visible, query, result_limit: limit).limit(limit)
        assert_equal expected.map { |r| [r.id, r.search_reason] }, actual.map { |r| [r.id, r.search_reason] }
      end
    end
  end

  test "task ranking uses reviewed capabilities and excludes the named alternative" do
    category = Category.find_or_create_by!(name: "Logging and observability")
    packages = %w[WorkConsole BatchMeter AnalysisResult].map do |name|
      Package.create!(name: name, user_id: users(:one).id, uuid: SecureRandom.uuid, registered: true)
    end
    anchor, candidate, incidental = packages
    [anchor, candidate].each do |package|
      package.labels.create!(category: category, catalog_evidence: [{
        "subcategory" => category.name, "rationale" => "Displays progress bars for batch jobs."
      }])
    end
    incidental.update!(description: "Analytical results of batch processing")
    scope = Package.where(id: packages.map(&:id))
    query = "alternative to WorkConsole for a progress bar during batch processing"
    results = PackageTaskRanking.search(scope, query).to_a

    assert_equal candidate.id, results.first.id
    assert_not_includes results.map(&:id), anchor.id
  end

  test "cached prose retains evidence, order, and pagination" do
    first = packages(:one)
    second = packages(:two)
    scope = Package.where(id: [first.id, second.id])
    results = PackageSearch.cached_prose(scope, "a prose query") do
      scope.in_order_of(:id, [second.id, first.id])
        .select("packages.*", "'Pinned release evidence' AS search_reason", "'test-passage' AS search_passage_id")
    end

    assert_equal [second.id, first.id], results.map(&:id)
    assert_equal "Pinned release evidence", results.first.search_reason
    assert_equal "test-passage", results.limit(1).offset(1).first.search_passage_id
  end

  test "cached prose puts the two leading lexical matches, then exact phrase owners, first" do
    lexical = 3.times.map { |index| Package.create!(name: "Lexical#{index}", user_id: users(:one).id, uuid: SecureRandom.uuid) }
    phrase = Package.create!(name: "PhraseOwner", user_id: users(:one).id, uuid: SecureRandom.uuid)
    scope = Package.where(id: [*lexical, phrase].map(&:id))
    results = PackageSearch.cached_prose(scope, "another prose query") do |preference|
      preference[:phrases] = { phrase.uuid => "outside", lexical.first.uuid => "inside" }
      scope.in_order_of(:id, lexical.map(&:id)).select("packages.*", "'Package text match' AS search_reason")
    end

    assert_equal [lexical[0], lexical[1], phrase, lexical[2]].map(&:id), results.map(&:id)
    assert_equal "outside", results.third.search_passage_id
    assert_equal "Pinned release evidence", results.third.search_reason
  end

  test "a bounded search includes an out-of-window phrase and respects the filtered scope" do
    items = 6.times.map { |i| Package.create!(name: "Owner#{i}", user_id: users(:one).id, uuid: SecureRandom.uuid) }
    scope = Package.where(id: items.first(5).map(&:id))
    rows = PackageSearch.cached_prose(scope, "short phrase", result_limit: 4) do |preference|
      preference[:phrases] = {items.last.uuid => "excluded", items[4].uuid => "included"}
      scope.in_order_of(:id, items.map(&:id))
    end
    assert_equal [0, 1, 4, 2].map { |i| items[i].id }, rows.map(&:id)
    assert_equal "included", rows.third.search_passage_id
  end

  test "short capability queries can find packages without literal phrase matches" do
    relevant = Package.create!(name: "PredictionTools", description: "Gaussian processes for regression",
                               user_id: users(:one).id, registered: true, uuid: SecureRandom.uuid)
    scope = Package.where(id: relevant.id)
    assert_equal [relevant.id], PackageTaskRanking.search(scope, "predictive uncertainty").map(&:id)
  end

  test "a registered adjacent spelling stays eligible even with weak trigrams" do
    package = Package.create!(name: "Sundials", user_id: users(:one).id, uuid: SecureRandom.uuid, registered: true)
    result = PackageSearch.call(Package.where(id: package.id), "Sundails", shallow: false, sorted: false).first
    assert_equal package, result
    assert_equal "Similar name", result.search_reason
  end

  test "a declaration mentioning a macro or mutating function does not define it" do
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    metadata = { "latest_version" => "2.0", "registrations" => [{
      "registry" => { "uuid" => registry }, "versions" => { "2.0" => { "git-tree-sha1" => tree } }
    }] }
    owner, author, consumer = %w[Definition Manual Client].map do |name|
      Package.create!(name: name, user_id: users(:one).id, uuid: SecureRandom.uuid, registered: true, catalog_metadata: metadata)
    end
    scope = Package.where(id: [owner, author, consumer])
    %w[@stamp stamp!].each do |binding|
      base = { tree: tree, locator: { "registry" => registry, "version" => "2.0", "path" => "src/main.jl" } }
      EvidencePassage.create!(**base, id: "owner-#{binding}", package_uuid: owner.uuid, symbol: binding,
        kind: "declaration", excerpt: "#{binding}(x)")
      EvidencePassage.create!(**base, id: "example-#{binding}", package_uuid: author.uuid, symbol: binding,
        kind: "example", excerpt: "#{binding}(y)")
      EvidencePassage.create!(**base, id: "client-#{binding}", package_uuid: consumer.uuid, symbol: "demo",
        kind: "declaration", excerpt: "demo(x) = #{binding}(#{binding}(x))")
      results = EvidencePassage.search(binding, packages: scope, distinct_packages: true)
      assert_equal [owner.uuid, author.uuid, consumer.uuid], results.pluck(:package_uuid)
      assert_equal [author.uuid, consumer.uuid], EvidencePassage.search(binding,
        packages: scope.where.not(id: owner.id), distinct_packages: true).pluck(:package_uuid)
    end
  end

  test "a pasted qualified call can identify its package owner" do
    package = Package.create!(name: "TinyCsv", user_id: users(:one).id, uuid: SecureRandom.uuid, registered: true)
    query = 'TinyCsv.read("file.csv")'
    assert PackageDiscovery.evidence_query?(query)
    matches = PackageSearch.call(Package.where(id: package.id), query, shallow: false, sorted: false)
    assert_equal package, matches.first
  end

  test "current passage coverage counts each exact release and classifies source cohorts" do
    package = Package.find(packages(:one).id)
    tree = "a" * 40
    registry = "23338594-aafe-5451-b93e-139f81909106"
    package.update!(catalog_metadata: { "subdir" => "packages/Example", "latest_version" => "2.0", "registrations" => [{
      "registry" => { "uuid" => registry },
      "versions" => { "2.0" => { "git-tree-sha1" => tree } }
    }] })
    base = { package_uuid: package.uuid, tree: tree, kind: "example", excerpt: "using Example" }
    EvidencePassage.create!(**base, id: "current", locator: { "registry" => registry, "version" => "2.0" })
    EvidencePassage.create!(**base, id: "retained", locator: { "registry" => registry, "version" => "1.0" })
    result = EvidencePassage.current_coverage.find { |row| row.fetch("cohort") == "monorepo" }
    assert_equal [1, 1, 1], result.values_at("eligible_uuids", "covered_uuids", "passages")

    metadata = package.catalog_metadata
    metadata["latest_version"] = "3.0"
    metadata["registrations"].first.fetch("versions")["3.0"] = { "git-tree-sha1" => "b" * 40 }
    package.update!(catalog_metadata: metadata)
    result = EvidencePassage.current_coverage.find { |row| row.fetch("cohort") == "monorepo" }
    assert_equal [1, 0, 0], result.values_at("eligible_uuids", "covered_uuids", "passages")
    assert EvidencePassage.exists?("current")
  end

  test "task fusion keeps exact identities and ignores stale or missing semantic evidence" do
    old_port = ENV["JULIAPACKAGES_SEMANTIC_PORT"]
    old_candidates = PackageSearch.method(:semantic_candidates)
    ENV["JULIAPACKAGES_SEMANTIC_PORT"] = "3779"
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    lexical = Package.create!(name: "Turbine", description: "turbine calibration tools",
                              user_id: users(:one).id, uuid: SecureRandom.uuid, registered: true)
    semantic = Package.create!(name: "Rotor", user_id: users(:one).id, uuid: SecureRandom.uuid,
                               registered: true, catalog_metadata: {
                                 "latest_version" => "2.0", "registrations" => [{
                                   "registry" => { "uuid" => registry },
                                   "versions" => { "2.0" => { "git-tree-sha1" => tree } }
                                 }]
                               })
    current = "c" * 64
    stale = "d" * 64
    [current, stale].zip(["2.0", "1.0"]).each do |id, version|
      EvidencePassage.create!(id: id, package_uuid: semantic.uuid, tree: tree, kind: "example",
                              excerpt: "using Rotor", locator: { "version" => version, "registry" => registry })
    end
    scope = Package.where(id: [lexical.id, semantic.id])
    search = ->(query, **options) { PackageSearch.call(scope, query, shallow: false, sorted: false, **options).to_a }
    PackageSearch.define_singleton_method(:semantic_candidates) { |*| [stale, current] }
    matches = search.call("turbine calibration")
    assert_equal [lexical.id, semantic.id], matches.map(&:id)
    assert_equal "Semantic release evidence", matches.last.search_reason
    assert_equal current, matches.last.search_passage_id
    assert_equal [lexical.id, semantic.id], search.call("turbine calibration?").map(&:id)
    assert_equal [lexical.id], search.call("turbine calibration", filtered: true).map(&:id)
    assert_equal [lexical.id], search.call("Turbine").map(&:id)
    assert_empty search.call("guarantee lossless throttling for imaginary quadratures")
    [[], [stale]].each do |candidates|
      PackageSearch.define_singleton_method(:semantic_candidates) { |*| candidates }
      assert_equal [lexical.id], search.call("turbine calibration").map(&:id)
    end
  ensure
    PackageSearch.define_singleton_method(:semantic_candidates, old_candidates)
    ENV["JULIAPACKAGES_SEMANTIC_PORT"] = old_port
  end

  test "frozen import replay counts the original cohort and rejects snapshot drift" do
    python = <<~PY
      import io, json, runpy
      from unittest.mock import patch

      benchmark = runpy.run_path("bin/search_benchmark.py")
      rows = [{**row, "targets": targets} for row, targets in benchmark["cohort"]()]
      summary = benchmark["metrics"](rows)
      assert (summary["queries"], summary["identity_total"], summary["task_total"]) == (40, 10, 14)
      assert summary["task_top_five"] == 6

      class Drift:
          def open(self, request, timeout):
              assert request.full_url.startswith("http://127.0.0.1:3778/")
              assert request.get_header("Ahoy-visit")
              return io.StringIO(json.dumps({"catalog_revision": "new", "packages": []}))

      with patch.dict(benchmark["replay"].__globals__, build_opener=lambda *args: Drift()):
          try:
              benchmark["replay"](3778, "old")
          except ValueError as error:
              assert "expected catalog old, got new" in str(error)
          else:
              raise AssertionError("snapshot drift accepted")
    PY
    output, status = Open3.capture2e("python3", "-c", python, chdir: Rails.root.to_s)
    assert status.success?, output
  end

  test "reviewed explanations cite fixed evidence and invalidate only affected claims" do
    previous_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    guide = TaskComparison::GUIDES.fetch("automatic-differentiation")
    approvals = TaskComparison::CLAIMS.values.first(2)
    responses = approvals.map do |approval|
      citation = approval.fetch("citation")
      package = packages(:one).dup
      package.uuid = citation.fetch("uuid")
      package.slug = citation.fetch("uuid")
      metadata = { "latest_version" => citation.fetch("version"), "registrations" => [{
        "registry" => { "uuid" => citation.fetch("registry") },
        "versions" => { citation.fetch("version") => { "git-tree-sha1" => citation.fetch("tree") } }
      }] }
      package.catalog_metadata = metadata
      package.save!
      [package, citation]
    end
    evidence = responses.map do |package, citation|
      locator = citation.except("uuid", "url", "tree", "reviewed_on")
      locator["commit"] = locator.fetch("source")[%r{/blob/([0-9a-f]{40})/}, 1]
      locator["source_scope"] = "exact_release_locator"
      excerpt = if package.uuid == "f6369f11-7733-5829-9624-2563aa707210"
        <<~TEXT.chomp
          ForwardDiff is an implementation of [forward mode automatic
          differentiation](https://en.wikipedia.org/wiki/Automatic_differentiation) (AD) in
          Julia. There are two key components of this implementation: the `Dual` type, and the API.
        TEXT
      else
        File.read(Rails.root.join("docs/evidence/retrieval-eval/zygote-excerpt.txt")).chomp
      end
      EvidencePassage.create!(id: citation.fetch("url").split("/").last, package_uuid: package.uuid,
                              tree: citation.fetch("tree"), kind: "paragraph", locator: locator, excerpt: excerpt)
    end
    explanations = responses.map { |package, _| TaskComparison.evidence(package, guide).fetch("explanation") }
    assert_equal approvals.map { |approval|
      citation = approval.fetch("citation")
      "In #{citation.fetch('name')} #{citation.fetch('version')}, #{approval.fetch('statement')}"
    }, explanations.pluck("text")
    assert_equal approvals.pluck("citation"), explanations.pluck("citation")

    evidence.first.update!(excerpt: "Unreviewed replacement")
    refute TaskComparison.evidence(responses.first.first, guide).key?("explanation")
    assert_equal explanations.last, TaskComparison.evidence(responses.last.first, guide).fetch("explanation")

    package = responses.last.first
    metadata = package.catalog_metadata
    metadata["latest_version"] = "9.0.0"
    metadata["registrations"].first.fetch("versions")["9.0.0"] = { "git-tree-sha1" => "a" * 40 }
    package.update!(catalog_metadata: metadata)
    assert_equal explanations.last.fetch("citation").fetch("version"), TaskComparison.evidence(package, guide).fetch("version")
    refute TaskComparison.evidence(package, guide).key?("explanation")
  ensure
    Rails.cache = previous_cache
  end
  test "a specialist can add a missing capability without dropping distinct coverage or changing the first pair" do
    rows = [
      [1, "one", 1.0, %w[network]],
      [2, "two", 0.9, %w[network]],
      [3, "three", 0.8, %w[network]],
      [4, "four", 0.7, %w[network]],
      [5, "five", 0.6, %w[cluster]],
      [6, "six", 0.59, %w[network segment]]
    ]
    ranked = PackageTaskRanking.diversify_matches(rows, %w[network cluster segment])
    assert_equal [1, 2, 3, 5, 6, 4], ranked.map(&:first)
    assert_equal (1..6).to_a, rows.map(&:first)
  end

  test "one incidental term or an unrelated result cannot displace a useful match" do
    rows = 5.times.map { |i| [i, i.to_s, 1.0, %w[network]] }
    rows << [5, "other", 0.99, %w[segment]]
    rows << [6, "weak", 0.01, %w[network segment]]
    assert_equal rows, PackageTaskRanking.diversify_matches(rows, %w[network segment])
  end

  test "long tasks retrieve a specialist outside the popularity shortlist within the requested scope" do
    names = %w[ArchiveDesk ArchiveHelper RemoteArchive]
    specialist, incidental, excluded = names.map do |name|
      Package.create!(name: name, user_id: users(:one).id, uuid: SecureRandom.uuid, registered: true)
    end
    specialist.update!(description: "Decode damaged archive headers")
    incidental.update!(description: "Decode messages", stars: 50000)
    excluded.update!(description: "Decode damaged archive headers", stars: 100000)
    scope = Package.where(id: [specialist.id, incidental.id])
    query = "decode damaged archive headers"
    assert_equal [[specialist.id, specialist.uuid]], PackageTaskRanking.specific_tasks(scope, query)
    results = PackageTaskRanking.search(scope, query).to_a
    assert_includes results, specialist
    assert_not_includes results, excluded
    assert_equal results.uniq, results
  end

  test "repetition and a single incidental match cannot supply two distinct search terms" do
    row = Package.create!(name: "TextCollector", description: "harvest harvest harvest",
      user_id: users(:one).id, uuid: SecureRandom.uuid, registered: true)
    scope = Package.where(id: row.id)
    assert_empty PackageTaskRanking.specific_tasks(scope, "harvest harvest seasonal produce")
    assert_nil PackageTaskRanking.specific_tasks(scope, "harvest harvest harvest harvest")
  end
end
