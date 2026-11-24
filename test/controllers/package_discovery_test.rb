require "test_helper"

class PackageDiscoveryTest < ActionDispatch::IntegrationTest
  test "all package search surfaces have a native form and shared preview endpoint" do
    get root_path
    assert_response :ok
    assert_search_form("search")
    assert_search_form("landing-search")
    assert_search_form("package-jump-query")

    get pkg_path(packages(:one))
    assert_response :ok
    assert_search_form("search")
    assert_select "title", "Example · Julia Packages"
  end

  test "preview ranks exact normalized names and includes purpose, category, and URL" do
    get api_v1_search_preview_path, params: { search: " eXaMpLe.JL " }
    assert_response :ok
    assert_equal({
      "name" => "Example", "description" => "Example Julia package",
      "category" => "Mathematics", "url" => pkg_path(packages(:one))
    }, response.parsed_body.fetch("packages").first)
  end

  test "preview limits results to eight and observes filters" do
    9.times do |index|
      Package.create!(name: "Preview#{index}", description: "Search probe", user: users(:one), registered: true)
    end
    get api_v1_search_preview_path, params: { search: "Preview" }
    assert_response :ok
    assert_equal 8, response.parsed_body.fetch("packages").length
    get api_v1_search_preview_path, params: { search: "Preview", registration: "unregistered" }
    assert_empty response.parsed_body.fetch("packages")
  end

  test "native submission renders exact results, highlights literal matches, and retains the query" do
    packages(:one).update!(description: 'An Example with <a href="https://example.org">text</a>.')
    get packages_path, params: { search: "ExAmPlE.JL" }
    assert_response :ok
    assert_select "title", "Search results for ExAmPlE.JL · Julia Packages"
    assert_select "input#search[value='ExAmPlE.JL']"
    assert_select "#packages_table li:first-child a[href=?] mark", pkg_path(packages(:one)), "Example"
    assert_select "[data-package-description] mark", "Example"
    assert_includes css_select("[data-package-description]").first.text, '<a href="https://example.org">'
  end

  test "typos offer a correction and a miss offers nearest names and top categories" do
    labels(:one).update!(catalog_evidence: { "category" => "Mathematics" })
    get packages_path, params: { search: "Exampel" }
    assert_response :ok
    assert_select "p", /Did you mean/
    assert_select "a[href=?]", packages_path(search: "Example"), "Example"

    packages(:two).update!(name: "Plots")
    get api_v1_search_preview_path, params: { search: "Pltos" }
    assert_equal "Plots", response.parsed_body.fetch("packages").first.fetch("name")
    get packages_path, params: { search: "Pltos" }
    assert_select "p", /Did you mean/
    assert_select "a[href=?]", packages_path(search: "Plots"), "Plots"

    get packages_path, params: { search: "quuxxyz" }
    assert_response :ok
    assert_select "p", "Nearest package names"
    assert_select "a[href=?]", packages_path(search: "Example"), "Example"
    assert_select "p", "Top categories"
    assert_select "a[href=?]", packages_path(topic: "mathematics"), "Mathematics"
  end

  test "an empty short task offers shorter searches with current evidence in the same scope" do
    package = packages(:one)
    registry = PackageSearch::GENERAL.then { |value| JSON.parse(value).dig("registrations", 0, "registry", "uuid") }
    tree = "a" * 40
    package.update!(catalog_metadata: { "latest_version" => "1.0.0", "registrations" => [{
      "registry" => { "uuid" => registry, "name" => "General" },
      "versions" => { "1.0.0" => { "git-tree-sha1" => tree } }
    }] })
    EvidencePassage.create!(id: "c" * 64, package_uuid: package.uuid, tree: tree, kind: "paragraph",
                            excerpt: "Works with banded matrices.", locator: { "path" => "README.md", "registry" => registry,
                              "version" => "1.0.0", "first_line" => 1, "last_line" => 1 })
    get packages_path, params: { search: "banded matrices arithmetic", registration: "registered" }
    assert_response :ok
    assert_select "p", "Try a shorter search"
    assert_select "p", text: "Nearest package names", count: 0
    link = packages_path(search: "banded matrices", registration: "registered", depth: "deep")
    assert_select "a[href=?]", link, text: "banded matrices"
    get link
    assert_select "#packages_table a[href=?]", pkg_path(package), minimum: 1
    get packages_path, params: { search: "banded matrices arithmetic", registration: "unregistered" }
    assert_select "p", text: "Try a shorter search", count: 0
    get packages_path, params: { search: "banded matrices arithmetic", depth: "shallow" }
    assert_select "p", text: "Try a shorter search", count: 0
  end

  test "sorts and filters survive shared URLs and rows include observed release date, downloads, and stars" do
    right = packages(:one)
    left = packages(:two)
    right.update!(name: "RankB", description: "seekable packages", catalog_metadata: {
      "downloads" => { "successful_user_requests" => 1_234 },
      "forge" => { "latestRelease" => { "publishedAt" => "2026-01-02T03:04:05Z" } }
    })
    left.update!(name: "RankA", description: "seekable packages", registered: true, catalog_metadata: {
      "downloads" => { "successful_user_requests" => 50 },
      "forge" => { "latestRelease" => { "publishedAt" => "2026-09-10T11:12:13Z" } }
    })
    { relevance: right, downloads: right, release: left, name: left }.each do |sort, first|
      get packages_path, params: { search: "seekable", registration: "registered", sort: sort }
      assert_response :ok
      assert_select "#packages_table > li:first-child > a[href=?]", pkg_path(first)
      assert_select "select#sort option[selected][value=?]", (sort == :relevance ? "" : sort.to_s)
      assert_select "input[type=hidden][name='registration'][value='registered']", minimum: 1
      assert_select "[data-result-stats] time[datetime='2026-01-02']"
      assert_select "[data-result-stats] span", "1,234 downloads"
      assert_select "[data-result-stats] span", "4 stars"
    end
  end

  test "browser search discovery advertises an OpenSearch template" do
    get packages_path
    assert_select "link[rel=search][type='application/opensearchdescription+xml'][href=?]", opensearch_path
    get opensearch_path
    assert_response :ok
    assert_equal "application/opensearchdescription+xml", response.media_type
    xml = Nokogiri::XML(response.body)
    assert_equal "#{packages_url}?search={searchTerms}", xml.at_xpath("//*[local-name()='Url']")["template"]
  end

  test "package header links and copy controls use the package's own source and docs" do
    package = packages(:one)
    package.update!(catalog_metadata: {
      "documentation_evidence" => [{ "role" => "manual", "url" => "https://example.org/manual", "version_context" => "1.0",
        "title" => "Manual", "source" => "https://example.org/README", "observed_at" => "2026-01-02T03:04:05Z" }]
    })
    get pkg_path(package)
    assert_response :ok
    assert_select "a[href='https://example.org/manual']", "Official manual"
    assert_select "header a[href='https://github.com/JuliaLang/Example.jl']", "Source"
    assert_select "header a[href='https://github.com/JuliaLang/Example.jl/issues']", "Issues"
    assert_select "button[data-copy-command='install-shortcut-0']", "Copy REPL command"
    assert_select "code#install-shortcut-0", "] add Example"
    assert_select "button[data-copy-command='install-shortcut-1']", "Copy Julia command"
    assert_select "code#install-shortcut-1", 'using Pkg; Pkg.add("Example")'
  end

  private

  def assert_search_form(id)
    assert_select "form[method=get][action=?]", packages_path, minimum: 1 do
      assert_select "input##{id}[name=search][data-package-search=?]", api_v1_search_preview_path
      assert_select "div##{id}-options[role=listbox][hidden]"
    end
  end
end
