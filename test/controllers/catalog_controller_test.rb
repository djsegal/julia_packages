require "test_helper"

class CatalogControllerTest < ActionDispatch::IntegrationTest
  test "finds exact disputed names before typo fallback while preserving authoritative names" do
    package = packages(:one)
    package.update!(registered: false, catalog_metadata: { "source_authority" => {
      "status" => "unresolved", "claims" => [
        { "name" => "AnotherName", "revision" => "b" * 40 },
        { "name" => "FractalsExplorer", "revision" => "a" * 40 },
        { "name" => "FractalsExplorer", "revision" => "a" * 40, "manifest" => "Project.toml" }
      ]
    } })
    exact = packages(:two)
    exact.update!(name: "FractalExplorers", registered: true, uuid: "20000000-0000-0000-0000-000000000001")
    get "/api/v1/search", params: { search: "FractalsExplorer.jl" }
    assert_equal [package.uuid], response.parsed_body.fetch("packages").pluck("uuid")
    assert_equal "Exact disputed source claim", response.parsed_body.dig("packages", 0, "match_reason")
    assert_equal "FractalsExplorer", response.parsed_body.dig("packages", 0, "matched_source_claim", "name")
    assert_equal "/p/#{package.slug}?source_claim=FractalsExplorer#source-claims", response.parsed_body.dig("packages", 0, "matched_source_claim", "url")
    get "/packages", params: { search: "FractalsExplorer" }
    path = "/p/#{package.slug}?source_claim=FractalsExplorer"
    assert_select "a", text: "FractalsExplorer" do |links|
      assert_includes links.map { |link| link["href"] }, "#{path}#source-claims"
    end
    get path
    assert_select "#source-claims details[open] li", count: 2
    assert_select "#source-claims li:first-child", /FractalsExplorer/
    get "/api/v1/search", params: { search: "FractalsExplorer", registration: "registered" }
    assert_not_includes response.parsed_body.fetch("packages").pluck("uuid"), package.uuid
    exact.update!(name: "FractalsExplorer")
    get "/api/v1/search", params: { search: "FractalsExplorer" }
    assert_equal exact.uuid, response.parsed_body.dig("packages", 0, "uuid")
  end

  test "chooses a concrete example for an already ranked package within the same release" do
    package = packages(:one)
    tree = "a" * 40
    registry = "23338594-aafe-5451-b93e-139f81909106"
    package.update!(registered: true, catalog_metadata: { "latest_version" => "1.0", "registrations" => [{
      "registry" => { "uuid" => registry }, "versions" => { "1.0" => { "git-tree-sha1" => tree } }
    }] })
    locator = { "version" => "1.0", "registry" => registry, "name" => package.name }
    EvidencePassage.create!(id: "generic", package_uuid: package.uuid, tree: tree, kind: "paragraph",
      excerpt: "Plot data and animation frames.", locator: locator)
    typed = EvidencePassage.create!(id: "typed", package_uuid: package.uuid, tree: tree, kind: "example",
      excerpt: "using PlotKit, DataFrames\ndata = DataFrame(x=[1], y=[2])\nplot(data)", locator: locator)
    EvidencePassage.create!(id: "incomplete-fragment", package_uuid: package.uuid, tree: tree, kind: "example",
      excerpt: "DataFrame(", locator: locator)
    EvidencePassage.create!(id: "historical", package_uuid: package.uuid, tree: tree, kind: "example",
      excerpt: "DataFrame()", locator: locator.merge("version" => "0.9"))
    get "/api/v1/search", params: { search: "data frame" }
    assert_equal [package.uuid], response.parsed_body.fetch("packages").pluck("uuid")
    assert_equal "/evidence/typed", response.parsed_body.dig("packages", 0, "match_evidence", "url")
    assert_equal [typed.id], EvidencePassage.prefer_concrete_examples([typed], "data frame").map(&:id)
  end

  test "scopes candidate passages before ranking distinct packages" do
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    metadata = { "latest_version" => "1.0", "registrations" => [{
      "registry" => { "uuid" => registry },
      "versions" => { "1.0" => { "git-tree-sha1" => tree },
                      "0.9" => { "git-tree-sha1" => tree },
                      "0.8" => { "git-tree-sha1" => tree, "yanked" => true } }
    }] }
    example = packages(:one)
    example.update!(registered: true, catalog_metadata: metadata)
    labels(:one).update!(catalog_evidence: [{ "source" => "review" }])
    other = packages(:two)
    other.update!(uuid: "20000000-0000-0000-0000-000000000001", registered: true, catalog_metadata: metadata)
    coordinate = { kind: "paragraph", tree: tree,
                   locator: { "version" => "1.0", "registry" => registry, "name" => other.name } }
    EvidencePassage.insert_all!(121.times.map { |i| coordinate.merge(id: "flood-#{i}", package_uuid: other.uuid,
      excerpt: "Sparse matrix sparse matrix") })
    EvidencePassage.create!(**coordinate, id: "scoped", package_uuid: example.uuid, excerpt: "A sparse matrix.")
    %w[0.9 0.8].each do |version|
      EvidencePassage.create!(**coordinate.merge(locator: coordinate[:locator].merge("version" => version)),
                             id: version, package_uuid: example.uuid, excerpt: "Historical sparse matrix.")
    end
    get "/api/v1/search", params: { search: "sparse matrix", topic: "mathematics", registration: "registered" }
    assert_response :success
    assert_equal [example.uuid], response.parsed_body.fetch("packages").pluck("uuid")
    assert_equal "/evidence/scoped", response.parsed_body.dig("packages", 0, "match_evidence", "url")
    get "/api/v1/search", params: { search: "sparse matrix" }
    assert_equal [other.uuid, example.uuid].sort, response.parsed_body.fetch("packages").pluck("uuid").sort
    get "/api/v1/search", params: { search: "sparse matrix", topic: "mathematics", depth: "shallow" }
    assert_empty response.parsed_body.fetch("packages")
    get "/packages", params: { search: "sparse matrix", topic: "mathematics", sort: "name" }
    assert_select "a[href='/evidence/scoped']"
    get "/api/v1/evidence", params: { search: "sparse matrix", version: "0.9" }
    assert_equal ["/evidence/0.9"], response.parsed_body.fetch("passages").pluck("url")
    get "/api/v1/evidence", params: { search: "sparse matrix", version: "0.8" }
    assert_empty response.parsed_body.fetch("passages")
  end

  test "serves stdlib signatures as manual anchors and preserves extension attribution" do
    package = packages(:one)
    base = "https://docs.julialang.org/en/v1.13/stdlib/Example/"
    anchor = "Example.adjust!-Tuple{Int, Int}"
    source = "#{base}#Example.adjust%21-Tuple%7BInt%2C%20Int%7D"
    symbols = {
      "example.adjust!" => { "kind" => "official_manual", "symbol" => "Example.adjust!", "source" => base,
        "overloads" => [{ "anchor" => anchor, "signature" => "Tuple{Int, Int}", "url" => source }],
        "case_variants" => [{ "kind" => "official_manual", "symbol" => "Example.Adjust!", "source" => "#{base}#Example.Adjust!" }] },
      "base.:*" => { "kind" => "official_manual", "symbol" => "Base.:*", "source" => base,
        "documented_extension" => true, "documenting_uuid" => package.uuid }
    }
    package.update!(catalog_metadata: { "stdlib" => { "julia_version" => "1.13.5", "documentation" => base, "symbols" => symbols } })
    get "/api/v1/search", params: { search: "Example.Adjust!" }
    assert_equal "#{base}#Example.Adjust!", response.parsed_body.dig("packages", 0, "match_evidence", "source")
    get "/api/v1/evidence", params: { search: anchor, scope: "documentation", version: "1.13.5" }
    assert_equal [source], response.parsed_body.fetch("passages").pluck("url")
    get "/api/v1/evidence", params: { search: anchor, scope: "definitions" }
    assert_empty response.parsed_body.fetch("passages")
    get "/api/v1/evidence", params: { search: "Base.:*", scope: "documentation" }
    extension = response.parsed_body.fetch("passages").find { |row| row["documented_extension"] }
    assert_equal package.uuid, extension["documenting_uuid"]
    assert_nil extension["owner_uuid"]
  end

  test "normalizes verified operator spellings and abstains for unknown qualified operators" do
    expected = %w[Base.:+ Base.:(+) Base.+].map do |operator|
      get "/api/v1/evidence", params: { search: operator, scope: "definitions" }
      assert_response :success
      response.parsed_body.fetch("passages").pluck("symbol")
    end
    assert_equal [["Base.:+"]] * 3, expected
    get "/api/v1/evidence", params: { search: "Base.:(??)", scope: "definitions" }
    assert_empty response.parsed_body.fetch("passages")
  end

  test "searches for declared apps and publishes only the exact release recipe" do
    package = packages(:one)
    registry = PackageSearch::GENERAL.then { |value| JSON.parse(value).dig("registrations", 0, "registry", "uuid") }
    tree = "a" * 40
    fields = { "version" => "0.5.5", "registry" => registry, "tree" => tree,
      "source" => "https://storage.julialang.net/package/#{package.uuid}/#{tree}",
      "pkg_apps" => { "executables" => [{ "executable" => "example-cli" }],
        "path" => "JuliaProject.toml", "blob" => "b" * 40 } }
    package.update!(catalog_metadata: { "latest_version" => "0.5.5", "pkg_app_names" => ["example-cli"],
      "release_fields" => [fields], "registrations" => [{
        "registry" => { "uuid" => registry, "name" => "General" },
        "versions" => { "0.5.5" => { "git-tree-sha1" => tree }, "0.5.4" => { "git-tree-sha1" => "c" * 40 } }
      }] })
    get "/api/v1/search", params: { search: "app:example-cli" }
    assert_response :success
    assert_equal [package.uuid], response.parsed_body.fetch("packages").pluck("uuid")
    get "/api/v1/releases/#{package.uuid}/#{registry}/0.5.5", params: { tree: tree }
    assert_response :success
    assert_includes response.parsed_body.dig("pkg_apps", "install_recipe"), 'version=VersionNumber("0.5.5")'
    assert_equal "unmeasured", response.parsed_body.dig("pkg_apps", "execution")
    get "/api/v1/releases/#{package.uuid}/#{registry}/0.5.4"
    assert_response :success
    assert_nil response.parsed_body["pkg_apps"]
  end

  test "ships Julia's identity ahead of a namesake and links the release manual" do
    package = packages(:one)
    source = "https://docs.julialang.org/en/v1.13/stdlib/Example/#Example.adjust!"
    package.update!(website: source, registered: false, catalog_metadata: {
      "stdlib" => { "julia_version" => "1.13.5", "shipped_version" => "1.0.0", "documentation" => source,
                    "symbols" => { "example.adjust!" => { "source" => source, "symbol" => "Example.adjust!" } } }
    })
    packages(:two).update!(name: "Example", registered: true, uuid: "20000000-0000-0000-0000-000000000001")
    get "/api/v1/search", params: { search: "Example.jl" }
    assert_response :success
    assert_equal [package.uuid, packages(:two).uuid], response.parsed_body.fetch("packages").pluck("uuid")
    legacy = Package.create!(name: "Example", slug: "old-example", user: package.user, canonical_package: packages(:two))
    get "/api/v1/compare", params: { left: "Example", right: "/p/#{legacy.slug}" }
    assert_equal [package.uuid, packages(:two).uuid], response.parsed_body.fetch("packages").pluck("uuid")
    get "/api/v1/jump", params: { search: packages(:two).uuid.upcase }
    assert_equal [packages(:two).uuid], response.parsed_body.fetch("other").pluck("uuid")
    get "/api/v1/search", params: { search: "/p/#{legacy.slug}" }
    assert_equal [packages(:two).uuid], response.parsed_body.fetch("packages").pluck("uuid")
    get "/api/v1/packages", params: { registration: "stdlib" }
    assert_equal [package.uuid], response.parsed_body.fetch("packages").pluck("uuid")
    get "/api/v1/packages", params: { registration: "stdlib", after: package.uuid }
    assert_empty response.parsed_body.fetch("packages")
    get "/api/v1/search", params: { search: "Example.adjust!" }
    assert_response :success
    assert_equal source, response.parsed_body.fetch("packages").first.dig("match_evidence", "source")
    get "/api/v1/evidence", params: { search: "Example.adjust!", scope: "documentation", version: "1.13.5" }
    assert_response :success
    assert_equal [source], response.parsed_body.fetch("passages").pluck("url")
    get "/api/v1/evidence", params: { search: "Example.adjust!", scope: "documentation", version: "1.12.0" }
    assert_empty response.parsed_body.fetch("passages")
    get "/packages", params: { search: "Example.adjust!" }
    assert_response :success
    assert_select "a[href='#{source}']", "Example.adjust!"
    get "/p/example"
    assert_response :success
    assert_select "#install-command", /@stdlib.*using Example/
    assert_select "a[href='#{source}']", "Official manual"
    assert_select ".markdown-body", 0
    assert_not_includes response.body, "Pkg.add"
  end

  test "serves an exact registry release and filters passages by its tree" do
    package = packages(:one)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    evidence = { "version" => "0.5.5", "registry" => registry, "tree" => tree, "status" => "test" }
    observation = evidence.merge("status" => "verified_exact_tree", "archive_sha256" => "b" * 64)
    package.update!(catalog_metadata: { "latest_version" => "0.5.5", "pkgeval" => evidence,
      "release_observations" => [observation, observation.merge("tree" => "e" * 40)], "registrations" => [{
      "registry" => { "uuid" => registry, "name" => "General" },
      "versions" => { "0.5.5" => { "git-tree-sha1" => tree }, "0.5.4" => { "git-tree-sha1" => "c" * 40 } },
      "compat" => { "0 - 0.5.4" => { "julia" => "1.6 - 1" }, "0.5.5 - 0.5" => { "julia" => "1.10.8 - 1" } },
      "weak_dependencies" => { "0.5.5" => { "Optional" => "00000000-0000-0000-0000-000000000001" } }
    }] })
    [tree, "b" * 40].each do |candidate_tree|
      EvidencePassage.create!(id: candidate_tree, package_uuid: package.uuid, tree: candidate_tree,
        kind: "declaration", symbol: "adjust!", excerpt: "function adjust!(values)",
        locator: { "name" => package.name, "version" => "0.5.5", "registry" => registry })
    end
    get "/api/v1/releases/#{package.uuid}/#{registry}/0.5.5"
    assert_response :success
    assert_equal tree, response.parsed_body.fetch("source_tree")
    assert_equal evidence, response.parsed_body.fetch("pkgeval")
    assert_equal [observation], response.parsed_body.fetch("source_observations")
    assert_equal ["1.10.8 - 1"], response.parsed_body.dig("declarations", "compat", "entries", "julia").pluck("value")
    assert response.parsed_body.dig("declarations", "weak_dependencies", "entries").key?("Optional")
    get "/api/v1/releases/#{package.uuid}/#{registry}/0.5.5", params: { julia_version: "1.10.7" }
    assert_equal "declared_mismatch", response.parsed_body.dig("julia_compatibility", "status")
    get "/api/v1/releases/#{package.uuid}/#{registry}/0.5.5", params: { julia_version: "1.10.8" }
    assert_equal "declared_match", response.parsed_body.dig("julia_compatibility", "status")
    assert_equal tree, response.parsed_body.dig("julia_compatibility", "tree")
    get "/api/v1/releases/#{package.uuid}/#{registry}/0.5.4"
    assert_response :success
    assert_nil response.parsed_body.fetch("pkgeval")
    assert_empty response.parsed_body.fetch("source_observations")
    assert_equal ["1.6 - 1"], response.parsed_body.dig("declarations", "compat", "entries", "julia").pluck("value")
    assert_empty response.parsed_body.dig("declarations", "weak_dependencies", "entries")
    get "/api/v1/evidence", params: { search: "Example.adjust!" }
    assert_response :success
    assert_equal [tree], response.parsed_body.fetch("passages").pluck("tree")
    get "/api/v1/evidence", params: { search: "Example.adjust!", package: package.uuid, scope: "definitions" }
    assert_equal [package.uuid], response.parsed_body.fetch("package_uuids")
    assert_equal [tree], response.parsed_body.fetch("passages").pluck("tree")
    get "/api/v1/evidence", params: { search: "Example.adjust!", package: "no-such-package" }
    assert_empty response.parsed_body.fetch("passages")
    get "/api/v1/search", params: { search: "Example.adjust!" }
    assert_response :success
    assert_equal tree, response.parsed_body.fetch("packages").first.dig("match_evidence", "tree")
    EvidencePassage.create!(id: "csv-concepts", package_uuid: package.uuid, tree: tree,
      kind: "paragraph", excerpt: "Read delimited input with a schema that sets each column type.",
      locator: { "name" => package.name, "version" => "0.5.5", "registry" => registry })
    get "/api/v1/search", params: { search: "read a delimiter separated file with column types specified up front" }
    assert_response :success
    assert_equal tree, response.parsed_body.fetch("packages").first.dig("match_evidence", "tree")
    EvidencePassage.create!(id: "incidental-query-terms", package_uuid: package.uuid, tree: tree,
      kind: "paragraph", excerpt: "Dictionary keys describe dry ocean profiles.",
      locator: { "name" => package.name, "version" => "0.5.5", "registry" => registry })
    get "/api/v1/search", params: { search: "teleport a dry ocean using a dictionary key" }
    assert_response :success
    assert_empty response.parsed_body.fetch("packages")
    get "/api/v1/compare", params: { left: package.uuid, right: "fixture", task: "Example.adjust!" }
    assert_response :success
    assert_equal %w[Example Fixture], response.parsed_body.fetch("packages").pluck("name")
    assert_equal tree, response.parsed_body.fetch("packages").first.dig("task_evidence", "tree")
    assert_nil response.parsed_body.fetch("packages").last.fetch("task_evidence")
  end

  test "renders indexed packages and their structured data" do
    example = packages(:one)
    get "/api/v1/packages"
    assert_response :success
    assert_equal [example.uuid], response.parsed_body.fetch("packages").pluck("uuid")
    get "/api/v1/packages/#{example.uuid}"
    assert_response :success
    assert_equal 'Pkg.add("Example")', response.parsed_body.fetch("install")
    get "/p/example"
    assert_response :success
    assert_select "a[href='https://github.com/JuliaLang/Example.jl/blob/HEAD/docs/page.md']", "Usage notes"
    assert_not_includes response.body, "alert(1)"
    assert_select 'script[type="application/ld+json"]', /SoftwareSourceCode/
    get "/sitemap.xml"
    assert_response :success
    assert_includes response.body, "/p/example"
    get "/llms.txt"
    assert_response :success
    origin = Rails.configuration.x.catalog_origin
    assert_includes response.body, "#{origin}/api/v1/packages"
    assert_includes response.body, "#{origin}/api/v1/evidence"
    get "/robots.txt"
    assert_response :success
    assert_equal "Sitemap: #{origin}/sitemap.xml\n", response.body
  end

  test "projects runtime observations only onto their exact release and registry" do
    package = packages(:one)
    general = "23338594-aafe-5451-b93e-139f81909106"
    alternate = "4ce79c9b-a6c3-4293-a589-1456a01f7d8e"
    tree = "a" * 40
    registration = ->(uuid) { { "registry" => { "uuid" => uuid, "name" => "Registry" },
                               "versions" => { "0.5.5" => { "git-tree-sha1" => tree } } } }
    exact = { "uuid" => package.uuid, "name" => package.name, "version" => "0.5.5", "registry" => alternate,
              "tree" => tree, "environment_current" => true, "runtime_status" => "verified" }
    package.update!(catalog_metadata: { "latest_version" => "0.5.5", "current_runtime_status" => "loaded",
      "registrations" => [registration.call(general), registration.call(alternate)],
      "runtime_observations" => [exact, exact.merge("tree" => "b" * 40), exact.merge("uuid" => packages(:two).uuid)] })

    get "/api/v1/packages/#{package.uuid}"
    assert_equal [exact], response.parsed_body.fetch("runtime_observations")
    get "/api/v1/releases/#{package.uuid}/#{alternate}/0.5.5"
    assert_equal [exact], response.parsed_body.fetch("runtime_observations")
    get "/api/v1/releases/#{package.uuid}/#{general}/0.5.5"
    assert_empty response.parsed_body.fetch("runtime_observations")
    get "/api/v1/releases/#{package.uuid}/#{alternate}/0.5.5", params: { tree: "b" * 40 }
    assert_response :not_found
    get "/api/v1/packages", params: { build: "current_loaded" }
    assert_equal [package.uuid], response.parsed_body.fetch("packages").pluck("uuid")
  end

  test "compares exact release declarations and keeps execution evidence scoped" do
    package = packages(:one)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    older_tree = "b" * 40
    artifact = { "artifact" => "Demo", "tree" => "c" * 40, "selectors" => { "os" => "macos", "arch" => "aarch64" } }
    fields = { "registry" => registry, "version" => "1.1.0", "tree" => tree, "source" => "https://example.com/archive",
               "binary_artifacts" => { "declared_platforms" => [artifact], "platform_source" => { "path" => "Artifacts.toml" },
                                       "common_products" => [] } }
    package.update!(catalog_metadata: {
      "registrations" => [{
        "registry" => { "uuid" => registry, "name" => "General" },
        "versions" => { "1.1.0" => { "git-tree-sha1" => tree }, "1.0.0" => { "git-tree-sha1" => older_tree } },
        "compat" => { "1.0" => { "julia" => "1" }, "1.1" => { "julia" => "1.11 - 1" } }
      }],
      "release_fields" => [fields, fields.merge("version" => "1.0.0"), fields.merge("registry" => "other")],
      "build" => { "version" => "1.1.0", "julia" => "1.13.5", "platform" => "aarch64-apple-darwin",
                   "source_tree" => tree, "resolved_version" => "1.1.0", "manifest_sha256" => "d" * 64,
                   "install" => true, "precompile" => true, "load" => true, "failure_phase" => "test" }
    })
    path = "/releases/#{package.uuid}/#{registry}/1.1.0"
    query = { tree: tree, compare_version: "1.0.0", compare_tree: older_tree, julia_version: "1.10.8", platform: "arch=aarch64,os=macos" }
    get "/api/v1#{path}", params: query
    assert_response :ok
    newer, older = response.parsed_body.fetch("release_selection")
    assert_equal %w[declared_mismatch declared_match], [newer, older].map { |row| row.dig("julia_compatibility", "status") }
    assert_equal [artifact], newer.dig("artifacts", "matches")
    assert_equal "unknown", older.dig("artifacts", "status")
    assert_equal %w[unmeasured unmeasured], newer.values_at("resolver", "test")
    get path, params: query
    assert_response :ok
    assert_select "h2", "Release evidence"
    assert_select "dd", /Matching declared entries/
    assert_select "a", "Permalink to this comparison"
    get "/api/v1#{path}", params: query.merge(platform: "aarch64-apple-darwin", julia_version: "1.13.5")
    assert_equal %w[resolved failed], response.parsed_body.fetch("release_selection").first.values_at("resolver", "test")
    get "/api/v1#{path}", params: query.merge(compare_tree: tree)
    assert_response :not_found
  end

  test "retired fixture UUID serves history without becoming a current package" do
    package = packages(:one)
    registry = "86ba33be-7049-4085-81d3-e6c7c1095232"
    tree = "a" * 40
    registration = { "registry" => { "uuid" => registry, "name" => "Fixture" },
                     "versions" => { "0.5.5" => { "git-tree-sha1" => tree } } }
    package.update!(fixture_excluded: true, registered: false, catalog_metadata: {
      "fixture_exclusion" => [registration], "historical_registrations" => [registration]
    })
    get "/api/v1/packages/#{package.uuid}"
    assert_response :gone
    assert_equal "historical_fixture", response.parsed_body.fetch("status")
    assert_not response.parsed_body.key?("install")
    get "/api/v1/releases/#{package.uuid}/#{registry}/0.5.5"
    assert_response :success
    assert_equal "historical_fixture", response.parsed_body.fetch("registry_authority")
    assert_equal tree, response.parsed_body.fetch("source_tree")
    get "/api/v1/search", params: { search: package.uuid }
    assert_empty response.parsed_body.fetch("packages")
  end

  test "a current guide claim expires when the selected release changes" do
    package = packages(:one)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    package.update!(catalog_metadata: { "latest_version" => "0.5.5", "registrations" => [{
      "registry" => { "uuid" => registry },
      "versions" => { "0.5.5" => { "git-tree-sha1" => tree } }
    }] })
    passage = EvidencePassage.create!(id: tree, package_uuid: package.uuid, tree: tree, kind: "example",
      excerpt: "using Example", locator: { "registry" => registry, "version" => "0.5.5" })
    guide = { "current_release" => true, "packages" => { package.uuid => { "passage" => passage.id } } }
    assert TaskComparison.evidence(package, guide)
    package.update!(catalog_metadata: package.catalog_metadata.merge("latest_version" => "0.5.6"))
    assert_nil TaskComparison.evidence(package, guide)
  end

  test "renders an archive README without rewriting relative references to a mutable source" do
    package = packages(:one)
    source = "https://storage.julialang.net/package/#{package.uuid}/#{"a" * 40}"
    package.readme.update!(source_url: source, html: '<a href="docs/start.md">Usage notes</a><img src="local.png" alt="Example diagram">')
    get "/p/example"
    assert_response :success
    assert_select "a[href='#{source}']", "README inside the verified release archive"
    assert_select ".markdown-body a[href]", 0
    assert_select ".markdown-body img", 0
    assert_includes response.body, "Example diagram"
  end

  test "keeps source recipes tied to the selected package and origin" do
    package, namesake = packages(:one), packages(:two)
    repository = "https://github.com/example/packages"
    revision = "a" * 40
    proof = { "scope" => "verified_repository_commit", "repository" => repository,
              "revision" => revision, "subdir" => "packages/Example" }
    metadata = { "subdir" => proof["subdir"], "project_declarations" => proof }
    package.update!(registered: false, repository_url: repository, catalog_metadata: metadata)
    namesake.update!(name: package.name, uuid: "20000000-0000-0000-0000-000000000001", registered: false,
                     repository_url: "https://github.com/example/namesake")
    get "/api/v1/packages/#{package.uuid}"
    expected = "Pkg.add(Pkg.PackageSpec(name=\"Example\", uuid=\"#{package.uuid}\", " \
               "url=\"#{repository}\", rev=\"#{revision}\", subdir=\"packages/Example\"))"
    assert_equal expected, response.parsed_body.fetch("install")
    assert_equal "verified_commit", response.parsed_body.dig("source_install_recipe", "status")
    get "/p/#{package.slug}"
    assert_select "#install-command", /#{revision}/
    get "/api/v1/packages/#{namesake.uuid}"
    assert_equal "moving_checkout", response.parsed_body.dig("source_install_recipe", "status")
    package.update!(catalog_metadata: metadata.merge("subdir" => "../Example"))
    assert_nil package.install_command
    authority = { "status" => "unresolved", "claims" => [{ "repository" => repository, "revision" => revision }] }
    package.update!(catalog_metadata: metadata.merge("source_authority" => authority))
    assert_nil package.install_command
    get "/api/v1/packages/#{package.uuid}"
    assert_equal [package.uuid, "unresolved", "observed_uuid", nil], response.parsed_body.values_at(
      "uuid", "verification", "verification_scope", "install")
    assert_equal authority, response.parsed_body.fetch("source_authority")
    get "/api/v1/search", params: { search: package.uuid }
    assert_equal "unresolved", response.parsed_body.fetch("packages").first.fetch("verification")
  end

  test "retains multiple subcategories and presents a successful pinned build" do
    package = packages(:one)
    registration = { "registry" => { "name" => "General" } }
    build = { "version" => "0.9.9", "julia" => "1.13.5", "install" => true,
              "precompile" => true, "load" => true, "load_seconds" => 0.196 }
    package.update!(catalog_metadata: { "registrations" => [registration], "latest_version" => "0.9.9",
                                       "build" => build })
    claims = %w[Geometry Optimization].map { |sub| { "category" => "Mathematics", "subcategory" => sub } }
    importer = CatalogImport.allocate
    importer.send(:import_labels, { "uuid" => package.uuid, "labels" => claims })

    get "/api/v1/packages/#{package.uuid}"
    assert_response :success
    assert_equal claims, response.parsed_body.fetch("labels").sort_by { |label| label["subcategory"] }
    assert_includes response.parsed_body.fetch("verified_install"), 'version=v"0.9.9"'
    assert_equal 0.196, response.parsed_body.dig("build", "load_seconds")
    get "/p/example"
    assert_response :success
    assert_select "summary", /Install version 0\.9\.9/
    assert_select "dd", "0.196 s"
    get "/categories"
    assert_response :success
    assert_select "main h2", "Mathematics"
    assert_select "main a[href='/c/optimization']", /Optimization/
    get "/c/optimization"
    assert_response :success
    assert_select "a[href='/p/example']", /Example/
  end
end
