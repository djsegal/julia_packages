require "test_helper"

class CatalogControllerTest < ActionDispatch::IntegrationTest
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
      "compat" => { "0 - 0.5.4" => { "julia" => "1.6 - 1" }, "0.5.5 - 0.5" => { "julia" => "1.10 - 1" } },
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
    assert_equal ["1.10 - 1"], response.parsed_body.dig("declarations", "compat", "entries", "julia").pluck("value")
    assert response.parsed_body.dig("declarations", "weak_dependencies", "entries").key?("Optional")
    get "/api/v1/releases/#{package.uuid}/#{registry}/0.5.4"
    assert_response :success
    assert_nil response.parsed_body.fetch("pkgeval")
    assert_empty response.parsed_body.fetch("source_observations")
    assert_equal ["1.6 - 1"], response.parsed_body.dig("declarations", "compat", "entries", "julia").pluck("value")
    assert_empty response.parsed_body.dig("declarations", "weak_dependencies", "entries")
    get "/api/v1/evidence", params: { search: "Example.adjust!" }
    assert_response :success
    assert_equal [tree], response.parsed_body.fetch("passages").pluck("tree")
    get "/api/v1/search", params: { search: "Example.adjust!" }
    assert_response :success
    assert_equal tree, response.parsed_body.fetch("packages").first.dig("match_evidence", "tree")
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
    assert_includes response.body, "/api/v1/packages"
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
    package.update!(catalog_metadata: metadata.merge("source_authority" => { "status" => "unresolved" }))
    assert_nil package.install_command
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
    assert_includes response.parsed_body.fetch("verified_install"), 'version="0.9.9"'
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
