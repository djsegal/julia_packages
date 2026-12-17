require "test_helper"

class PackageTaskRankingTest < ActiveSupport::TestCase
  test "quoted_words strips generic stop names case-insensitively and never emits empty SQL list" do
    assert_equal "''", PackageTaskRanking.quoted_words("read file TIME Data packages")
    assert_equal "''", PackageTaskRanking.quoted_words("")
    assert_equal "'json', 'yaml'", PackageTaskRanking.quoted_words("Read JSON and YAML files in Julia")
  end

  test "specific_tasks handles punctuation, stop-only queries, and 18 vs 19 token bounds without SQL errors" do
    scope = Package.all
    assert_empty PackageTaskRanking.specific_tasks(scope, "c++ & | ! ( ) : * <-> '").to_a
    assert_empty PackageTaskRanking.specific_tasks(scope, "read file").to_a
    nineteen = (1..19).map { |i| "raretoken#{i}" }.join(" ")
    assert_nil PackageTaskRanking.specific_tasks(scope, nineteen)
  end

  test "HTML routes language interop tasks through full search" do
    assert PackageDiscovery.evidence_query?("wrap C headers")
    assert PackageDiscovery.evidence_query?("Call R scripts")
    refute PackageDiscovery.evidence_query?("call overhead")
  end

  test "specific_tasks preserves 1-2 char technical tokens via GIN-backed metadata index" do
    c_wrap = Package.create!(
      name: "CHeaderWrapper",
      description: "Automatically wrap C header libraries for native calls",
      user_id: users(:one).id,
      uuid: SecureRandom.uuid,
      registered: true,
      stars: 200
    )
    r_call = Package.create!(
      name: "RBridgeTool",
      description: "Call R scripts and exchange dataframes with R",
      user_id: users(:one).id,
      uuid: SecureRandom.uuid,
      registered: true,
      stars: 200
    )
    scope = Package.where(id: [c_wrap.id, r_call.id])
    c_hits = PackageTaskRanking.specific_tasks(scope, "wrap C headers")
    r_hits = PackageTaskRanking.specific_tasks(scope, "call R scripts")
    assert_includes c_hits.map(&:first), c_wrap.id
    assert_includes r_hits.map(&:first), r_call.id
  end

  test "named match ignores unregistered spam names and deduplicate_unregistered collapses duplicate names and ids" do
    unreg_a = Package.create!(name: "TIMES", description: "generic", user_id: users(:one).id, uuid: SecureRandom.uuid, registered: false)
    unreg_b = Package.create!(name: "times", description: "generic", user_id: users(:one).id, uuid: SecureRandom.uuid, registered: false)
    reg_pkg = Package.create!(name: "RealPkg", description: "generic", user_id: users(:one).id, uuid: SecureRandom.uuid, registered: true)

    ordered = [
      [unreg_a.id, unreg_a.uuid, unreg_a.name, false],
      [unreg_a.id, unreg_a.uuid, unreg_a.name, false],
      [unreg_b.id, unreg_b.uuid, unreg_b.name, false],
      [reg_pkg.id, reg_pkg.uuid, reg_pkg.name, true],
      [reg_pkg.id, reg_pkg.uuid, reg_pkg.name, true]
    ]
    deduped = PackageTaskRanking.deduplicate_unregistered(ordered)
    assert_equal [[unreg_a.id, unreg_a.uuid], [reg_pkg.id, reg_pkg.uuid]], deduped
  end

  test "short topics retain lexical evidence when semantic retrieval is enabled" do
    ranking = ENV["JULIAPACKAGES_TASK_RANKING"]
    ENV["JULIAPACKAGES_TASK_RANKING"] = "1"
    original = ENV["JULIAPACKAGES_SEMANTIC_PORT"]
    ENV["JULIAPACKAGES_SEMANTIC_PORT"] = "3779"
    assert_nil PackageSearch.semantic_port("integer programming")
    assert_nil PackageSearch.semantic_port("stiff differential equations")
    assert_equal "3779", PackageSearch.semantic_port("fit a generalized mixed model")
  ensure
    ENV["JULIAPACKAGES_TASK_RANKING"] = ranking
    ENV["JULIAPACKAGES_SEMANTIC_PORT"] = original
  end

  test "task fusion retains lexical evidence and adds unique semantic matches" do
    lexical = [[1, "one"], [2, nil], [3, nil], [4, nil]]
    dense = [[2, "two"], [5, "five"], [1, "other"]]
    assert_equal [[1, "one"], [2, "two"], [3, nil], [4, nil], [5, "five"]],
                 PackageTaskRanking.fuse_passages(lexical, dense)
    assert_equal lexical, PackageTaskRanking.fuse_passages(lexical, [])
    assert_equal dense, PackageTaskRanking.fuse_passages([], dense)
  end

  test "fuse_direct pins slot 1, fuses consensus and direct hits, and breaks ties deterministically" do
    rows = [
      [10, "u10", 5.0, [], "Lead", true],
      [20, "u20", 4.0, [], "MainSecond", true],
      [30, "u30", 3.0, [], "Consensus", true],
      [40, "u40", 2.0, [], "UnregA", false]
    ]
    direct = [
      [50, "u50", "DirectTop", true],
      [30, "u30", "Consensus", true],
      [60, "u60", "UnregA", false]
    ]
    fused = PackageTaskRanking.fuse_direct(rows, direct, expanded: false, topics: false)
    assert_equal 10, fused.first.first
    assert_equal 30, fused[1].first
    assert_includes fused.first(5).map(&:first), 50
    assert_includes fused.first(5).map(&:first), 20
    # Second unregistered "UnregA" (id 60) must be collapsed against earlier UnregA (id 40) or vice versa (only one kept)
    assert_equal 1, (fused.map(&:first) & [40, 60]).size
    # Identical inputs always yield identical order
    assert_equal fused, PackageTaskRanking.fuse_direct(rows, direct, expanded: false, topics: false)
  end

  test "PackageSearch.fuse_task handles lexical-empty semantic fallback and empty preferred safely" do
    tree = "b" * 40
    reg_uuid = SecureRandom.uuid
    p1 = Package.create!(
      name: "SemanticFirst",
      user_id: users(:one).id,
      uuid: SecureRandom.uuid,
      registered: true,
      catalog_metadata: { "latest_version" => "1.0", "registrations" => [{ "registry" => { "uuid" => reg_uuid }, "versions" => { "1.0" => { "git-tree-sha1" => tree } } }] }
    )
    p2 = Package.create!(
      name: "SemanticSecond",
      user_id: users(:one).id,
      uuid: SecureRandom.uuid,
      registered: true,
      catalog_metadata: { "latest_version" => "1.0", "registrations" => [{ "registry" => { "uuid" => reg_uuid }, "versions" => { "1.0" => { "git-tree-sha1" => tree } } }] }
    )
    ep1 = EvidencePassage.create!(id: "a" * 64, package_uuid: p1.uuid, tree: tree, kind: "paragraph", excerpt: "first", locator: { "registry" => reg_uuid, "version" => "1.0", "path" => "docs/a.md" })
    ep2 = EvidencePassage.create!(id: "c" * 64, package_uuid: p2.uuid, tree: tree, kind: "paragraph", excerpt: "second", locator: { "registry" => reg_uuid, "version" => "1.0", "path" => "docs/b.md" })

    scope = Package.where(id: [p1.id, p2.id])
    empty_matches = scope.none

    # Empty semantic candidates -> nil (no WHERE 1=0 wipe)
    orig = PackageSearch.method(:semantic_candidates)
    begin
      PackageSearch.define_singleton_method(:semantic_candidates) { |_q, _p| [] }
      assert_nil PackageSearch.fuse_task(scope, empty_matches, "packages.id", "paraphrase", 9999)

      # Non-empty semantic candidates with empty lexical -> returns semantic order [p2, p1]
      PackageSearch.define_singleton_method(:semantic_candidates) { |_q, _p| [ep2.id, ep1.id] }
      combined, preferred, semantic = PackageSearch.fuse_task(scope, empty_matches, "packages.id", "paraphrase", 9999)
      assert_equal [p2.id, p1.id], preferred
      assert_equal [p1.id, p2.id].sort, combined.pluck(:id).sort
      assert_equal({ p2.uuid => ep2.id, p1.uuid => ep1.id }, semantic)
    ensure
      PackageSearch.define_singleton_method(:semantic_candidates, orig)
    end
  end

  test "passage_candidates recovers registered documentation specialists for sparse queries" do
    pkg = Package.create!(
      name: "FilterKit",
      description: "Signal tools",
      user_id: users(:one).id,
      uuid: SecureRandom.uuid,
      registered: true,
      stars: 100
    )
    EvidencePassage.create!(
      id: "d" * 64,
      package_uuid: pkg.uuid,
      tree: "e" * 40,
      kind: "paragraph",
      excerpt: "Design a Butterworth lowpass digital filter for sensor traces.",
      locator: { "version" => "1.0", "path" => "docs/filters.md" }
    )
    hits = PackageTaskRanking.passage_candidates(Package.where(id: pkg.id), %w[butterworth lowpass sensor])
    assert_equal [[pkg.id, pkg.uuid]], hits
  end
end
