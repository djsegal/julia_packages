require "test_helper"

class CatalogControllerTest < ActionDispatch::IntegrationTest
  test "coverage prefers the active snapshot over the prior global summary" do
    revision = "a" * 64
    previous_root = ENV["JULIAPACKAGES_DATA"]
    Dir.mktmpdir do |root|
      ENV["JULIAPACKAGES_DATA"] = root
      FileUtils.mkdir_p(File.join(root, "maintenance"))
      FileUtils.mkdir_p(File.join(root, "snapshots", revision))
      File.write(File.join(root, "maintenance", "catalog-refresh.json"), { catalog_sha256: revision }.to_json)
      File.write(File.join(root, "catalog-summary.json"), { catalog_revision: "b" * 64, catalog_uuids: 1 }.to_json)
      coverage = { catalog_revision: revision, catalog_uuids: 2, registry_identities: 1, legacy_web_rows: 0,
                   packages_by_host: { registered: { "github.com" => 2 }, unregistered: {} },
                   evidence_coverage: { uuids_awaiting_first_reviewed_purpose: 1 },
                   label_review: { with_reviewed_purpose: 1, without_public_description: 1, pending_taxonomy: 0,
                                   with_operational_label_only: 0, awaiting_label_review: 0 },
                   label_review_sample: { sampled_uuids: 400, precision: 0.8399, recall: 0.9039 } }
      File.write(File.join(root, "snapshots", revision, "coverage.json"), coverage.to_json)
      get "/api/v1/coverage"
      assert_response :success
      assert_equal [revision, revision, 2], response.parsed_body.values_at("catalog_revision", "active_catalog_revision", "catalog_uuids")
      assert_equal 0, response.parsed_body.dig("label_review", "awaiting_label_review")

      get "/coverage"
      assert_response :success
      assert_select "dt", text: "Reviewed without enough public evidence", count: 1
      assert_select "dt", text: "UUIDs without a reviewed purpose", count: 0
      assert_select "p", text: /400 packages measured\s+84\.0% label precision and\s+90\.4% recall/,
                            count: 1
    ensure
      ENV["JULIAPACKAGES_DATA"] = previous_root
    end
  end

  test "GenAstro declares the General prerequisite without certifying a version-only build" do
    package = packages(:one)
    registry = { "uuid" => "ddc933a4-c310-44a3-8ada-c87ff420b2dd", "name" => "GenAstroRegistry",
                 "url" => "https://github.com/GenAstro/GenAstroRegistry.git" }
    package.update!(catalog_metadata: { "registrations" => [{ "registry" => registry, "versions" => {
      "0.1.0" => { "git-tree-sha1" => "a" * 40 }
    } }], "latest_version" => "0.1.0", "build" => { "version" => "0.1.0", "install" => true } })

    get "/api/v1/packages/#{package.uuid}"
    assert_response :success
    assert_includes response.parsed_body.fetch("install"), 'Pkg.RegistrySpec(name="General")'
    assert_nil response.parsed_body.fetch("verified_install")
  end

  test "links the archived Project UUID to its own catalog entry without transferring install evidence" do
    package = packages(:one)
    declared = packages(:two)
    declared.update!(uuid: "eaaf24f0-b2bd-11e8-22de-f3d7c5123087")
    registry = "23338594-aafe-5451-b93e-139f81909106"
    version = "0.5.0"
    tree = "a" * 40
    package.update!(catalog_metadata: {
      "registrations" => [{ "registry" => { "uuid" => registry, "name" => "General" },
                            "versions" => { version => { "git-tree-sha1" => tree } } }],
      "latest_version" => version,
      "release_identity_conflicts" => [{ "registry" => registry, "version" => version, "tree" => tree,
                                        "declared_uuid" => declared.uuid, "declared_name" => declared.name }]
    })

    get "/p/#{package.slug}"
    assert_response :success
    assert_select "a[href='/p/#{declared.slug}']", "Catalog entry for the declared UUID"

    release = "/releases/#{package.uuid}/#{registry}/#{version}"
    get release
    assert_response :success
    assert_select "#release-project-identity a[href='/p/#{declared.slug}']", count: 1
    assert_select "#release-project-identity p", text: /install instructions are withheld/

    get "/api/v1#{release}"
    assert_response :success
    assert_equal [declared.uuid, declared.name, "/p/#{declared.slug}"],
                 response.parsed_body.fetch("declared_package").values_at("uuid", "name", "url")

    declared.update!(fixture_excluded: true)
    get "/api/v1#{release}"
    assert_response :success
    assert_not response.parsed_body.key?("declared_package")
  end

  test "renders author names from the exact selected release Project" do
    package = packages(:one)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    version = "0.5.0"
    tree = "a" * 40
    selected = { "registry" => registry, "version" => version, "tree" => tree,
                 "project" => { "path" => "Project.toml", "blob" => "c" * 40,
                                "authors" => ["Research team", "A. Author"] } }
    package.update!(catalog_metadata: {
      "registrations" => [{ "registry" => { "uuid" => registry, "name" => "General" },
                            "versions" => { version => { "git-tree-sha1" => tree } } }],
      "latest_version" => version,
      "release_fields" => [selected.merge("tree" => "b" * 40, "project" => { "authors" => ["Wrong tree"] }), selected]
    })

    release = "/releases/#{package.uuid}/#{registry}/#{version}"
    get release
    assert_response :success
    assert_select "dd", text: "Research team, A. Author", count: 1
    assert_select "dd", text: "Wrong tree", count: 0

    get "/api/v1#{release}"
    assert_response :success
    assert_equal ["Research team", "A. Author"], response.parsed_body.dig("release_fields", "project", "authors")
  end

  test "repository activity matches the current origin and keeps historical observations attributed" do
    package = packages(:one)
    current = "https://github.com/NewOwner/Example.jl"
    historical = "https://github.com/OldOwner/Example.jl"
    registry = { "uuid" => "23338594-aafe-5451-b93e-139f81909106", "name" => "General" }
    package.update!(repository_url: current, catalog_metadata: {
      "registrations" => [{ "registry" => registry, "repository" => historical }],
      "publisher_repository" => current.downcase,
      "forge" => { "url" => current }
    })
    receipt = { revision: "a" * 40, start: "2026-09-14", end_exclusive: "2026-12-07",
                observed_at: "2026-12-11T00:00:00Z", weekly_commits: [0] * 12 }
    previous_root = ENV["JULIAPACKAGES_DATA"]
    Dir.mktmpdir do |root|
      ENV["JULIAPACKAGES_DATA"] = root
      folder = File.join(root, "repository-activity")
      Dir.mkdir(folder)
      File.write(File.join(folder, "#{Digest::SHA256.hexdigest(historical)}.json"), receipt.to_json)
      assert_nil package.repository_activity
      File.write(File.join(folder, "#{Digest::SHA256.hexdigest(current)}.json"), receipt.to_json)
      assert_equal current, package.repository_activity.fetch("source")
      assert_equal [[historical, registry]], package.historical_repository_activity.map { |row| row.values_at("source", "registry") }
      package.catalog_metadata["readme_source_conflict"] = { "status" => "different_publisher_uuid" }
      assert_nil package.repository_activity
    ensure
      ENV["JULIAPACKAGES_DATA"] = previous_root
    end
  end

  test "renders imported community text and structured accepted answers" do
    package = packages(:one)
    links = [
      { "title" => "Publisher reference", "url" => "https://example.org/project",
        "kind" => "project", "evidence" => "Declared by the publisher" },
      { "title" => "Community thread", "url" => "https://example.org/thread",
        "kind" => "discussion", "evidence" => { "accepted_answer" => true, "note" => "Tested by the author" } },
      { "title" => "Distribution 1.0", "url" => "https://example.org/releases/1.0", "kind" => "CRAN",
        "scope" => "external_distribution_declaration", "date" => "2026-12-11",
        "evidence" => { "declaration" => "R test environment declaration",
                        "source" => "https://example.org/source/1.0.tar.gz", "path" => "tests/Project.toml" } }
    ]
    package.update!(catalog_metadata: { "community_links" => links })

    get "/p/#{package.slug}"
    assert_response :ok
    assert_select "section[aria-labelledby='community-links'] a", count: 4
    assert_select "section[aria-labelledby='community-links'] a[href='https://example.org/source/1.0.tar.gz']", "Source declaration"
    assert_select "section[aria-labelledby='community-links'] code", "tests/Project.toml"
    assert_select "section[aria-labelledby='community-links'] p", "Accepted community answer · Tested by the author"

    get "/api/v1/packages/#{package.uuid}"
    assert_response :ok
    assert_equal links, response.parsed_body.fetch("community_links")
  end

  test "downloads example files for the exact release tree" do
    package = packages(:one)
    tree = "a" * 40
    registry = "23338594-aafe-5451-b93e-139f81909106"
    files = { "Project.toml" => "[deps]\n", "Manifest.toml" => "julia_version = \"1.13.5\"\n" }
    package.update!(catalog_metadata: { "documented_example" => { "tree" => tree, "files" => files } })

    get "/packages/#{package.uuid}/example/#{tree}/Manifest.toml"
    assert_response :ok
    assert_equal files.fetch("Manifest.toml"), response.body
    assert_match "attachment", response.headers.fetch("Content-Disposition")

    get "/packages/#{package.uuid}/example/#{'b' * 40}/Manifest.toml"
    assert_response :not_found
    get "/api/v1/packages/#{package.uuid}"
    assert_equal files, response.parsed_body.dig("documented_example", "files")

    example = { "tree" => tree, "files" => files, "registry" => registry, "version" => "1.0.0",
                "name" => "Release example", "source" => "https://example.org/source", "path" => "README.md",
                "lines" => [1, 2], "code" => "println(1)", "expected" => "1" }
    package.update!(registered: true, catalog_metadata: {
      "latest_version" => "1.1.0", "historical_documented_examples" => [example],
      "registrations" => [{ "registry" => { "uuid" => registry, "name" => "General" },
                             "versions" => { "1.0.0" => { "git-tree-sha1" => tree },
                                             "1.1.0" => { "git-tree-sha1" => "b" * 40 } } }]
    })
    get "/packages/#{package.uuid}/example/#{tree}/Manifest.toml"
    assert_response :ok
    assert_equal files.fetch("Manifest.toml"), response.body

    release = "/releases/#{package.uuid}/#{registry}"
    get "/api/v1#{release}/1.0.0", params: { tree: tree }
    assert_response :ok
    assert_equal example, response.parsed_body.fetch("documented_example")
    get "#{release}/1.0.0", params: { tree: tree }
    assert_response :ok
    assert_select "#usage-example", "Release example"
    assert_select "a[href='/packages/#{package.uuid}/example/#{tree}/Manifest.toml']", "Manifest.toml"
    get "/api/v1#{release}/1.1.0"
    assert_response :ok
    refute response.parsed_body.key?("documented_example")
  end

  test "search leaves a lexical passage unreviewed for unsupported constraints" do
    package = packages(:one)
    tree = "a" * 40
    registry = "23338594-aafe-5451-b93e-139f81909106"
    package.update!(name: "DSP", registered: true, catalog_metadata: { "latest_version" => "1.0", "registrations" => [{
      "registry" => { "uuid" => registry }, "versions" => { "1.0" => { "git-tree-sha1" => tree } }
    }] })
    passage = EvidencePassage.create!(id: "lexical-welch", package_uuid: package.uuid, tree: tree, kind: "paragraph",
      excerpt: "Welch estimates a power spectrum with unknown sampling records automatically recovered.",
      locator: { "registry" => registry, "version" => "1.0", "name" => package.name, "task" => "welch_power_density" })
    get "/api/v1/evidence", params: { search: "Welch power spectrum with unknown sampling records automatically recovered", scope: "documentation" }
    assert_response :ok
    assert_equal passage.excerpt, response.parsed_body.fetch("passages").first.fetch("excerpt")
    refute response.parsed_body.fetch("passages").first.key?("task")
    assert_equal "indexed_matches", response.parsed_body.fetch("documentation_status")
    assert_equal "welch_power_density", passage.evidence.fetch("task")
  end

  test "reviewed BibTeX parsing evidence leaves exact round trips unresolved" do
    assert EvidencePassage.reviewed_task_ids("Read a BibTeX file").present?
    assert EvidencePassage.reviewed_task_ids("Parse a BibTeX text buffer").present?
    assert_empty EvidencePassage.reviewed_task_ids("Parse a BibTeX text buffer and write the entries back unchanged")
  end

  test "Julia version search filters current authority declarations" do
    package = packages(:one)
    tree = "a" * 40
    general = "23338594-aafe-5451-b93e-139f81909106"
    alternate = "ba1bc7f1-d7f5-4c98-9c94-271b0214145b"
    registrations = [general, alternate].zip(%w[1.10-1.11 *]).map do |registry, range|
      { "registry" => { "uuid" => registry }, "versions" => { "1.0" => { "git-tree-sha1" => tree } },
        "compat" => { "1" => { "julia" => range } } }
    end
    package.update!(registered: true, catalog_metadata: { "latest_version" => "1.0", "registrations" => registrations })
    filters = { search: package.uuid, registration: "registered", julia_version: "1.0.0" }
    get "/api/v1/search", params: filters
    assert_equal [alternate], response.parsed_body.dig("packages", 0, "declared_julia_compatibility", "releases").pluck("registry")
    [general, alternate].each do |registry|
      EvidencePassage.create!(id: registry, package_uuid: package.uuid, tree: tree, kind: "paragraph",
        excerpt: "Sparse conversion", locator: { registry: registry, version: "1.0", name: package.name })
    end
    evidence_filters = { search: "Sparse conversion", package: package.uuid, scope: "documentation", julia_version: "1.0.0" }
    get "/api/v1/evidence", params: evidence_filters
    assert_response :ok
    assert_equal [alternate], response.parsed_body.fetch("passages").pluck("registry")
    get "/api/v1/evidence", params: evidence_filters.merge(version: "1.0")
    assert_response :bad_request
    assert_match "supports current release evidence", response.parsed_body.fetch("error")
    registrations.last["versions"]["1.0"]["yanked"] = true
    package.update!(catalog_metadata: { "latest_version" => "1.0", "registrations" => registrations })
    get "/api/v1/search", params: filters
    assert_empty response.parsed_body.fetch("packages")
    assert_equal [package.uuid], response.parsed_body.fetch("excluded_identities").pluck("uuid")
    get "/api/v1/search", params: filters.merge(julia_version: "1.11.99")
    assert_equal [general], response.parsed_body.dig("packages", 0, "declared_julia_compatibility", "releases").pluck("registry")
    get "/api/v1/search", params: filters.merge(julia_version: "1.10")
    assert_response :bad_request
    get "/packages", params: filters
    assert_select "input[name='julia_version'][value='1.0.0']"
    assert_select "section[aria-labelledby='release-compatibility-heading']", /no current release that declares support for Julia 1.0.0/
  end

  test "finds exact name components under native filters and sorting" do
    package = packages(:one)
    package.update!(name: "ContinuousTimeSOFFCExa", registered: false, description: "")
    labels(:one).update!(catalog_evidence: [{ "source" => "review" }])
    filters = { registration: "unregistered", topic: "mathematics" }
    %w[SOFFC Exa time].each do |query|
      get "/api/v1/search", params: filters.merge(search: query)
      assert_equal [package.uuid], response.parsed_body.fetch("packages").pluck("uuid")
      assert_equal "Name component", response.parsed_body.dig("packages", 0, "match_reason")
      get "/packages", params: filters.merge(search: query, sort: "name")
      assert_select "#packages_table a[href='/p/#{package.slug}']"
    end
    get "/api/v1/search", params: filters.merge(search: "SOFFC", registration: "registered")
    assert_empty response.parsed_body.fetch("packages")
    get "/api/v1/jump", params: { search: "SOFFC" }
    refute response.redirect?
    get "/api/v1/search", params: { search: package.uuid }
    assert_equal "UUID match", response.parsed_body.dig("packages", 0, "match_reason")
  end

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
    filters = { search: "sparse matrix", topic: "mathematics", registration: "registered" }
    link = css_select("a").find { |node| node.text == "Search pinned release evidence" }
    assert_equal filters.except(:registration).stringify_keys, Rack::Utils.parse_query(URI(link["href"]).query)
    get "/evidence", params: filters.merge(package: example.uuid)
    assert_select "form input[name=package][value='#{example.uuid}']"
    assert_select "form input[name=registration][value=registered]"
    assert_select "form input[name=topic][value=mathematics]"
    assert_select "a", text: "Search packages" do |nodes|
      assert_equal filters.stringify_keys, Rack::Utils.parse_query(URI(nodes.first["href"]).query)
    end
    Label.create!(category: labels(:one).category, package: other)
    get "/api/v1/evidence", params: filters
    assert_equal [example.uuid], response.parsed_body.fetch("passages").pluck("uuid")
    get "/api/v1/evidence", params: filters.merge(registration: "unregistered", package: example.uuid)
    assert_empty response.parsed_body.fetch("passages")
    get "/api/v1/evidence", params: filters.merge(topic: "no-reviewed-topic")
    assert_empty response.parsed_body.fetch("passages")
    get "/api/v1/evidence", params: { search: "sparse matrix", version: "0.9" }
    assert_equal ["/evidence/0.9"], response.parsed_body.fetch("passages").pluck("url")
    get "/api/v1/evidence", params: { search: "sparse matrix", version: "0.8" }
    assert_empty response.parsed_body.fetch("passages")
    example.update!(catalog_metadata: metadata.merge("latest_version" => "0.9"))
    get "/api/v1/evidence", params: filters
    assert_equal ["/evidence/0.9"], response.parsed_body.fetch("passages").pluck("url")
    example.update!(catalog_metadata: metadata.merge("latest_version" => "0.8"))
    get "/api/v1/evidence", params: filters
    assert_empty response.parsed_body.fetch("passages")
    example.update!(catalog_metadata: { "latest_version" => "1.0" })
    get "/api/v1/evidence", params: filters
    assert_empty response.parsed_body.fetch("passages")
  end

  test "uses documented Welch vocabulary within the requested release owner scope" do
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    metadata = { "latest_version" => "1.0", "registrations" => [{
      "registry" => { "uuid" => registry }, "versions" => { "1.0" => { "git-tree-sha1" => tree } }
    }] }
    dsp = packages(:one)
    other = packages(:two)
    dsp.update!(name: "DSP", registered: true, catalog_metadata: metadata)
    other.update!(uuid: "20000000-0000-0000-0000-000000000001", registered: true, catalog_metadata: metadata)
    [dsp, other].each do |owner|
      EvidencePassage.create!(id: owner.uuid, package_uuid: owner.uuid, tree: tree, kind: "paragraph",
        excerpt: "welch_pgram uses Welch averaging for power estimation.",
        locator: { "version" => "1.0", "registry" => registry, "name" => owner.name })
    end
    query = "power density of a sampled time signal with overlapping windows"
    get "/api/v1/evidence", params: { search: query, scope: "documentation" }
    assert_response :success
    assert_equal [dsp.uuid], response.parsed_body.fetch("passages").pluck("uuid")
    get "/api/v1/evidence", params: { search: query, scope: "documentation", package: other.uuid }
    assert_response :success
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
    full = response.parsed_body
    assert_equal symbols, full.dig("packages", 0, "stdlib", "symbols")
    full.fetch("packages").first.fetch("stdlib").delete("symbols")
    get "/api/v1/search", params: { search: "Example.Adjust!", summary: "compact" }
    assert_equal full, response.parsed_body
    get "/api/v1/packages", params: { registration: "stdlib" }
    full = response.parsed_body
    assert_equal symbols, full.dig("packages", 0, "stdlib", "symbols")
    full.fetch("packages").first.fetch("stdlib").delete("symbols")
    get "/api/v1/packages", params: { registration: "stdlib", summary: "compact" }
    assert_equal full, response.parsed_body
    get "/api/v1/packages/#{package.uuid}", params: { summary: "compact" }
    assert_equal symbols, response.parsed_body.dig("stdlib", "symbols")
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
    commit = "d" * 40
    source = "https://github.com/example/project.jl/blob/#{commit}/src/Example.jl#L3-4"
    [tree, "b" * 40].each do |candidate_tree|
      EvidencePassage.create!(id: candidate_tree, package_uuid: package.uuid, tree: candidate_tree,
        kind: "declaration", symbol: "adjust!", excerpt: "function adjust!(values)",
        locator: { "name" => package.name, "version" => "0.5.5", "registry" => registry,
                   "source_scope" => "exact_release_locator", "source" => source, "commit" => commit,
                   "path" => "src/Example.jl", "blob" => "f" * 40, "first_line" => 3, "last_line" => 4 })
    end
    get "/api/v1/releases/#{package.uuid}/#{registry}/0.5.5"
    assert_response :success
    assert_equal tree, response.parsed_body.fetch("source_tree")
    assert_equal evidence, response.parsed_body.fetch("pkgeval")
    assert_equal [observation], response.parsed_body.fetch("source_observations")
    assert_equal [source, commit, "/evidence/#{tree}"],
                 response.parsed_body.fetch("publisher_file").values_at("source", "commit", "url")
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
    assert_nil response.parsed_body.fetch("publisher_file")
    assert_equal ["1.6 - 1"], response.parsed_body.dig("declarations", "compat", "entries", "julia").pluck("value")
    assert_empty response.parsed_body.dig("declarations", "weak_dependencies", "entries")
    get "/api/v1/evidence", params: { search: "Example.adjust!" }
    assert_response :success
    assert_equal [tree], response.parsed_body.fetch("passages").pluck("tree")
    get "/api/v1/evidence", params: { search: "Example.adjust!", package: package.uuid, scope: "definitions" }
    assert_equal [package.uuid], response.parsed_body.fetch("package_uuids")
    assert_equal [tree], response.parsed_body.fetch("passages").pluck("tree")
    get "/api/v1/evidence", params: { search: "Example.adjust!", scope: " ", version: " " }
    assert_response :success
    assert_equal ["all", nil, "current_release"], response.parsed_body.values_at("scope", "version", "release_scope")
    assert_equal [tree], response.parsed_body.fetch("passages").pluck("tree")
    get "/api/v1/evidence", params: { search: "Example.adjust!", scope: "definitions", version: "99.0.0" }
    assert_response :success
    assert_equal "explicit_version", response.parsed_body.fetch("release_scope")
    assert_empty response.parsed_body.fetch("passages")
    { scope: "definitons", version: "not-a-version" }.each do |key, value|
      get "/api/v1/evidence", params: { search: "Example.adjust!", key => value }
      assert_response :bad_request
      assert_includes response.parsed_body.fetch("error"), key == :scope ? "scope" : "release version"
      get "/evidence", params: { search: "Example.adjust!", package: package.uuid, key => value }
      assert_response :bad_request
      assert_select "[role=alert]", count: 1
      assert_select "input[name=package][value=?]", package.uuid
    end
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

    EvidencePassage.create!(id: "a-uppercase-declaration", package_uuid: package.uuid, tree: tree,
      kind: "declaration", symbol: "Adjust!", excerpt: "function Adjust!(values)",
      locator: { "name" => package.name, "version" => "0.5.5", "registry" => registry })
    get "/api/v1/evidence", params: { search: "Example.adjust!", package: package.uuid, scope: "definitions" }
    assert_response :success
    assert_equal %w[adjust! Adjust!], response.parsed_body.fetch("passages").pluck("symbol")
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

  test "scopes downstream evidence to the package containing the reference" do
    owner = packages(:one)
    caller = packages(:two)
    caller.update!(uuid: "6f69c5c6-bd36-47f6-a693-c43e6845b3cd", registered: false)
    owner.update!(catalog_metadata: { "downstream_references" => [
      { "uuid" => caller.uuid, "name" => caller.name, "version" => "0.1.0", "symbol" => "adjust!",
        "registry" => "23338594-aafe-5451-b93e-139f81909106", "tree" => "a" * 40,
        "observation" => "static_method_extension" }
    ] })
    query = { search: "#{owner.name}.adjust!", scope: "uses" }
    get "/api/v1/evidence", params: query.merge(package: caller.uuid)
    assert_equal [caller.uuid], response.parsed_body.fetch("passages").pluck("uuid")
    get "/api/v1/evidence", params: query.merge(package: owner.uuid)
    assert_empty response.parsed_body.fetch("passages")
    get "/api/v1/evidence", params: query.merge(registration: "registered")
    assert_empty response.parsed_body.fetch("passages")
    get "/api/v1/evidence", params: query.merge(registration: "unregistered")
    assert_equal [caller.uuid], response.parsed_body.fetch("passages").pluck("uuid")
  end

  test "projects runtime observations only onto their exact release and registry" do
    package = packages(:one)
    general = "23338594-aafe-5451-b93e-139f81909106"
    alternate = "4ce79c9b-a6c3-4293-a589-1456a01f7d8e"
    tree = "a" * 40
    registration = ->(uuid) { { "registry" => { "uuid" => uuid, "name" => "Registry" },
                               "versions" => { "0.5.5" => { "git-tree-sha1" => tree } } } }
    exact = { "uuid" => package.uuid, "name" => package.name, "version" => "0.5.5", "registry" => alternate,
              "tree" => tree, "environment_current" => true, "runtime_status" => "verified",
              "registry_name" => "Alternate", "observed_at" => "2026-12-11T05:30:00Z",
              "julia" => "1.13.5", "platform" => "arm64 macOS laptop" }
    package.update!(catalog_metadata: { "latest_version" => "0.5.5", "current_runtime_status" => "loaded",
      "registrations" => [registration.call(general), registration.call(alternate)],
      "runtime_observations" => [exact, exact.merge("tree" => "b" * 40), exact.merge("uuid" => packages(:two).uuid)] })

    get "/api/v1/packages/#{package.uuid}"
    assert_equal [exact], response.parsed_body.fetch("runtime_observations")
    assert_equal package.catalog_build, response.parsed_body["build"]
    get pkg_path(package)
    assert_select "dt + dd", text: "0.5.5 · Alternate · Verified · Julia 1.13.5 · arm64 macOS laptop"
    get "/api/v1/releases/#{package.uuid}/#{alternate}/0.5.5"
    assert_equal [exact], response.parsed_body.fetch("runtime_observations")
    get "/api/v1/releases/#{package.uuid}/#{general}/0.5.5"
    assert_empty response.parsed_body.fetch("runtime_observations")
    get "/api/v1/releases/#{package.uuid}/#{alternate}/0.5.5", params: { tree: "b" * 40 }
    assert_response :not_found
    pair = { left: package.uuid, right: "/p/#{packages(:two).slug}" }
    get "/api/v1/compare", params: pair
    assert_equal [exact], response.parsed_body.fetch("packages").first.fetch("runtime_observations")
    get "/api/v1/compare", params: pair.merge(julia_version: "1.10.8")
    assert_empty response.parsed_body.fetch("packages").first.fetch("runtime_observations")
    get "/compare", params: pair
    assert_select "th[scope=row]", text: "Exact release runtime"
    assert_select "a[href=?]", "/releases/#{package.uuid}/#{alternate}/0.5.5?tree=#{tree}", text: "0.5.5 · Alternate"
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

  test "uses normalized platform declarations across publishers and enforces host floors" do
    package = packages(:one)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    trees = { "1.0" => "a" * 40, "2.0" => "b" * 40 }
    selector = { "arch" => "x86_64", "os" => "linux", "libc" => "glibc", "cxxstring_abi" => "cxx11",
                 "libstdcxx_version" => "3.4.22" }
    legacy = { "artifact" => "Demo", "selectors" => selector, "downloads" => [{ "sha256" => "c" * 64 }],
               "normalized_platform" => { "triplet" => "x86_64-linux-gnu-cxx11", "tags" => selector } }
    current = { "platform" => "aarch64-apple-darwin20", "normalized_platform" => {
      "triplet" => "aarch64-apple-darwin20", "tags" => { "arch" => "aarch64", "os" => "macos", "os_version" => "20.0.0" }
    } }
    fields = [legacy, current].zip(trees).map do |entry, (version, tree)|
      { "registry" => registry, "version" => version, "tree" => tree, "source" => "https://example.com/archive",
        "binary_artifacts" => { "declared_platforms" => [entry], "platform_source" => { "path" => "Artifacts.toml" } } }
    end
    package.update!(catalog_metadata: {
      "registrations" => [{ "registry" => { "uuid" => registry }, "versions" => trees.transform_values { |tree| { "git-tree-sha1" => tree } } }],
      "release_fields" => fields
    })
    [
      ["1.0", "x86_64-linux-gnu-cxx11", legacy],
      ["1.0", "arch=x86_64,os=linux", legacy],
      ["1.0", "x86_64-linux-gnu-libgfortran5-cxx11-julia_version+1.13.5", legacy],
      ["1.0", "arch=x86_64,os=linux,libgfortran_version=5,cxxstring_abi=cxx11,julia_version=1.13.5", legacy],
      ["1.0", "x86_64-linux", legacy],
      ["1.0", "x86_64-linux-gnu-cxx03", nil],
      ["1.0", "x86_64-linux-musl-cxx11", nil],
      ["1.0", "x86_64-linux-gnu-cxx11-libstdcxx21", nil],
      ["1.0", "arch=x86_64,os=linux,libstdcxx_version=3.4.21", nil],
      ["1.0", "x86_64-linux-gnu-cxx11-libstdcxx22", legacy],
      ["2.0", "arch=aarch64,os=macos", current],
      ["2.0", "aarch64-apple-darwin21", current],
      ["2.0", "aarch64-apple-darwin20-julia_version+1.13.5", current],
      ["2.0", "arch=aarch64,os=macos,os_version=20", current],
      ["2.0", "aarch64-apple-darwin19", nil]
    ].each do |version, platform, expected|
      get "/api/v1/releases/#{package.uuid}/#{registry}/#{version}", params: { platform: platform }
      assert_response :ok
      selection = response.parsed_body.fetch("release_selection").first
      assert_equal (expected ? "declared_entries" : "no_matching_indexed_entry"), selection.dig("artifacts", "status")
      assert_equal (expected ? [expected] : []), selection.dig("artifacts", "matches")
      assert_equal "unmeasured", selection.dig("build", "install")
    end
    get "/api/v1/releases/#{package.uuid}/#{registry}/1.0", params: { platform: "x86_64-linux-gnu-vendor+specific" }
    assert_equal "unknown", response.parsed_body.fetch("release_selection").first.dig("artifacts", "status")
    get "/api/v1/releases/#{package.uuid}/#{registry}/1.0", params: { platform: "libgfortran_version=5" }
    assert_equal "no_matching_indexed_entry", response.parsed_body.fetch("release_selection").first.dig("artifacts", "status")
  end

  test "topic directory exposes distinct reviewed counts and searchable slugs" do
    subject = categories(:one)
    topic = Category.create!(name: "Exact reviewed topic")
    claim = { "category" => subject.name, "subcategory" => topic.name }
    labels(:one).update!(catalog_evidence: [claim, claim])
    Label.create!(category: topic, package: packages(:one), catalog_evidence: [claim])
    get "/api/v1/topics"
    assert_response :ok
    row, = response.parsed_body.fetch("topics")
    assert_equal [subject.name, topic.name, topic.slug, 1], row.values_at("subject", "topic", "slug", "package_count")
    get row.fetch("search_url"), params: { search: packages(:one).uuid }
    assert_equal [packages(:one).uuid], response.parsed_body.fetch("packages").pluck("uuid")
    get "/categories"
    assert_select "a[href=?]", row.fetch("url")
    get "/categories.json"
    assert_kind_of Array, response.parsed_body
  end

  test "renders dated quota observations alongside the stable registry entries" do
    tree = "a" * 40
    catalog = "b" * 64
    registry = "23338594-aafe-5451-b93e-139f81909106"
    version = "1.0"
    stamp = "2026-12-11T00:00:00+00:00"
    uuid = packages(:one).uuid
    base = { "uuid" => uuid, "name" => "Demo", "tree" => tree, "registry" => registry,
             "version" => version, "observed_at" => stamp }
    runtime = base.merge("kind" => "runtime_observation", "phase" => "precompile",
                         "status" => "job_quota", "receipt_sha256" => "c" * 64,
                         "julia" => "1.13.5", "platform" => "arm64 macOS laptop")
    addition = base.merge("kind" => "registry_addition", "registry_before" => "d" * 64, "registry_after" => "e" * 64)
    old_root = ENV["JULIAPACKAGES_DATA"]
    Dir.mktmpdir do |root|
      ENV["JULIAPACKAGES_DATA"] = root
      snapshot = File.join(root, "snapshots", catalog)
      FileUtils.mkdir_p(snapshot)
      FileUtils.mkdir_p(File.join(root, "maintenance"))
      File.write(File.join(root, "maintenance", "catalog-refresh.json"), { catalog_sha256: catalog }.to_json)
      File.write(File.join(snapshot, "observations.json"), [runtime, addition].to_json)
      get "/observations.json"
      assert_includes response.parsed_body.fetch("observations"), runtime
      get "/observations"
      assert_select "li", /Precompile · Job quota · Julia 1.13.5/
      get "/observations.atom"
      assert_response :ok
      entries = Nokogiri::XML(response.body).remove_namespaces!.xpath("//entry")
      assert_equal 2, entries.size
      assert_includes entries.map { |row| row.at_xpath("id").text },
        "urn:juliapackages:registry_addition:#{uuid}:#{registry}:#{version}:#{tree}:#{addition['registry_before']}:#{addition['registry_after']}"
      quota = entries.find { |row| row.at_xpath("id").text.include?(runtime["receipt_sha256"]) }
      assert_includes quota.at_xpath("link")["href"], "/releases/#{uuid}/#{registry}/#{version}?tree=#{tree}"
    end
  ensure
    ENV["JULIAPACKAGES_DATA"] = old_root
  end

  test "retained global and package feeds keep their exact snapshot and archive outcomes" do
    active = "a" * 64
    historical = "b" * 64
    stamp = "2026-12-10T00:00:00Z"
    uuid = packages(:one).uuid
    registry = "23338594-aafe-5451-b93e-139f81909106"
    release = { "uuid" => uuid, "name" => "Demo", "source" => "https://example.org/release",
                "tag" => "v1.0", "published_at" => stamp }
    archive = release.except("tag", "published_at").merge("kind" => "release", "registry" => registry,
      "version" => "1.0", "tree" => "a" * 40, "method" => "http_404", "observed_at" => stamp)
    old_root = ENV["JULIAPACKAGES_DATA"]
    Dir.mktmpdir do |root|
      ENV["JULIAPACKAGES_DATA"] = root
      FileUtils.mkdir_p(File.join(root, "maintenance"))
      File.write(File.join(root, "maintenance", "catalog-refresh.json"), { catalog_sha256: active }.to_json)
      [active, historical].each do |pin|
        snapshot = File.join(root, "snapshots", pin)
        FileUtils.mkdir_p(File.join(snapshot, "package-feeds"))
        File.write(File.join(snapshot, "manifest-compact.json"), { snapshot: pin, observed_at: stamp }.to_json)
        latest = pin == active
        File.write(File.join(snapshot, "changes.json"), (latest ? [] : [release]).to_json)
        File.write(File.join(snapshot, "observations.json"), (latest ? [] : [archive, archive.except("method")]).to_json)
        File.write(File.join(snapshot, "package-feeds", "#{uuid.first(3)}.json"),
                   { uuid => { "observations" => [archive], "releases" => [release] } }.to_json)
      end

      get "/changes.json", params: { snapshot: historical }
      assert_equal [historical, [release]], response.parsed_body.values_at("catalog_revision", "releases")
      get "/changes"
      assert_select "ol li", count: 0
      get "/changes.atom", params: { snapshot: historical }
      assert_includes response.body, "/changes.atom?snapshot=#{historical}"
      assert_includes response.body, "Demo v1.0"
      get "/observations", params: { snapshot: historical }
      assert_select "li", /Archive request returned HTTP 404/
      assert_select "li", /Release archive check/
      assert_select "li a[href=?]", "/releases/#{uuid}/#{registry}/1.0?tree=#{archive['tree']}", count: 2
      get "/observations.atom", params: { snapshot: historical, uuid: uuid, kind: "release" }
      assert_includes response.body, "Archive request returned HTTP 404"
      assert_includes response.body, "kind=release&amp;snapshot=#{historical}&amp;uuid=#{uuid}"
      get "/observations.json", params: { snapshot: historical, kind: "mirror" }
      assert_equal [historical, []], response.parsed_body.values_at("catalog_revision", "observations")
      assert_includes response.parsed_body.fetch("self_url"), "kind=mirror&snapshot=#{historical}"
      %w[html atom json].each do |format|
        %w[changes observations].each do |feed|
          ["bad", "c" * 64, ["nested"]].each do |pin|
            get "/#{feed}.#{format}", params: { snapshot: pin }
            assert_response :not_found
          end
        end
        get "/observations.#{format}", params: { kind: "typo" }
        assert_response :bad_request
      end
    end
  ensure
    ENV["JULIAPACKAGES_DATA"] = old_root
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

  test "namespaces imported README headings and preserves ordinary references" do
    package = packages(:one)
    revision = "a" * 40
    repository = "https://github.com/example/Example.jl"
    package.update!(repository_url: repository)
    package.readme.update!(source_url: "#{repository}/blob/#{revision}/README.md", html: <<~HTML)
      <a id="readme" name="install" href="#install">Installation</a>
      <div class="markdown-heading"><h1>Read me</h1><a class="anchor" id="user-content-readme" aria-label="Permalink: Read me" href="#readme"><svg></svg></a></div>
      <h3 id="typing"><a href="#typing">Typing</a></h3>
      <div class="markdown-heading"><h3>Repeated heading</h3><a class="anchor" href="#typing"></a></div>
      <h3 id="démo">Démo</h3><a href="#d%C3%A9mo">Unicode target</a>
      <ul><li><a href="#readme">Contents</a></li><li><a href="docs/start.md#intro">Reference</a></li></ul>
      <p>Excerpt <a href="https://example.com/manual#intro">Manual</a> <a href="javascript:alert(1)">Unsafe</a>.</p>
    HTML

    get "/p/example"
    assert_response :success
    assert_select "#readme", 1
    assert_select ".markdown-body a[name]", 0
    assert_select "h1", 1
    assert_select ".markdown-body h3#package-readme-readme", "Read me"
    assert_select ".markdown-body h4#package-readme-typing", 1
    assert_select ".markdown-body a[href='#package-readme-typing']", "Typing"
    assert_select ".markdown-body a[href='#package-readme-d%C3%A9mo']", "Unicode target"
    assert_select ".markdown-body a[href='#package-readme-readme']", "Contents"
    assert_select ".markdown-body a[href='#install']", "Installation"
    assert_select ".markdown-body a[href='#{repository}/blob/#{revision}/docs/start.md#intro']", "Reference"
    assert_select ".markdown-body a[href='https://example.com/manual#intro']", "Manual"
    assert_select ".markdown-body a[href^='javascript:'], .markdown-body a.anchor", 0
    assert_includes response.body, "Excerpt"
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
