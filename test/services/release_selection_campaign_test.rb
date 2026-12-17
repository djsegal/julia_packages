require "test_helper"

class ReleaseSelectionCampaignTest < ActiveSupport::TestCase
  GENERATION = "e" * 64
  OPENED = "2026-12-15T10:00:00Z"
  ATTEMPTED = "2026-12-15T10:30:00Z"
  DEFERRED = "2026-12-15T11:00:00Z"

  test "throughput counts distinct attempted roots and ignores deferral-only receipts" do
    with_campaign do |root, attempts|
      observed = {request: {uuid: "observed", registry_uuid: "registry", tree: "tree", version: "1.0"}}
      slot_busy = {reason: "Julia slot busy", request: {uuid: "slot-busy"}}
      disk_floor = {phases: {install: {status: "disk_floor"}}, request: {uuid: "disk-floor"}}
      write_receipt(attempts, "mixed", ATTEMPTED, [observed, observed, slot_busy, disk_floor])
      write_receipt(attempts, "deferred", DEFERRED, [slot_busy, disk_floor])

      coverage = ReleaseSelection.campaign_coverage(root, generation: GENERATION, include_throughput: true)
      assert_equal [1, Time.iso8601(ATTEMPTED), 2.0],
                   coverage.values_at("attempted", "observed_at", "roots_per_hour")
    end
  end

  test "a fully deferred window has counts and no measured rate" do
    with_campaign do |root, attempts|
      write_receipt(attempts, "deferred", DEFERRED, [{resolver: {status: "julia_limit"}}])
      coverage = ReleaseSelection.campaign_coverage(root, generation: GENERATION, include_throughput: true)
      assert_equal [2, 1, 0, 1], coverage.values_at("eligible", "verified", "failed", "pending")
      assert_equal 0, coverage.fetch("attempted")
      assert_nil coverage.fetch("observed_at")
      assert_nil coverage.fetch("roots_per_hour")
    end
  end

  test "legacy and current registry authority spellings count the same root" do
    with_campaign do |root, attempts|
      old_request = {uuid: "observed", tree: "tree", version: "1.0"}
      write_receipt(attempts, "legacy", ATTEMPTED, [{request: old_request}],
                    registry_archive: {uuid: "primary"}, alternate_registry_archive: {uuid: "alternate"})
      write_receipt(attempts, "current", DEFERRED, [{request: old_request.merge(registry_uuid: "alternate")}])

      coverage = ReleaseSelection.campaign_coverage(root, generation: GENERATION, include_throughput: true)
      assert_equal [1, 1.0], coverage.values_at("attempted", "roots_per_hour")
    end
  end

  test "generation rollover does not reuse cached throughput at the same mtime" do
    with_campaign do |root, attempts|
      observed = {request: {uuid: "observed", registry_uuid: "registry", tree: "tree", version: "1.0"}}
      write_receipt(attempts, "completed", ATTEMPTED, [observed])
      pointer = attempts.parent.parent.join("latest.json")
      published = Time.iso8601(DEFERRED)
      File.utime(published, published, pointer)
      before = ReleaseSelection.campaign_coverage(root, generation: GENERATION, include_throughput: true)
      assert_equal [GENERATION, 1, 2.0], before.values_at("registry_generation", "attempted", "roots_per_hour")

      next_generation = "f" * 64
      pointer.write({registry_generation: next_generation, eligible: 2, verified: 0, failed: 0, pending: 2}.to_json)
      File.utime(published, published, pointer)
      after = ReleaseSelection.campaign_coverage(root, generation: next_generation, include_throughput: true)
      assert_equal [next_generation, 0, nil], after.values_at("registry_generation", "attempted", "roots_per_hour")
    end
  end

  test "heavy closure and disk floor outcomes are not classified as attempts" do
    with_campaign do |root, attempts|
      deferred = [
        {status: "deferred_heavy_closure", request: {uuid: "heavy"}},
        {status: "disk_floor", request: {uuid: "disk-status"}},
        {reason: "disk_floor", request: {uuid: "disk-reason"}}
      ]
      write_receipt(attempts, "deferred", DEFERRED, deferred)
      coverage = ReleaseSelection.campaign_coverage(root, generation: GENERATION, include_throughput: true)
      assert_equal [0, nil, nil], coverage.values_at("attempted", "observed_at", "roots_per_hour")
    end
  end

  test "cached attempts follow a same-generation replacement with restored timestamps" do
    previous = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    with_campaign do |root, attempts|
      pointer = attempts.parent.parent.join("latest.json")
      write_receipt(attempts, "completed", ATTEMPTED, [{request: {uuid: "observed"}}])
      path = attempts.join("completed/receipt.json")
      lookup = -> { ReleaseSelection.campaign_coverage(root, generation: GENERATION, include_throughput: true) }
      assert_equal 1, lookup.call.fetch("attempted")
      [pointer, path].each do |file|
        replacement = file.sub_ext(".partial")
        replacement.write(file.read.gsub(ATTEMPTED, DEFERRED))
        File.utime(file.mtime, file.mtime, replacement)
        replacement.rename(file)
      end
      assert_equal 1.0, lookup.call.fetch("roots_per_hour")
    end
  ensure
    Rails.cache = previous
  end

  test "a later generation measures elapsed time only between its attempted receipts" do
    with_campaign do |root, attempts|
      write_receipt(attempts, "early", ATTEMPTED, [{request: {uuid: "first"}}], started_at: "2026-12-15T10:15:00Z")
      write_receipt(attempts, "late", DEFERRED, [{request: {uuid: "second"}}], started_at: ATTEMPTED)
      write_receipt(attempts, "busy", ATTEMPTED, [{reason: "Julia slot busy"}], started_at: OPENED)
      attempts.parent.parent.join("previous", "attempts").mkpath
      report = ReleaseSelection.campaign_coverage(root, generation: GENERATION, include_throughput: true)
      assert_equal Time.iso8601("2026-12-15T10:15:00Z"), report["started_at"]
      assert_equal Time.iso8601(DEFERRED), report["observed_at"]
      assert_equal 2, report["attempted"]
      assert_in_delta 2.0 / 0.75, report["roots_per_hour"]
    end
  end

  test "an unknown start across multiple generations cannot establish a rate" do
    with_campaign do |root, attempts|
      attempts.parent.parent.join("previous", "attempts").mkpath
      write_receipt(attempts, "legacy", ATTEMPTED, [{request: {uuid: "first"}}])
      report = ReleaseSelection.campaign_coverage(root, generation: GENERATION, include_throughput: true)
      assert_equal 1, report.fetch("attempted")
      assert_nil report.fetch("started_at")
      assert_nil report.fetch("roots_per_hour")
    end
  end

  private

  test "campaign_throughput reads matching generation even after latest.json advances" do
    with_campaign do |root, attempts|
      observed = {request: {uuid: "observed", registry_uuid: "registry", tree: "tree", version: "1.0"}}
      write_receipt(attempts, "completed", ATTEMPTED, [observed])
      attempts.parent.parent.join("latest.json").write(
        {registry_generation: "f" * 64, eligible: 1, verified: 0, failed: 0, pending: 1}.to_json
      )
      assert_nil ReleaseSelection.campaign_coverage(root, generation: GENERATION, include_throughput: true)
      measured = ReleaseSelection.campaign_throughput(root, generation: GENERATION)
      assert_equal [1, Time.iso8601(ATTEMPTED).utc, 2.0],
                   measured.values_at("attempted", "observed_at", "roots_per_hour")
      assert_equal({}, ReleaseSelection.campaign_throughput(root, generation: "not-a-generation"))
    end
  end

  def with_campaign
    Dir.mktmpdir do |root|
      campaign = Pathname.new(root).join("build-census/campaign-1377zzzs")
      attempts = campaign.join(GENERATION, "attempts")
      attempts.mkpath
      campaign.join("started-at").write(OPENED)
      campaign.join("latest.json").write(
        {registry_generation: GENERATION, eligible: 2, verified: 1, failed: 0, pending: 1}.to_json
      )
      yield root, attempts
    end
  end

  def write_receipt(attempts, name, timestamp, rows, **authority)
    shard = attempts.join(name)
    shard.mkpath
    shard.join("receipt.json").write({
      fence: "loopback_denied_source_read_only_sibling_denied", observed_at: timestamp, results: rows, **authority
    }.to_json)
  end
end
