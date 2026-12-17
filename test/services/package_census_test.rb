require "test_helper"

class PackageCensusTest < ActiveSupport::TestCase
  test "only an intact campaign outcome for the selected registry release can be shown" do
    Dir.mktmpdir do |root|
      generation = "e" * 64
      uuid = "00000000-0000-0000-0000-000000000001"
      registry = "00000000-0000-0000-0000-000000000002"
      tree = "a" * 40
      version = "1.0.0"
      package = Package.new(name: "Probe", uuid: uuid, catalog_metadata: {
        "latest_version" => version, "registrations" => [{"registry" => {"uuid" => registry},
          "versions" => {version => {"git-tree-sha1" => tree}}}]
      })
      row = {uuid: uuid, name: "Probe", registry_uuid: registry, tree: tree, version: version,
             status: "verified", platform: "macOS", observed_generation: generation,
             tier: 1, receipt_sha256: "b" * 64}
      directory = Pathname.new(root).join("build-census/campaign-1377zzzs")
      bucket = Digest::SHA256.hexdigest(uuid)[0, 2]
      path = directory.join("packages", "#{bucket}.json")
      path.dirname.mkpath
      publish = lambda do |*entries|
        path.write(entries.to_json)
        directory.join("latest.json").write({registry_generation: generation, eligible: 1, verified: 1,
          failed: 0, pending: 0, package_shards: {bucket => Digest::SHA256.file(path).hexdigest}}.to_json)
      end
      read = -> { PackageCensus.read(root, package, generation) }
      publish.call(row)
      assert_equal "current", read.call.fetch("scope")
      assert_nil PackageCensus.read(root, package, "d" * 64)
      assert_nil package.catalog_build
      assert_nil package.verified_install_command
      linux = {status: "load_worker_exit", platform: "Linux", receipt_sha256: "f" * 64,
               observed_generation: "c" * 64, reason: "load_worker_exit"}
      publish.call(row.merge(other_platforms: [linux]))
      result = read.call
      assert_equal "verified", result.fetch("status")
      assert_equal [linux.stringify_keys.merge("scope" => "historical_or_unknown")], result.fetch("other_platforms")
      dependent = {status: "exercised_by_dependent", platform: "Linux", dependent_uuid: registry,
                   receipt_sha256: "f" * 64, manifest_sha256: "d" * 64}
      publish.call(row.merge(other_platforms: [dependent]))
      assert_equal "policy", read.call.dig("other_platforms", 0, "scope")
      [nil, {}, [nil], [linux, linux], [linux.merge(platform: "macOS")],
       [linux.merge(uuid: registry)], [linux.merge(status: false)], [linux.merge(reason: "verified")],
       [linux.merge(receipt_sha256: nil)], [dependent.merge(dependent_uuid: uuid)]].each do |bad|
        publish.call(row.merge(other_platforms: bad))
        assert_nil read.call
      end
      publish.call(row.merge(status: "pending", other_platforms: [linux]))
      assert_nil read.call
      publish.call(row)
      pointer = directory.join("latest.json")
      original = JSON.parse(pointer.read)
      bypass = original.except("package_shards").merge("package_checksum" => original.dig("package_shards", bucket))
      pointer.write(bypass.to_json)
      assert_nil read.call
      pointer.write(original.to_json)
      path.rename(directory.join("packages", "#{bucket}-next.json"))
      path.write("[]")
      assert_equal "current", read.call.fetch("scope")
      directory.join("packages", "#{bucket}-next.json").write("[]")
      assert_nil read.call
      publish.call(row.merge(observed_generation: "c" * 64))
      assert_equal "historical_or_unknown", read.call.fetch("scope")
      publish.call(row.merge(status: "not_built_no_observed_use", tier: 3, window: {}))
      pointer.write(JSON.parse(pointer.read).merge("observation_window" => {}).to_json)
      assert_nil read.call
      publish.call(row.merge(status: "not_a_result"))
      assert_nil read.call
      publish.call(row.merge(reason: 1))
      assert_nil read.call
      publish.call(row, row)
      assert_nil read.call
      {uuid: registry, name: "Other", registry_uuid: uuid, tree: "b" * 40, version: "2.0.0",
       receipt_sha256: nil, status: "exercised_by_dependent"}.each do |key, value|
        publish.call(row.merge(key => value))
        assert_nil read.call, key.to_s
      end
    end
  end

  test "a byte-identical catalog refresh takes its active generation from matching coverage" do
    Dir.mktmpdir do |root|
      snapshot = "c" * 64
      directory = Pathname.new(root).join("snapshots", snapshot)
      directory.mkpath
      directory.join("manifest-compact.json").write({snapshot: snapshot, registry_generation: "a" * 64}.to_json)
      path = directory.join("coverage.json")
      lookup = -> { ReleaseSelection.campaign_generation(root, snapshot) }
      assert_nil lookup.call
      report = {catalog_revision: snapshot, registry_refresh: {active_generation: "a" * 64}}
      path.write(report.to_json)
      assert_equal "a" * 64, lookup.call
      report[:registry_refresh][:active_generation] = "b" * 64
      path.write(report.to_json)
      assert_equal "b" * 64, lookup.call
      path.write(report.merge(catalog_revision: "d" * 64).to_json)
      assert_nil lookup.call
    end
  end

  test "outcome breakdown separates package failures from platform unsupported and infrastructure limits" do
    breakdown = PackageCensus.outcome_breakdown(
      "1" => { "verified" => 10, "precompile_worker_exit" => 2, "unsupported: artifact_platform_unavailable" => 3,
               "coverage_gap: package_script_limit" => 4, "precompile_job_quota" => 1, "resolver_job_error" => 1 },
      "3" => { "not_built_no_observed_use" => 5, "exercised_by_dependent" => 1, "runtime_job_error" => 2 }
    )
    assert_equal({ "verified" => 10, "policy_only" => 6, "package_failures" => 2, "platform_unsupported" => 3,
                   "coverage_gaps" => 4, "infrastructure_errors" => 4, "infrastructure_or_coverage" => 8 }, breakdown)
    assert PackageCensus.infrastructure_or_coverage?("precompile_job_quota")
    assert PackageCensus.infrastructure_or_coverage?("coverage_gap: archive_unavailable")
    refute PackageCensus.infrastructure_or_coverage?("precompile_worker_exit")
    refute PackageCensus.infrastructure_or_coverage?("unsupported: artifact_platform_unavailable")
    assert_nil PackageCensus.throughput_summary("attempted" => 0, "roots_per_hour" => nil)
    summary = PackageCensus.throughput_summary("attempted" => 947, "roots_per_hour" => 221.68,
      "started_at" => "2026-12-17T03:03:09Z", "observed_at" => "2026-12-17T07:19:28Z")
    assert_equal 947, summary["attempted"]
    assert_in_delta 221.68, summary["roots_per_hour"], 0.001
  end
end
