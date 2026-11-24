require "test_helper"

class EvidenceControllerTest < ActionDispatch::IntegrationTest
  test "pasted calls resolve exact bindings inside definition scope" do
    package = packages(:one)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    package.update!(registered: true, catalog_metadata: { "latest_version" => "0.5.0", "registrations" => [
      { "registry" => { "uuid" => registry }, "versions" => { "0.5.0" => { "git-tree-sha1" => tree } } }
    ] })
    locator = { "registry" => registry, "version" => "0.5.0", "declaration_namespace" => package.name }
    EvidencePassage.create!(id: "exact-fixture-callee", package_uuid: package.uuid, tree: tree,
      kind: "declaration", symbol: "run!", excerpt: "run!(value)", locator: locator)
    EvidencePassage.create!(id: "nested-fixture-callee", package_uuid: package.uuid, tree: tree,
      kind: "declaration", symbol: "run!", excerpt: "run!(value)", locator: locator.merge("declaration_namespace" => "#{package.name}.Other"))
    callee = "#{package.name}.run!"
    query = "#{callee}(f(x::Vector{Int}); label=\"a)b\")"
    options = { search: query, scope: "definitions", package: package.uuid, version: "0.5.0" }

    get "/api/v1/evidence", params: options
    assert_response :success
    assert_equal({ "callee" => callee, "dispatch" => "unevaluated" }, response.parsed_body.fetch("definition_lookup"))
    assert_equal ["run!"], response.parsed_body.fetch("passages").pluck("symbol")
    get "/api/v1/evidence", params: options.merge(version: "0.4.0")
    assert_empty response.parsed_body.fetch("passages")
    assert_nil EvidencePassage.call_callee("#{callee}(x])")
    assert_nil EvidencePassage.call_callee("#{callee}(x) + other()")
  end

  test "short topic results cite the exact current release phrase" do
    package = packages(:one)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    package.update!(registered: true, catalog_metadata: { "latest_version" => "0.5.0", "registrations" => [
      { "registry" => { "uuid" => registry }, "versions" => { "0.5.0" => { "git-tree-sha1" => tree } } }
    ] })
    locator = { "registry" => registry, "version" => "0.5.0", "path" => "docs/src/guide.md",
                "first_line" => 12, "last_line" => 12 }
    EvidencePassage.create!(id: "exact-current-topic", package_uuid: package.uuid, tree: tree,
      kind: "paragraph", excerpt: "Use [sparse matrix factorization](@ref factorization) to solve the system.", locator: locator)
    EvidencePassage.create!(id: "exact-stale-topic", package_uuid: package.uuid, tree: "b" * 40,
      kind: "paragraph", excerpt: "Sparse matrix factorization: sparse matrix factorization.", locator: locator)

    get "/api/v1/search", params: { search: "sparse matrix factorization" }
    assert_response :success
    result = response.parsed_body.fetch("packages").find { |row| row.fetch("uuid") == package.uuid }
    assert_equal "Pinned release evidence", result.fetch("match_reason")
    assert_equal "/evidence/exact-current-topic", result.dig("match_evidence", "url")
    get "/packages", params: { search: "sparse matrix factorization" }
    assert_select "[data-match-evidence] a[href=?]", "/evidence/exact-current-topic"
    assert_select "[data-match-evidence] p:first-child", "Use sparse matrix factorization to solve the system."
    get "/api/v1/search/preview", params: { search: "sparse matrix factorization" }
    assert_not_includes response.parsed_body.fetch("packages").pluck("name"), package.name
    get "/api/v1/search", params: { search: "sparse matrix factorization", depth: "shallow" }
    assert response.parsed_body.fetch("packages").none? { |row| row["match_evidence"] }
  end

  test "GitLab publisher README locators use verified native ranges" do
    package = packages(:one)
    origin = "https://gitlab.com/group/subgroup/Example.jl"
    commit, tree, blob, project, entrypoint = %w[a b c d e].map { |char| char * 40 }
    source = "#{origin}/-/blob/#{commit}/packages/Example/README.md"
    package.update!(repository_url: origin, registered: false, catalog_metadata: {
      "subdir" => "packages/Example", "project_blob" => project, "module_oid" => entrypoint,
      "forge" => { "url" => origin, "isPrivate" => false, "defaultBranchRef" => { "target" => { "oid" => commit } } },
      "readme" => { "oid" => blob, "revision" => commit, "source" => source }
    })
    locator = { "review_scope" => "package_readme", "source_scope" => "verified_publisher_commit",
                "repository" => origin, "name" => package.name, "commit" => commit, "readme_blob" => blob,
                "project_blob" => project, "module_blob" => entrypoint, "searchable" => true,
                "path" => "packages/Example/README.md", "first_line" => 5, "last_line" => 7, "source" => "#{source}#L5-7" }
    EvidencePassage.create!(id: "gitlab-example", package_uuid: package.uuid, tree: tree, kind: "paragraph",
      excerpt: "Interpolate measurements with a cubic spline.", locator: locator)

    get "/api/v1/evidence", params: { package: package.uuid, scope: "documentation", search: "cubic spline" }
    assert_response :success
    assert_equal [locator["source"]], response.parsed_body.fetch("passages").pluck("source")
    assert_not EvidencePassage.explicit_gitlab_locator?(locator.merge("source" => "#{source}#L5-L7"))
    assert_not EvidencePassage.explicit_gitlab_locator?(locator.merge("source" => "#{source}#L5"))
    assert_not EvidencePassage.explicit_gitlab_locator?(locator.merge("repository" => origin.sub("gitlab.com", "gitlab.emse.fr")))
  end

  test "Codeberg publisher README citations preserve the exact filename" do
    origin = "https://codeberg.org/owner/Example.jl"
    commit = "a" * 40
    source = "#{origin}/src/commit/#{commit}/readme.md#L1-L2"
    locator = { "source_scope" => "verified_publisher_commit", "review_scope" => "package_readme", "repository" => origin,
                "commit" => commit, "path" => "readme.md", "first_line" => 1, "last_line" => 2, "source" => source }
    assert EvidencePassage.codeberg_readme_locator?(locator)
    assert_not EvidencePassage.codeberg_readme_locator?(locator.merge("path" => "README.md"))
  end

  test "publisher README excerpts require a current scoped package and keep release filters separate" do
    package = packages(:one)
    origin = "https://github.com/example/example"
    commit, tree, blob = %w[a b c].map { |char| char * 40 }
    path = "packages/Example/readme.md"
    source = "#{origin}/blob/#{commit}/#{path}"
    metadata = { "subdir" => "packages/Example",
                 "forge" => { "url" => origin, "isPrivate" => false, "defaultBranchRef" => { "target" => { "oid" => commit } } },
                 "readme" => { "oid" => blob, "revision" => commit, "source" => source, "path" => path } }
    package.update!(repository_url: origin, registered: false, catalog_metadata: metadata)
    locator = { "review_scope" => "package_readme", "source_scope" => "verified_publisher_commit",
                "repository" => origin, "name" => package.name, "commit" => commit, "readme_blob" => blob,
                "path" => path, "first_line" => 5, "last_line" => 5 }
    excerpt = "The 2025 experiment used a cubic spline to interpolate measurements.\n```julia\ninterpolate(samples)\n```"
    EvidencePassage.create!(id: "publisher-example", package_uuid: package.uuid, tree: tree, kind: "paragraph",
      excerpt: excerpt, locator: locator.merge("searchable" => true, "source" => "#{source}#L5-L5"))
    EvidencePassage.create!(id: "publisher-install", package_uuid: package.uuid, tree: tree, kind: "heading",
      excerpt: "Installation", locator: locator.merge("searchable" => false, "first_line" => 3, "last_line" => 3,
                                                       "source" => "#{source}#L3-L3"))
    EvidencePassage.create!(id: "publisher-wrong-path", package_uuid: package.uuid, tree: tree, kind: "paragraph",
      excerpt: "Cubic spline at an unobserved locator.", locator: locator.merge("searchable" => true,
        "path" => "packages/Example/README.md", "source" => "#{source.sub('readme.md', 'README.md')}#L5-L5"))

    get "/api/v1/evidence", params: { package: package.uuid }
    assert_response :success
    assert_equal "current_publisher_commit", response.parsed_body.fetch("release_scope")
    assert_equal %w[publisher-example publisher-install], response.parsed_body.fetch("passages").map { |row| row.fetch("url").split("/").last }

    get "/evidence", params: { package: package.uuid, scope: "documentation" }
    assert_response :success
    assert_select "a[href=?]", "#{source}#L5-L5", text: "Pinned publisher file"
    assert_select "a[href=?]", source, text: "Full pinned file", count: 2

    query = { package: package.uuid, scope: "documentation", search: "cubic spline" }
    get "/api/v1/evidence", params: query
    passage, = response.parsed_body.fetch("passages")
    assert_equal "#{source}#L5-L5", passage.fetch("source")
    assert_empty passage.keys & %w[registry version julia_version compat published_at observed_at]

    get "/api/v1/search", params: { search: "cubic spline" }
    match = response.parsed_body.fetch("packages").find { |row| row["uuid"] == package.uuid }
    assert_equal "Pinned publisher source", match.fetch("match_reason")
    assert_equal "#{source}#L5-L5", match.dig("match_evidence", "source")
    assert_equal excerpt, match.dig("match_evidence", "excerpt")
    get "/api/v1/search", params: { search: "cubic spline", registration: "registered" }
    assert_empty response.parsed_body.fetch("packages")
    get "/api/v1/search", params: { search: "cubic spline", julia_version: "1.13.5" }
    assert_empty response.parsed_body.fetch("packages")
    get "/api/v1/search", params: { search: "cubic spline", depth: "shallow" }
    assert_empty response.parsed_body.fetch("packages")
    get "/packages", params: { search: "cubic spline", depth: "deep" }
    assert_select "[data-match-evidence]", /Pinned publisher source/
    assert_select "[data-match-evidence] p:first-child", /interpolate\(samples\)/
    assert_select "[data-match-evidence] p:first-child", text: /```/, count: 0

    get "/packages", params: { search: "cubic spline" }
    assert_select "[data-match-evidence]", /Pinned publisher source/
    get "/packages", params: { search: "spline cubic" }
    assert_select "[data-match-evidence]", count: 0
    get "/packages", params: { search: "cubic spline", depth: "shallow" }
    assert_select "[data-match-evidence]", count: 0

    released = packages(:two)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    released.update!(uuid: "4895d47c-6e15-443a-bbde-3d69b3a46687", registered: true, catalog_metadata: { "latest_version" => "1.0.0", "registrations" => [
      { "registry" => { "uuid" => registry }, "versions" => { "1.0.0" => { "git-tree-sha1" => tree } } }
    ] })
    release_excerpt = EvidencePassage.create!(id: "registered-spline-example", package_uuid: released.uuid,
      tree: tree, kind: "paragraph", excerpt: "A cubic solver and a spline interpolate the data.",
      locator: { "registry" => registry, "version" => "1.0.0" })
    get "/api/v1/search", params: { search: "cubic spline" }
    assert_equal [package.uuid, released.uuid], response.parsed_body.fetch("packages").first(2).pluck("uuid")
    release_excerpt.update!(excerpt: "A cubic spline interpolates the data.")
    get "/api/v1/search", params: { search: "cubic spline" }
    assert_equal [released.uuid, package.uuid], response.parsed_body.fetch("packages").first(2).pluck("uuid")
    release_excerpt.destroy!

    original_description = released.description
    released.update!(description: "Cubic spline interpolation")
    get "/packages", params: { search: "cubic spline" }
    assert_select "#packages_table > li:first-child a[href=?]", pkg_path(released)
    assert_select "[data-match-evidence]", /Pinned publisher source/
    get "/packages", params: { search: "cubic spline", registration: "registered" }
    assert_select "[data-match-evidence]", count: 0
    released.update!(description: original_description)

    package.update!(catalog_metadata: metadata.deep_merge("readme" => { "oid" => "d" * 40 }))
    get "/packages", params: { search: "cubic spline" }
    assert_select "[data-match-evidence]", count: 0
    get "/api/v1/search", params: { search: "cubic spline" }
    assert_empty response.parsed_body.fetch("packages")
    package.update!(catalog_metadata: metadata)
    get "/api/v1/evidence", params: query.merge(search: "cubic spline on a quantum computer")
    assert_equal "current_publisher_commit", response.parsed_body.fetch("release_scope")
    assert_equal "no_indexed_match", response.parsed_body.fetch("documentation_status")
    assert_empty response.parsed_body.fetch("passages")
    get "/evidence", params: query
    assert_select "a[href=?]", source, text: "Full pinned file", count: 1
    get "/evidence/publisher-example"
    assert_select "a[href=?]", source, text: "Full pinned file", count: 1
    query_variants = [{ scope: "definitions" }, { scope: "uses" }, { version: "1.0" },
                      { julia_version: "1.13.5" }, { package: nil }, { search: "installation" }]
    query_variants.each do |variant|
      get "/api/v1/evidence", params: query.merge(variant)
      assert_response :success
      assert_empty response.parsed_body.fetch("passages")
    end

    get "/evidence/publisher-example.json"
    assert_response :success
    get pkg_path(package)
    assert_select "form[aria-label='Publisher README']", count: 1
    assert_select "a", text: "Browse publisher README excerpts", count: 1
    EvidencePassage.find("publisher-example").update!(locator: locator.merge("searchable" => false, "source" => "#{source}#L5-L5"))
    get pkg_path(package)
    assert_select "form[aria-label='Publisher README']", count: 0
    assert_select "a", text: "Browse publisher README excerpts", count: 1
    [{ fixture_excluded: true }, { repository_url: "https://github.com/example/moved" }, { registered: true },
     { catalog_metadata: metadata.deep_merge("forge" => { "isPrivate" => true }) },
     { catalog_metadata: metadata.deep_merge("readme" => { "oid" => "d" * 40 }) },
     { catalog_metadata: metadata.deep_merge("forge" => { "defaultBranchRef" => { "target" => { "oid" => "e" * 40 } } }) },
     { catalog_metadata: metadata.merge("subdir" => "packages/Other") },
     { catalog_metadata: metadata.merge("module_oid" => "f" * 40) },
     { catalog_metadata: metadata.merge("project_declarations" => { "project_blob" => "1" * 40 }) },
     { catalog_metadata: metadata.merge("source_authority" => { "status" => "unresolved", "claims" => [] }) }].each do |change|
      package.update!({ fixture_excluded: false, repository_url: origin, registered: false, catalog_metadata: metadata }.merge(change))
      assert_raises(ActiveRecord::RecordNotFound) { get "/evidence/publisher-example.json" }
      get "/api/v1/evidence", params: query
      assert_empty response.parsed_body.fetch("passages")
      assert_equal "current_release", response.parsed_body.fetch("release_scope")
    end
    get pkg_path(package)
    assert_select "form[aria-label='Publisher README']", count: 0
    assert_select "a", text: "Browse publisher README excerpts", count: 0
    assert_select "a", text: "Search this package’s evidence", count: 1
  end
end
