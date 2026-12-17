require "test_helper"

class PackagesControllerTest < ActionDispatch::IntegrationTest
  test "package topics are alphabetical regardless of label insertion order" do
    package = packages(:one)
    evidence = [{ "method" => "registry" }]
    labels(:one).update!(catalog_evidence: evidence)
    category = Category.create!(name: "Algorithms")
    first = { "method" => "reviewed_release_purpose" }
    package.labels.create!(category: category, catalog_evidence: [first, first])

    get pkg_path(package)
    assert_response :success
    links = css_select("section[aria-labelledby=topics] > ul > li > a")
    assert_equal [cat_path(category), cat_path(categories(:one))], links.map { |link| link["href"] }

    get "/api/v1/packages/#{package.uuid}"
    assert_response :success
    assert_equal [first, *evidence], response.parsed_body.fetch("labels")
  end

  test "topic links require the exact current README blob, commit and line" do
    package = packages(:one)
    commit = "a" * 40
    url = "#{package.repository_url}/blob/#{commit}/README.md"
    readme = { "source" => url, "status" => "observed", "revision" => commit, "oid" => "b" * 40 }
    package.update!(catalog_metadata: { "readme" => readme })
    claim = { "method" => "astra_evidence_review", "source" => "#{url}#L12",
              "subcategory" => "Examples and tutorials", "revision" => readme["oid"] }
    labels(:one).update!(catalog_evidence: [
      claim, claim, claim.merge("revision" => "c" * 40), claim.merge("source" => "#{url}#L0"),
      claim.merge("source" => "#{url}#L12?next=1"), claim.merge("source" => "#{url.sub(commit, "d" * 40)}#L12")
    ])
    get pkg_path(package)
    assert_response :success
    assert_select "section[aria-labelledby=topics] details li", count: 1, text: /Examples and tutorials · line 12/
    assert_select "section[aria-labelledby=topics] details a[href=?]", claim["source"], count: 1

    conflict = { "status" => "different_publisher_uuid", "catalog_scope" => { "repository" => package.repository_url },
                 "publisher_project" => { "name" => "Other", "uuid" => SecureRandom.uuid,
                                          "source" => url.sub("README.md", "Project.toml") },
                 "publisher_readme" => { "source" => url } }
    package.update!(catalog_metadata: { "readme" => readme, "readme_source_conflict" => conflict })
    get pkg_path(package)
    assert_response :success
    assert_select "section[aria-labelledby=topics] details", count: 0

    release_url = url.sub(commit, "d" * 40)
    release = readme.merge("source_scope" => "pinned_forge_file", "source" => release_url,
                           "revision" => "d" * 40, "version" => "1.0.0")
    package.update!(catalog_metadata: { "readme" => release,
                                        "readme_source_conflict" => conflict.merge("readme_disposition" => "checked_release") })
    get pkg_path(package)
    assert_response :success
    assert_select "details a[href=?]", release_url, text: "View the verified README"
    assert_select "#readme", count: 0
    assert_not_includes response.body, "The README on this page"
  end

  test "desktop and mobile catalog navigation identify the current page" do
    destinations = {
      packages_path(search: "Example") => "All Packages",
      pkgs_path => "All Packages",
      root_path => "Rankings",
      trending_path => "Rankings",
      cat_path(categories(:one)) => "View all",
      users_path => "Publishers"
    }

    destinations.each do |path, label|
      get path
      assert_response :success
      assert_select "nav[aria-label='Browse catalog']", count: 2 do |menus|
        menus.each do |menu|
          assert_select menu, "a[aria-current='page']", count: 1, text: label
          if path == cat_path(categories(:one))
            assert_select menu, "a[aria-current='page'][aria-label='View all Mathematics packages'][href='#{path}']"
          end
        end
      end
    end
  end

  test "publisher migration links resolve the related UUID for ordinary HTML and wildcard requests" do
    package, related = packages(:one), packages(:two)
    related.update!(uuid: "ee78f7c6-11fb-53f2-987a-cfe4a2b5a57a")
    migration = { kind: "publisher_package_migration", finding: "The publisher combined the packages.",
                  related_uuid: related.uuid, source: "https://example.com/announcement",
                  changelog: "https://example.com/history", announced_on: "2025-06-25" }
    package.update!(catalog_metadata: { source_history: [migration] })

    ["text/html", "*/*"].each do |accept|
      get pkg_path(package), headers: { "Accept" => accept }
      assert_response :ok
      assert_select "nav[aria-label='On this page'] a[href='#related-sources']", "Publisher migration"
      assert_select "details#related-sources[open] a[href=?]", pkg_path(related), "#{related.name} package"
    end
  end

  test "archive lookup prioritizes an exact name and retains stable mirror and publisher links" do
    get package_history_index_path, params: { q: "ControlCore.JL" }
    assert_response :ok
    assert_select "form[role=search][action=?]:not([data-remote])", package_history_index_path
    assert_select "ul a[href=?]", package_history_path("ControlCore"), "ControlCore"
    get package_history_index_path, params: { q: "slOan" }
    assert_response :ok
    assert_select "ul a", "SloanDigitalSkySurvey"
    get package_history_path("ControlCore")
    assert_select "a[href=?]", "https://github.com/KTH-AC/ControlCore.jl", "Original publisher repository"
    assert_select "a", "Historical source mirror"
    assert_select "a", "src/ControlCore.jl"
  end

  test "sparse daily request counts stay scoped to the package and preserve zero" do
    package = packages(:one)
    days = [0, nil, 1_234] + Array.new(27)
    downloads = { start: "2026-11-11", end: "2026-12-10", http_statuses: [200, 302],
                  successful_user_requests: 1_234, daily_counts: days }
    package.update!(catalog_metadata: { downloads: downloads })
    get pkg_path(package)
    assert_response :ok
    assert_select "section[aria-labelledby=daily-requests-heading]" do
      assert_select "p", /2 of 30 days observed/
      assert_select "tbody tr", 30
      assert_select "tbody tr:nth-child(1) th", "2026-11-11"
      assert_select "tbody tr:nth-child(1) td", "0"
      assert_select "tbody tr:nth-child(2) td", "No observation"
      assert_select "tbody tr:nth-child(3) td", "1,234"
      assert_select "tbody tr:last-child th", "2026-12-10"
    end
    get "/api/v1/packages/#{package.uuid}"
    assert_equal downloads.stringify_keys, response.parsed_body.fetch("downloads")
    get "/api/v1/search", params: { search: package.uuid }
    assert_equal downloads.except(:daily_counts).stringify_keys, response.parsed_body.fetch("packages").first.fetch("downloads")
  end

  test "Julia 0.x evidence has its own exact lookup and preserves current namesakes" do
    get packages_path, params: { search: " MetadataTools.JL " }
    assert_response :ok
    assert_select "a[href=?]", package_history_path("MetadataTools"), "Julia 0.x registry record for MetadataTools"

    [package_history_path("MetadataTools.jl"), "/p/metadatatools", "/packages/metadatatools.jl"].each do |path|
      get path
      assert_response :ok
      assert_select "time[datetime='2017-12-02']"
      assert_select "a", "src/MetadataTools.jl"
    end

    current = packages(:one)
    current.update!(name: "MetadataTools", slug: "metadatatools")
    get "/p/metadatatools"
    assert_response :ok
    assert_select "h2", text: "Recorded in the Julia 0.x registry", count: 0
    get packages_path, params: { search: "MetadataTools", registration: "registered", sort: "name" }
    assert_select "a[href=?]", package_history_path("MetadataTools"), count: 0
    get "/api/v1/search", params: { search: "MetadataTools" }
    assert_equal [current.uuid], response.parsed_body.fetch("packages").pluck("uuid")
    get package_history_path("MetadataTools")
    assert_select "a", "src/MetadataTools.jl"
  end

  test "empty search preserves the query while offering filter recovery" do
    query = "missingpackage1377"
    get packages_url, params: { search: query, registration: "registered", depth: "shallow", sort: "name" }
    assert_response :ok
    assert_select "a[href=?]", packages_path(search: query, depth: "shallow", sort: "name"), "Search without filters"

    get packages_url, params: { search: query }
    assert_response :ok
    assert_select "a[href='#search']", "Edit your search"
    assert_select "input#search[value=?]", query
  end

  test "renders packages_url" do
    get packages_url
    assert_response :success
  end

  test "renders package_url(packages(:one))" do
    get package_url(packages(:one))
    assert_response :success
  end

  test "search resolves names, UUIDs, and probable misspellings across the catalog" do
    package = packages(:one)
    package.update!(catalog_metadata: { "registrations" => [{ "registry" => {
      "uuid" => "23338594-aafe-5451-b93e-139f81909106"
    } }] })
    packages(:two).update!(name: "Example", uuid: "383873c6-af48-4a2d-b0d7-0c131ac43af4")
    get packages_url(format: :json), params: { search: "EXAMPLE.JL" }
    assert_response :success
    assert_equal [package.id, packages(:two).id], response.parsed_body.pluck("id")
    get packages_url(format: :json), params: { search: package.uuid }
    assert_equal [package.id], response.parsed_body.pluck("id")
    get packages_url(format: :json), params: { search: "Exampel", registered: "true" }
    assert_equal [package.id], response.parsed_body.pluck("id")
    get root_url, params: { search: package.uuid }
    assert_redirected_to packages_path(search: package.uuid)
  end

  test "indexed prose skips oversized tokens and honors explicit sort" do
    packages(:one).update!(name: "Zoo", search: "x" * 3000 + " sparse factorization")
    packages(:two).update!(name: "Alpha", search: "sparse factorization")
    get packages_url(format: :json), params: { search: "sparse factorization", sort: "name" }
    assert_response :success
    assert_equal %w[Alpha Zoo], response.parsed_body.pluck("name")
  end

  test "exact names precede publisher aliases by default and explicit sorts take priority" do
    exact, publisher = packages(:one), packages(:two)
    exact.update!(name: "Alpha", stars: 1)
    publisher.update!(name: "Zoo", stars: 4, catalog_metadata: { "publisher_alias" => { "name" => "Alpha" } })

    get packages_url(format: :json), params: { search: "Alpha.jl" }
    assert_response :success
    assert_equal [exact.id, publisher.id], response.parsed_body.pluck("id")

    %w[name stars].each do |sort|
      get packages_url(format: :json), params: { search: "Alpha.jl", sort: sort, order: "desc" }
      assert_response :success
      assert_equal [publisher.id, exact.id], response.parsed_body.pluck("id")
    end
  end

  test "browse keeps unknown observations after measured zero in both directions" do
    unknown, zero = packages(:one), packages(:two)
    unknown.update!(stars: nil, updated: nil)
    zero.update!(stars: 0, updated: Time.utc(2026, 1, 1))
    expected = [zero.id, unknown.id]
    get packages_url, params: { sort: "stars" }
    assert_response :success
    assert_select "#packages_table a[href=?]", pkg_path(zero), text: /0 stars/
    assert_select "#packages_table a[href=?] span.tabular-nums", pkg_path(unknown), count: 0

    [{}, { sort: "stars", order: "asc" }, { sort: "stars", order: "desc" },
     { sort: "updated", order: "asc" }, { sort: "updated", order: "desc" }].each do |params|
      get packages_url(format: :json), params: params
      assert_response :success
      assert_equal expected, response.parsed_body.pluck("id")
    end
  end

  test "matching case breaks ties between names with the same authority" do
    namesake, exact = packages(:one), packages(:two)
    namesake.update!(name: "aoc2026", registered: false)
    exact.update!(name: "AoC2026", registered: false, uuid: "20000000-0000-0000-0000-000000000001")

    get "/api/v1/search", params: { search: "AoC2026.JL" }
    assert_response :success
    assert_equal [exact.uuid, namesake.uuid], response.parsed_body.fetch("packages").pluck("uuid")
  end

  test "filters the same package evidence in website and catalog search" do
    package = packages(:one)
    package.update!(catalog_metadata: { "latest_version" => "0.5.5", "build" => { "load" => true } })
    filters = { search: "Example", registration: "registered", build: "loaded" }
    get packages_url(format: :json), params: filters
    assert_response :success
    assert_equal [package.id], response.parsed_body.pluck("id")
    get "/api/v1/search", params: filters
    assert_response :success
    assert_equal [package.uuid], response.parsed_body.fetch("packages").pluck("uuid")
    get "/api/v1/search", params: filters.merge(build: "pending")
    assert_empty response.parsed_body.fetch("packages")
  end
end
