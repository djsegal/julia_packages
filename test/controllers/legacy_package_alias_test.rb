require "test_helper"
require "tempfile"

class LegacyPackageAliasTest < ActionDispatch::IntegrationTest
  test "a verified duplicate keeps its historical URL, metadata, edges, and categories on import" do
    canonical = packages(:one)
    legacy = Package.create!(name: canonical.name, slug: "old-example", user: canonical.user,
      github_url: canonical.repository_url, description: "Historical description")
    category = Category.create!(name: "Historical category")
    legacy.labels.create!(category: category)
    Dependency.create!(depender: packages(:two), dependee: legacy, shallow: true)
    claim = { slug: legacy.slug, uuid: canonical.uuid, legacy_name: legacy.name,
              legacy_repository: legacy.github_url, canonical_repository: canonical.repository_url }

    Tempfile.create do |file|
      file.puts claim.to_json
      file.flush
      assert_difference "Package.count", -1 do
        2.times { LegacyPackageAliases.apply(file.path) }
      end
    end
    historical = Package.aliases.find(legacy.id)
    assert_equal "Historical description", historical.description
    assert_equal canonical, historical.canonical_package
    assert_includes canonical.categories, category
    assert_includes canonical.dependents, packages(:two)

    get "/p/old-example", params: { section: "tests" }
    assert_response :moved_permanently
    assert_redirected_to "/p/example?section=tests"
    get "/api/v1/packages/old-example"
    assert_equal canonical.uuid, response.parsed_body.fetch("uuid")
    get "/api/v1/search", params: { search: "old-example" }
    assert_equal [canonical.uuid], response.parsed_body.fetch("packages").pluck("uuid")
    get "/api/v1/jump", params: { search: "old-example" }
    assert_equal canonical.uuid, response.parsed_body.fetch("other").first.fetch("uuid")
    get "/packages", params: { dependee: "old-example" }
    assert_select "a[href='/p/fixture']"
    get "/sitemap.xml"
    assert_includes response.body, "/p/example"
    assert_not_includes response.body, "/p/old-example"
  end

  test "a proven rename resolves without claiming unrelated namesakes" do
    canonical = packages(:one)
    legacy = Package.create!(name: "FormerName", user: canonical.user, github_url: canonical.repository_url)
    namesake = Package.create!(name: legacy.name, user: canonical.user,
      repository_url: "https://github.com/other/FormerName.jl", uuid: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")

    Tempfile.create do |file|
      claim = { slug: legacy.slug, uuid: canonical.uuid, legacy_name: legacy.name,
                legacy_repository: legacy.github_url, canonical_repository: canonical.repository_url }
      file.puts claim.to_json
      file.flush
      LegacyPackageAliases.apply(file.path)
    end
    get "/p/#{legacy.slug}"
    assert_redirected_to "/p/example"
    get "/p/#{namesake.slug}"
    assert_response :success
    get "/api/v1/search", params: { search: "FormerName" }
    assert_equal [namesake.uuid, canonical.uuid], response.parsed_body.fetch("packages").pluck("uuid")
  end
end
