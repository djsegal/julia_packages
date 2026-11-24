require "test_helper"
require "open3"

class RetrievalQualityTest < ActiveSupport::TestCase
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

  test "a registered adjacent spelling stays eligible even with weak trigrams" do
    package = Package.create!(name: "Sundials", user_id: users(:one).id, uuid: SecureRandom.uuid, registered: true)
    result = PackageSearch.call(Package.where(id: package.id), "Sundails", shallow: false, sorted: false).first
    assert_equal package, result
    assert_equal "Similar name", result.search_reason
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
end
