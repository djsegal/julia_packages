require "test_helper"

class ReleaseEvidenceTest < ActiveSupport::TestCase
  REGISTRY = "23338594-aafe-5451-b93e-139f81909106"
  TREE = "a" * 40
  OLD_TREE = "b" * 40
  SNAPSHOT = "c" * 64

  setup do
    @package = packages(:one)
    @registration = {
      "registry" => { "uuid" => REGISTRY, "name" => "General" },
      "versions" => { "1.0.0" => { "git-tree-sha1" => OLD_TREE }, "2.0.0" => { "git-tree-sha1" => TREE } },
    }
    @package.update!(catalog_metadata: { "latest_version" => "2.0.0", "registrations" => [@registration] })
  end

  test "an indexed release manual provides an attributable example" do
    locator = { "registry" => REGISTRY, "version" => "2.0.0", "path" => "docs/src/start.md",
                "first_line" => 5, "last_line" => 6, "blob" => "d" * 40 }
    passage = EvidencePassage.create!(id: "e" * 64, package_uuid: @package.uuid, tree: TREE,
      kind: "example", locator: locator, excerpt: "using Publisher")
    EvidencePassage.create!(id: "f" * 64, package_uuid: @package.uuid, tree: OLD_TREE,
      kind: "example", locator: locator.merge("version" => "1.0.0"), excerpt: "using OldPublisher")

    example = @package.documented_examples.sole
    assert_equal [TREE, "using Publisher", "/evidence/#{passage.id}", [5, 6]],
      example.values_at("tree", "code", "source", "lines")
    assert_nil example["observation"]
  end

  test "build states preserve success, pending, timeout, infrastructure error and failed phase" do
    assert_equal "Pending", @package.build_status(nil)
    assert_equal "Pending", @package.build_phase_status(nil, "install")
    receipt = { "install" => true, "precompile" => true, "load" => true }
    assert_equal "Loaded", @package.build_status(receipt)
    assert_equal %w[Passed Passed Passed Unmeasured],
      %w[install precompile load test].map { |phase| @package.build_phase_status(receipt, phase) }
    {
      "Timed out" => { "failure_class" => "timeout" },
      "Infrastructure error" => { "failure_class" => "missing_result" },
      "Failed at load" => { "failure_class" => "load_ErrorException", "failure_phase" => "load" }
    }.each { |state, build| assert_equal state, @package.build_status(build) }
    assert_equal "Failed", @package.build_phase_status({ "failure_phase" => "load" }, "load")
  end

  test "only an exact example observation can claim execution on the selected runtime and platform" do
    release = { "uuid" => @package.uuid, "version" => "2.0.0", "tree" => TREE, "registry" => REGISTRY }
    observation = { "release" => release, "state" => "verified", "julia" => "1.13.5", "platform" => "arm64-apple-darwin27.2.0" }
    example = release.merge("observation" => observation)
    assert_equal observation, @package.example_observation(example, runtime: "1.13.5", platform: observation["platform"])
    assert_nil @package.example_observation(example, runtime: "1.12.0")
    assert_nil @package.example_observation(example, platform: "x86_64-linux-gnu")
    assert_nil @package.example_observation(example.merge("tree" => OLD_TREE))
    assert_nil @package.example_observation(example.merge("observation" => observation.merge("release" => release.merge("registry" => "other"))))

    @package.catalog_metadata["documented_example"] = example.merge("code" => "using Example")
    assert_equal observation, @package.documented_examples(runtime: "1.13.5", platform: observation["platform"]).sole["observation"]
    filtered = @package.documented_examples(runtime: "1.12.0", platform: observation["platform"]).sole
    assert_equal "using Example", filtered["code"]
    assert_nil filtered["observation"]
  end

  test "shipped examples match the Julia runtime and documented module blob" do
    @package.catalog_metadata.merge!(
      "stdlib" => { "julia_version" => "1.13.5", "julia_commit" => TREE },
      "description_evidence" => { "module_blob" => OLD_TREE }
    )
    observation = { "julia" => "1.13.5", "julia_runtime_commit" => TREE, "platform" => "test-platform" }
    example = { "scope" => "shipped_runtime", "module_blob" => OLD_TREE, "observation" => observation }
    assert_equal observation, @package.example_observation(example)
    assert_nil @package.example_observation(example.merge("module_blob" => TREE))
  end

  test "stored source diff and declarations survive newer releases and evidence edits" do
    coordinates = { before: ["1.0.0", OLD_TREE], after: ["2.0.0", TREE] }
    fields = coordinates.values.map do |version, tree|
      { "registry" => REGISTRY, "version" => version, "tree" => tree,
        "changelogs" => [{ "path" => "NEWS.md", "blob" => tree }] }
    end
    Dir.mktmpdir do |root|
      data = Zlib.gzip(@package.catalog_metadata.merge("uuid" => @package.uuid, "release_fields" => fields).to_json)
      pin = Digest::SHA256.hexdigest(data)
      folder = File.join(root, "snapshots", pin)
      FileUtils.mkdir_p(folder)
      File.write(File.join(folder, "manifest.json"), { snapshot: pin }.to_json)
      archive = File.join(folder, "catalog.jsonl.gz")
      File.binwrite(archive, data)
      original = ReleaseSelection.snapshot_difference(root, pin, @package.uuid, REGISTRY, **coordinates)
      assert_equal [["NEWS.md", OLD_TREE, TREE]], original.fetch(:files)
      @package.update!(catalog_metadata: { "latest_version" => "3.0.0" })
      assert_equal original, ReleaseSelection.snapshot_difference(root, pin, @package.uuid, REGISTRY, **coordinates)
      assert_nil ReleaseSelection.snapshot_difference(root, pin, @package.uuid, REGISTRY,
        before: coordinates.fetch(:before), after: ["2.0.0", OLD_TREE])
      # A valid gzip stream with the same length and timestamps can have different bytes.
      stamp = File.mtime(archive)
      data.setbyte(4, data.getbyte(4) ^ 1)
      File.binwrite(archive, data)
      File.utime(stamp, stamp, archive)
      assert_nil ReleaseSelection.snapshot_difference(root, pin, @package.uuid, REGISTRY, **coordinates)
    end
  end

  test "ambiguous advisory identity stays distinct from a checked release" do
    feed = { "registry" => REGISTRY, "releases" => { "2.0.0" => { "tree" => TREE, "advisory_ids" => [] } },
             "advisories" => {}, "withdrawn" => {}, "unclassified" => {},
             "identity_review" => { "JLSEC-2026-1" => { "claimed_name" => "Namesake" } } }
    @package.catalog_metadata["official_advisories"] = feed
    result = @package.official_advisory_status(REGISTRY, "2.0.0", TREE)
    assert_equal "identity_review", result.fetch(:match_status)
    assert_empty result.fetch(:advisories)
    assert_equal "JLSEC-2026-1", result.fetch(:identity_review).sole.fetch("id")
    assert_nil @package.official_advisory_status(REGISTRY, "2.0.0", OLD_TREE)
  end

  test "publisher moves and author declarations retain distinct provenance" do
    @package.repository_url = "https://github.com/NewOrg/Example.jl"
    moved = { "kind" => "publisher_repository_move", "uuid" => @package.uuid,
      "repository" => @package.repository_url, "previous_repository" => "https://github.com/OldOrg/Example.jl",
      "source" => "https://github.com/OldOrg/Example.jl/blob/#{"f" * 40}/README.md#L1",
      "declaration_blob" => "e" * 40, "destination_project" => { "uuid" => @package.uuid } }
    @package.catalog_metadata.merge!("source_history" => [moved, moved.merge("uuid" => "unrelated")],
      "release_fields" => [{ "registry" => REGISTRY, "version" => "2.0.0", "tree" => TREE,
        "project" => { "path" => "Project.toml", "blob" => "d" * 40, "authors" => ["Declared Author"] } }])
    ["NewOrg", "OldOrg"].each do |owner|
      result = @package.publisher_timeline(User.new(name: owner))
      assert_equal [moved], result.fetch(:moves)
      assert_equal ["Declared Author"], result.fetch(:releases).sole.fetch("authors")
    end
    assert_nil @package.publisher_timeline(User.new(name: "OtherOrg"))
  end

  test "census throughput uses elapsed receipt time and distinct roots" do
    Dir.mktmpdir do |root|
      directory = Pathname.new(root).join("build-census/campaign-1377zzzs")
      attempt = directory.join(SNAPSHOT, "attempts", "shard")
      attempt.mkpath
      directory.join("started-at").write("2026-12-13T10:00:00Z\n")
      directory.join("latest.json").write({ registry_generation: SNAPSHOT, eligible: 9, verified: 4, failed: 1, pending: 4 }.to_json)
      observed = { request: { uuid: @package.uuid, version: "2.0.0", registry_uuid: REGISTRY, tree: TREE } }
      attempt.join("receipt.json").write({
        fence: "loopback_denied_source_read_only_sibling_denied", observed_at: "2026-12-13T10:30:00Z",
        results: [observed, observed, { reason: "Julia slot busy" }]
      }.to_json)
      coverage = ReleaseSelection.campaign_coverage(root, generation: SNAPSHOT, include_throughput: true)
      assert_equal [9, 4, 1, 4], coverage.values_at("eligible", "verified", "failed", "pending")
      assert_equal [1, 2.0], coverage.values_at("attempted", "roots_per_hour")
    end
  end
