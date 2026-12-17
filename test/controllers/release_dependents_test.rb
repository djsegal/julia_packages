require "test_helper"

class ReleaseDependentsTest < ActionDispatch::IntegrationTest
  test "matches release bounds and revalidates exact static observations" do
    target, downstream = packages(:one), packages(:two)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    other_registry = "86ba33be-7049-4085-81d3-e6c7c1095232"
    downstream.update!(uuid: "20000000-0000-0000-0000-000000000001")
    tree = "a" * 40
    downstream_tree = "b" * 40
    stale_tree = "c" * 40
    use = {
      "uuid" => downstream.uuid, "registry" => registry, "version" => "2.0.0", "tree" => downstream_tree,
      "dependency" => { "uuid" => target.uuid, "name" => "Example", "scope" => "deps" },
      "symbol" => "adjust!", "observation" => "static_qualified_call", "blob" => "d" * 40, "line" => 6,
      "path" => "src/Fixture.jl", "excerpt" => "Example.adjust!(values)", "source" => "https://example.com/archive"
    }
    registration = { "registry" => { "uuid" => registry, "name" => "General" }, "versions" => {
      "1.0.0" => { "git-tree-sha1" => tree }, "2.0.0" => { "git-tree-sha1" => stale_tree }
    } }
    target.update!(catalog_metadata: {
      "registrations" => [registration, registration.merge("registry" => { "uuid" => other_registry })],
      "downstream_references" => [use, use, use.merge("tree" => stale_tree, "line" => 7),
        use.merge("registry" => other_registry, "line" => 8), use.merge("dependency" => use["dependency"].merge("uuid" => downstream.uuid))]
    })
    downstream.update!(registered: true, catalog_metadata: { "registrations" => [{
      "registry" => { "uuid" => registry }, "versions" => {
        "2.0.0" => { "git-tree-sha1" => downstream_tree },
        "2.1.0" => { "git-tree-sha1" => stale_tree, "yanked" => true },
        "3.0.0" => { "git-tree-sha1" => tree }
      },
      "dependencies" => { "2 - 3" => { "Example" => target.uuid } },
      "compat" => { "2" => { "Example" => ["0.9", "1"] }, "3" => { "Example" => "2" } }
    }] })

    path = "/api/v1/releases/#{target.uuid}/#{registry}"
    get "#{path}/1.0.0/dependents", params: { tree: tree }
    assert_response :ok
    assert_equal ["2.0.0"], response.parsed_body.fetch("rows").pluck("version")
    assert_empty response.parsed_body.dig("rows", 0, "static_uses")

    get "#{path}/1.0.0/dependents", params: { symbol: "Example.adjust!" }
    assert_response :ok
    assert_equal [use], response.parsed_body.dig("rows", 0, "static_uses")
    assert_equal "unmeasured", response.parsed_body.fetch("executed_tests")

    get "#{path}/2.0.0/dependents", params: { symbol: "Example.adjust!" }
    assert_empty response.parsed_body.fetch("rows")
    get "/api/v1/releases/#{target.uuid}/#{other_registry}/1.0.0/dependents", params: { symbol: "Example.adjust!" }
    assert_empty response.parsed_body.fetch("rows")
    get "#{path}/1.0.0/dependents", params: { tree: stale_tree }
    assert_response :not_found
    get "#{path}/1.0.0/dependents", params: { snapshot: "old" }
    assert_response :conflict
    get "/releases/#{target.uuid}/#{registry}/1.0.0/dependents", params: { symbol: "Example.adjust!" }
    assert_response :ok
    assert_select "label[for='symbol']", "Qualified symbol (optional)"
    assert_select "code", "Example.adjust!(values)"
  end

  test "binds the pagination cursor to the exact release and symbol scope" do
    target, downstream = packages(:one), packages(:two)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    target.update!(catalog_metadata: { "registrations" => [{ "registry" => { "uuid" => registry },
      "versions" => %w[1.0.0 1.0.1].index_with { { "git-tree-sha1" => tree } } }] })
    metadata = { "registrations" => [{ "registry" => { "uuid" => registry },
      "versions" => { "2.0.0" => { "git-tree-sha1" => tree } },
      "weak_dependencies" => { "2" => { "Example" => target.uuid } },
      "weak_compat" => { "2" => { "Example" => "1" } } }] }
    21.times do |index|
      name = "Dependent#{index}"
      Package.create!(name: name, slug: name.downcase, user: downstream.user, registered: true,
        uuid: format("20000000-0000-0000-0000-%012d", index), catalog_metadata: metadata)
    end
    base = "/api/v1/releases/#{target.uuid}/#{registry}"
    get "#{base}/1.0.0/dependents"
    page = response.parsed_body
    assert_equal 20, page.fetch("rows").size
    assert_equal "weak", page.dig("rows", 0, "declarations", 0, "kind")
    get page.fetch("next_url")
    assert_response :ok
    assert_equal 1, response.parsed_body.fetch("rows").size
    get "#{base}/1.0.1/dependents", params: { after: page.fetch("next_cursor") }
    assert_response :bad_request
    get "#{base}/1.0.0/dependents", params: { after: page.fetch("next_cursor"), symbol: "Example.adjust!" }
    assert_response :bad_request
  end

  REGISTRY = "23338594-aafe-5451-b93e-139f81909106"
  TREE = "a" * 40
  DEPENDENT_TREE = "b" * 40

  test "only tests against the selected dependency tree are attached" do
    dependency = packages(:one)
    depender = packages(:two)
    coordinate = { "registry" => REGISTRY, "version" => "2.0.0", "tree" => DEPENDENT_TREE }
    test_receipt = coordinate.merge("name" => depender.name, "uuid" => "4bd27bd4-fa2e-40f7-8fd8-328c71d4cefa",
      "receipt_sha256" => "d" * 64, "julia" => "1.13.5",
      "phases" => { "test" => { "status" => "verified", "output_sha256" => "f" * 64 } },
      "publisher_execution" => { "status" => "verified", "path" => "test/runtests.jl" },
      "dependency_pins" => [{ "uuid" => dependency.uuid, "version" => "1.0.0", "tree" => TREE }])
    unrelated = test_receipt.merge("receipt_sha256" => "e" * 64, "dependency_pins" => [test_receipt["dependency_pins"].first.merge("tree" => "c" * 40)])
    dependency.update!(catalog_metadata: { "registrations" => [{
      "registry" => { "uuid" => REGISTRY }, "versions" => { "1.0.0" => { "git-tree-sha1" => TREE } }
    }] })
    depender.update!(uuid: test_receipt["uuid"], registered: true, catalog_metadata: {
      "registrations" => [{ "registry" => { "uuid" => REGISTRY }, "versions" => { "2.0.0" => { "git-tree-sha1" => DEPENDENT_TREE } },
        "dependencies" => { "2" => { dependency.name => dependency.uuid } },
        "compat" => { "2" => { dependency.name => "1" } } }],
      "runtime_observations" => [test_receipt, unrelated]
    })
    get "/api/v1/releases/#{dependency.uuid}/#{REGISTRY}/1.0.0/dependents"
    assert_response :success
    assert_equal [test_receipt], response.parsed_body.fetch("rows").sole.fetch("publisher_regression_tests")
    assert_equal "publisher_test_observed", response.parsed_body.fetch("executed_tests")
    get "/releases/#{dependency.uuid}/#{REGISTRY}/1.0.0/dependents"
    assert_response :success
    assert_select "p", /Publisher test · Verified/
    assert_includes response.body, "d" * 64
    assert_not_includes response.body, "e" * 64
    unverified = test_receipt.merge("publisher_execution" => { "status" => "unverified", "reason" => "test_output_checksum_missing" }, "phases" => {})
    depender.update!(catalog_metadata: depender.catalog_metadata.merge("runtime_observations" => [unverified]))
    get "/api/v1/releases/#{dependency.uuid}/#{REGISTRY}/1.0.0/dependents"
    assert_equal "unmeasured", response.parsed_body.fetch("executed_tests")
    get "/releases/#{dependency.uuid}/#{REGISTRY}/1.0.0/dependents"
    assert_select "p", /Publisher test · Unverified.*Test output checksum missing/m
  end

  test "release HTML distinguishes pending, passed and failed build phases" do
    package = packages(:one)
    version = "9.0.0"
    metadata = { "latest_version" => version, "registrations" => [{
      "registry" => { "uuid" => REGISTRY, "name" => "General" },
      "versions" => { version => { "git-tree-sha1" => TREE } }
    }] }
    release = "/releases/#{package.uuid}/#{REGISTRY}/#{version}"
    target = { "version" => version, "julia" => "1.13.5", "platform" => "test-platform",
               "cache_mode" => "fresh_job_depot", "source_tree" => TREE }
    [
      [nil, "Pending", "Pending"],
      [target.merge("install" => true, "precompile" => true, "load" => true), "Loaded", "Passed"],
      [target.merge("install" => true, "failure_phase" => "precompile", "failure_class" => "worker_exit"),
       "Failed at precompile", "Failed"],
      [target.merge("failure_phase" => "install", "failure_class" => "timeout"), "Timed out", "Timed out"],
      [target.merge("failure_class" => "missing_result"), "Infrastructure error", "Unmeasured"]
    ].each do |build, status, phase|
      package.update!(catalog_metadata: metadata.merge("build" => build))
      get release
      assert_response :success
      assert_select "section[aria-labelledby='local-phases']" do
        assert_select "p", text: status
        assert_select "dd", text: phase
        assert_select "p", text: /test-platform.*Fresh job depot/m if build
      end
    end
  end
end
