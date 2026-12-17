require "test_helper"
require "rake"
require "tmpdir"

class EvidencePassagesTest < ActiveSupport::TestCase
  test "bundled comparison citations match their configured source and excerpt" do
    claims = TaskComparison::GUIDES.values.flat_map { |guide| guide.fetch("packages").values }.index_by { |row| row["passage"] }
    rows = Rails.root.join("docs/evidence/comparison-sources.jsonl").each_line.map { |line| JSON.parse(line) }
    assert_not_empty rows
    rows.each do |row|
      identity = row.values_at(*EvidencePassage::COORDINATE_FIELDS)
      identity.concat(row.values_at("start_byte", "end_byte")) if row.key?("start_byte")
      claim = claims.fetch(Digest::SHA256.hexdigest(identity.to_json))
      assert_equal claim.values_at("registry", "version", "tree", "blob", "path"), row.values_at("registry", "version", "tree", "blob", "path")
      assert_equal row["sha256"], Digest::SHA256.hexdigest(row.fetch("excerpt"))
      assert_operator claim.fetch("proof_lines").first, :<=, row["first_line"]
      assert_operator claim.fetch("proof_lines").last, :>=, row["last_line"]
    end
  end

  test "uses the broad Bayesian inference evidence for general questions" do
    expected = EvidencePassage::REVIEWED_TASK_IDS.fetch("bayesian_inference_frameworks")
    assert_equal 4, expected.length
    ["bayesian inference", "estimate a Bayesian posterior", "Bayesian probabilistic programming in Julia"].each do |query|
      assert_equal expected, EvidencePassage.reviewed_task_ids(query)
    end
    ["bayesian inference with variational message passing", "bayesian inference on a GPU", "compare Turing and Gen"].each do |query|
      assert_empty EvidencePassage.reviewed_task_ids(query) & expected
    end
  end

  test "counts pinned GitHub locators only within the exact current release" do
    package = packages(:one)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    package.update!(catalog_metadata: {
      "latest_version" => "2.0", "registrations" => [{
        "registry" => { "uuid" => registry },
        "versions" => { "1.0" => { "git-tree-sha1" => tree }, "2.0" => { "git-tree-sha1" => tree } }
      }]
    })
    commit = "b" * 40
    locator = { "registry" => registry, "version" => "2.0", "commit" => commit,
                "source" => "https://github.com/example/project/blob/#{commit}/README.md" }
    variants = [locator, locator.except("commit"), locator.except("source"), locator.merge("commit" => "invalid"),
                locator.merge("source" => "https://example.com/blob/file"), locator.merge("version" => "1.0")]
    variants.each_with_index do |record, i|
      EvidencePassage.create!(package_uuid: package.uuid, tree: tree, kind: "paragraph",
                              id: "pin-#{i}", excerpt: "Example #{i}", locator: record)
    end
    counts = JSON.parse(EvidencePassage.connection.select_value(Rails.root.join("db/passage_coverage.sql").read))
    assert_equal 5, counts.fetch("current_passages")
    assert_equal 1, counts.fetch("historical_non_yanked_passages")
    assert_equal 1, counts.fetch("current_pinned_github_passages")
  end

  test "excludes evidence for the contradictory registry coordinate and retains its stored passage" do
    package = packages(:one)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    package.update!(catalog_metadata: {
      "latest_version" => "2.0", "registrations" => [{
        "registry" => { "uuid" => registry },
        "versions" => { "1.0" => { "git-tree-sha1" => tree }, "2.0" => { "git-tree-sha1" => tree } }
      }],
      "readme_source_conflict" => { "release_project_conflict" => { "registry" => registry, "release" => "2.0", "tree" => tree } }
    })
    base = { package_uuid: package.uuid, tree: tree, kind: "paragraph", excerpt: "An exact archive excerpt" }
    EvidencePassage.create!(**base, id: "foreign-release", locator: { "registry" => registry, "version" => "2.0" })
    EvidencePassage.create!(**base, id: "historical-release", locator: { "registry" => registry, "version" => "1.0" })
    owners = Package.where(id: package.id)
    coverage = lambda do
      connection = EvidencePassage.connection
      report = JSON.parse(connection.select_value(Rails.root.join("db/passage_coverage.sql").read))
      gaps = Rails.root.join("db/passage_gaps.sql").read.gsub("$1", "NULL").gsub("$2", "NULL")
      missing = JSON.parse(connection.select_value(gaps)).fetch("missing")
      [report.fetch("current_passages"), report.fetch("historical_non_yanked_passages"),
       EvidencePassage.current_coverage.sum { |row| row.fetch("passages") }, missing.include?(package.uuid)]
    end
    assert_equal [0, 1, 0, true], coverage.call
    assert EvidencePassage.exists?("foreign-release")
    assert_empty EvidencePassage.release_scope(owners, nil)
    assert_equal ["historical-release"], EvidencePassage.release_scope(owners, "1.0").pluck(:id)
    assert_equal ["historical-release"], EvidencePassage.attributable.where(package_uuid: package.uuid).pluck(:id)
    metadata = package.catalog_metadata.except("readme_source_conflict")
    metadata["release_identity_conflicts"] = [{ "registry" => registry, "version" => "2.0", "tree" => tree }]
    package.update!(catalog_metadata: metadata)
    assert_empty EvidencePassage.release_scope(owners, nil)
    assert_equal ["historical-release"], EvidencePassage.attributable.where(package_uuid: package.uuid).pluck(:id)
    assert EvidencePassage.exists?("foreign-release")
    assert_equal [0, 1, 0, true], coverage.call
    package.update!(catalog_metadata: metadata.except("release_identity_conflicts"))
    assert_equal [1, 1, 1, false], coverage.call
  end

  test "retires a planned publisher README passage without removing its pinned excerpt" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("catalog:passages")
    task = Rake::Task["catalog:passages"]
    package = packages(:one)
    repository = "https://github.com/julia/Example"
    commit, tree, blob, project, mod = %w[a b c d e].map { |char| char * 40 }
    readme = "#{repository}/blob/#{commit}/README.md"
    package.update!(repository_url: repository, registered: false, catalog_metadata: {
      "readme" => { "source" => readme, "oid" => blob, "revision" => commit },
      "forge" => { "isPrivate" => false, "url" => repository, "defaultBranchRef" => { "target" => { "oid" => commit } } },
      "project_blob" => project, "module_oid" => mod
    })
    excerpt = "Roadmap: planned optics integration"
    row = { uuid: package.uuid, name: package.name, tree: tree, blob: blob, readme_blob: blob,
            project_blob: project, module_blob: mod, path: "README.md", kind: "heading",
            repository: repository, commit: commit, source: "#{readme}#L1-L1", first_line: 1, last_line: 1,
            source_scope: "verified_publisher_commit", review_scope: "package_readme",
            excerpt: excerpt, sha256: Digest::SHA256.hexdigest(excerpt) }
    original = ENV["JULIAPACKAGES_PASSAGES"]
    Dir.mktmpdir do |dir|
      ENV["JULIAPACKAGES_PASSAGES"] = File.join(dir, "passages.jsonl")
      owners = Package.where(id: package.id)
      [true, false, false, true].each_with_index do |searchable, index|
        File.write(ENV.fetch("JULIAPACKAGES_PASSAGES"), row.merge(searchable: searchable).to_json + "\n")
        task.reenable
        metadata = Package.connection_pool.internal_metadata
        metadata[DiscoverySignals::PROJECTION_KEY] = "prepared"
        task.invoke
        if index < 2
          assert_nil metadata[DiscoverySignals::PROJECTION_KEY]
        else
          assert_equal "prepared", metadata[DiscoverySignals::PROJECTION_KEY]
        end
        rows = EvidencePassage.publisher_readmes(owners)
        assert_equal [[excerpt, index.zero?]], rows.pluck(:excerpt, Arel.sql("locator->'searchable'"))
      end
    ensure
      ENV["JULIAPACKAGES_PASSAGES"] = original
    end
  end

  test "rejects a bad late shard or duplicate and replays valid historical membership atomically" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("catalog:passages")
    task = Rake::Task["catalog:passages"]
    uuid = packages(:one).uuid
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    packages(:one).update!(catalog_metadata: {
      "latest_version" => "2.0", "registrations" => [{
        "registry" => { "uuid" => registry },
        "versions" => { "1.0" => { "git-tree-sha1" => tree },
                        "0.9" => { "git-tree-sha1" => tree, "yanked" => true } }
      }]
    })
    excerpt = "An exact historical release excerpt"
    row = { uuid: uuid, name: "Example", registry: registry, tree: tree, blob: "b" * 40, version: "1.0",
            path: "README.md", kind: "paragraph", first_line: 1, last_line: 1, excerpt: excerpt,
            sha256: Digest::SHA256.hexdigest(excerpt) }
    original = ENV["JULIAPACKAGES_PASSAGE_MANIFEST"]
    Dir.mktmpdir do |dir|
      first, late, manifest = %w[first late manifest].map { |file| File.join(dir, file) }
      File.write(first, row.to_json + "\n")
      ENV["JULIAPACKAGES_PASSAGE_MANIFEST"] = manifest
      write_manifest = lambda do
        File.write(manifest, [first, late].map { |path| "#{Digest::SHA256.file(path).hexdigest}  #{path}\n" }.join)
      end
      File.write(late, "{bad\n")
      write_manifest.call
      assert_no_difference "EvidencePassage.count" do
        assert_raises(ArgumentError) { task.reenable; task.invoke }
      end
      File.write(late, row.to_json + "\n")
      write_manifest.call
      assert_no_difference "EvidencePassage.count" do
        assert_raises(ActiveRecord::RecordNotUnique) { task.reenable; task.invoke }
      end
      File.write(late, row.merge(version: "0.9", first_line: 2, last_line: 2).to_json + "\n")
      assert_no_difference "EvidencePassage.count" do
        assert_raises(ArgumentError) { task.reenable; task.invoke }
      end
      write_manifest.call
      assert_difference "EvidencePassage.count", 1 do
        task.reenable
        task.invoke
      end
      assert_equal "1.0", EvidencePassage.find_by!(package_uuid: uuid).locator.fetch("version")
      assert_no_difference "EvidencePassage.count" do
        task.reenable
        task.invoke
      end
      first_id = EvidencePassage.find_by!(package_uuid: uuid).id
      package = packages(:one)
      metadata = package.catalog_metadata
      metadata.fetch("registrations").first.fetch("versions")["2.0"] = { "git-tree-sha1" => tree }
      package.update!(catalog_metadata: metadata)
      File.write(late, row.merge(version: "2.0").to_json + "\n")
      write_manifest.call
      assert_difference "EvidencePassage.count", 1 do
        task.reenable
        output, = capture_io { task.invoke }
        assert_equal 1, JSON.parse(output).fetch("already_present")
      end
      assert_equal "1.0", EvidencePassage.find(first_id).locator.fetch("version")
      assert_equal ["1.0", "2.0"], EvidencePassage.where(package_uuid: uuid).map { |passage| passage.locator.fetch("version") }.sort
      assert_no_difference "EvidencePassage.count" do
        task.reenable
        output, = capture_io { task.invoke }
        assert_equal 2, JSON.parse(output).fetch("already_present")
      end
      package.update!(catalog_metadata: metadata.merge(
        "release_identity_conflicts" => [{ "registry" => registry, "version" => "2.0", "tree" => tree }]
      ))
      output, = capture_io { task.reenable; task.invoke }
      assert_equal [2, 0, 0], JSON.parse(output).values_at("already_present", "current", "current_uuids")
    ensure
      ENV["JULIAPACKAGES_PASSAGE_MANIFEST"] = original
    end
  end
end