end

class PublisherHistoryTest < ActionDispatch::IntegrationTest
  test "reviewed authors span publishers and a verified transfer appears on both namespaces" do
    reviews = JSON.parse(Rails.root.join("docs/evidence/vision1394c/reviewed-publisher-history.json").read)
    authors = reviews.fetch("authors").select { |author| author.fetch("login") == "quinnj" }
    move = reviews.fetch("moves").find { |entry| entry.fetch("uuid") == authors.first.fetch("uuid") }
    assert move
    previous = User.create!(name: "quinnj")
    current = User.create!(name: "JuliaData")
    authors.each_with_index do |record, index|
      registration = { "registry" => { "uuid" => record["registry"] },
                       "versions" => { record["version"] => { "git-tree-sha1" => record["tree"] } } }
      Package.create!(name: "AuthorProject#{index}", uuid: record.fetch("uuid"), user: current, registered: true,
        repository_url: (move["repository"] if index.zero?),
        catalog_metadata: { "registrations" => [registration], "release_fields" => [
          record.slice("registry", "version", "tree").merge("project" => record.slice("path", "blob"))
        ] })
    end

    get "/u/#{previous.slug}"
    assert_response :success
    assert_select "#author-history", text: "Reviewed authors across projects"
    assert_select "section[aria-labelledby=author-history] a[href='https://api.github.com/user/2896623']", text: "Jacob Quinn"
    assert_select "section[aria-labelledby=author-history] li", count: 3
    assert_select "a[href='#{move.fetch("source")}']", text: "Forge-verified repository transfer"

    get "/u/#{current.slug}"
    assert_response :success
    assert_select "a[href='#{move.fetch("source")}']", text: "Forge-verified repository transfer"
    assert_select "#author-history", count: 0

    package = Package.find_by!(uuid: move.fetch("uuid"))
    assert_not package.verified_history_release?(move.merge("tree" => "0" * 40))
    assert_not package.reviewed_author_declaration?(authors.first.merge("blob" => "0" * 40))
    fields = package.catalog_metadata.fetch("release_fields").sole
    fields.fetch("project")["blob"] = "0" * 40
    package.save!
    get "/u/#{previous.slug}"
    assert_select "section[aria-labelledby=author-history] li", count: 2
    assert_select "section[aria-labelledby=author-history] li", text: /AuthorProject0/, count: 0
  end
end
