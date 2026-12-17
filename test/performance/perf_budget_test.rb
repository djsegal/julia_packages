require "test_helper"
require "tmpdir"
require_relative "../../bin/perf_budget"

class PerfBudgetTest < ActiveSupport::TestCase
  test "p95 uses nearest rank" do
    assert_equal 19, PerfBudget.p95((1..20).to_a.reverse)
  end

  test "warm time is judged on the median sample" do
    assert_equal 60.0, PerfBudget.median([182.9, 59.9, 71.6, 60.0, 58.1])
  end

  test "a snapshot etag revalidates the public response and never replays cookies" do
    previous_data = ENV["JULIAPACKAGES_DATA"]
    previous_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    Dir.mktmpdir do |data|
      ENV["JULIAPACKAGES_DATA"] = data
      receipts = Pathname.new(data).join("maintenance")
      receipts.mkdir
      receipt = receipts.join("catalog-refresh.json")
      receipt.write({ catalog_sha256: "a" * 64 }.to_json)
      calls = 0
      app = SnapshotResponseCache.new(->(_env) {
        calls += 1
        [200, { "content-type" => "application/xml", "set-cookie" => "visit=first" }, ["sitemap"]]
      })
      request = Rack::MockRequest.new(app)
      first = request.get("/sitemap.xml")
      hit = request.get("/sitemap.xml")
      assert_equal first["etag"], hit["etag"]
      assert_nil hit["set-cookie"]
      assert_equal 304, request.get("/sitemap.xml", "HTTP_IF_NONE_MATCH" => first["etag"]).status
      assert_equal 1, calls

      receipt.write({ catalog_sha256: "b" * 64 }.to_json)
      updated = request.get("/sitemap.xml", "HTTP_IF_NONE_MATCH" => first["etag"])
      assert_equal 200, updated.status
      assert_not_equal first["etag"], updated["etag"]
      assert_equal 2, calls
    end
  ensure
    ENV["JULIAPACKAGES_DATA"] = previous_data
    Rails.cache = previous_cache
  end

  test "detects repeated per-record lookups with distinct bind values" do
    sql = 'SELECT "labels".* FROM "labels" WHERE "labels"."package_id" = $1'
    assert_equal [sql], PerfBudget.n_plus_one([1, 2, 3].map { |id| [sql, [id]] })
    assert_empty PerfBudget.n_plus_one(Array.new(3, [sql, [1]]))
  end
end
