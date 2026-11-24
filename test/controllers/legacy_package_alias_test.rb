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
  test "a distinct publisher route points to registered history and keeps both records' evidence" do
    owner = users(:one)
    canonical = Package.create!(name: "HistoricalRegistered", user: owner, registered: true,
      uuid: "20000000-0000-0000-0000-000000000003", repository_url: "https://github.com/history/Registered.jl")
    other = Package.create!(name: "CurrentPublisher", user: owner, registered: true,
      uuid: "20000000-0000-0000-0000-000000000002", repository_url: "https://github.com/publisher/Fixture.jl",
      description: "Publisher's own description")
    registry = "23338594-aafe-5451-b93e-139f81909106"
    version = "1.0.0"
    tree = "a" * 40
    blob = "b" * 40
    canonical.update!(registered: true, description: nil, catalog_metadata: {
      "registrations" => [{ "registry" => { "uuid" => registry }, "versions" => { version => { "git-tree-sha1" => tree } } }],
      "readme_source_conflict" => {
        "status" => "different_publisher_uuid", "publisher_project" => { "uuid" => other.uuid },
        "release_identity" => { "project" => { "blob" => blob } }
      }
    })
    legacy = Package.create!(name: canonical.name, slug: "old-publisher", user: canonical.user,
      github_url: other.repository_url, description: "Historical publisher description")
    category = Category.create!(name: "Historical publisher category")
    legacy.labels.create!(category: category)
    Dependency.create!(depender: other, dependee: legacy, shallow: true)
    claim = { slug: legacy.slug, uuid: canonical.uuid, legacy_name: legacy.name,
              legacy_repository: legacy.github_url, canonical_repository: canonical.repository_url,
              historical_registration: { registry: registry, version: version, tree: tree,
                                         project_blob: blob, distinct_publisher_uuid: other.uuid } }

    Tempfile.create do |file|
      file.puts claim.to_json
      file.flush
      assert_difference "Package.count", -1 do
        2.times { LegacyPackageAliases.apply(file.path) }
      end
    end

    assert_nil canonical.reload.description
    assert_empty canonical.labels.where(category: category)
    assert_equal "Publisher's own description", other.reload.description
    assert_includes legacy.reload.categories, category
    assert_includes legacy.dependents, other
    get "/p/old-publisher", params: { section: "tests" }
    assert_redirected_to "/p/#{canonical.slug}?section=tests"
    get "/api/v1/packages/old-publisher"
    assert_equal canonical.uuid, response.parsed_body.fetch("uuid")

    former_url = "https://github.com/publisher/FormerName.jl"
    former = Package.create!(name: canonical.name, slug: "old-publisher-name", user: canonical.user,
      github_url: former_url)
    unrelated = Package.create!(name: canonical.name, slug: "other-publisher-name", user: canonical.user,
      github_url: other.repository_url)
    canonical.update!(repository_url: other.repository_url)
    redirect_claim = claim.merge(slug: former.slug, legacy_repository: former_url,
      canonical_repository: canonical.repository_url)
    historical = claim.fetch(:historical_registration)
    Tempfile.create do |file|
      bad_redirect = { from: former_url, to: "https://github.com/unrelated/Project.jl" }
      file.write(redirect_claim.merge(historical_registration: historical.merge(publisher_redirect: bad_redirect)).to_json)
      file.flush
      assert_raises(ArgumentError) { LegacyPackageAliases.apply(file.path) }
      assert_nil former.reload.canonical_package_id

      file.rewind
      file.truncate(0)
      redirect = { from: former_url, to: other.repository_url }
      file.puts redirect_claim.merge(historical_registration: historical.merge(publisher_redirect: redirect)).to_json
      file.puts claim.merge(slug: unrelated.slug,
        canonical_repository: "https://github.com/unrelated/Project.jl").to_json
      file.flush
      assert_raises(ArgumentError) { LegacyPackageAliases.apply(file.path, slugs: [former.slug, "unreviewed"]) }
      assert_nil former.reload.canonical_package_id
      assert_difference "Package.count", -1 do
        2.times { LegacyPackageAliases.apply(file.path, slugs: [former.slug]) }
      end
    end
    assert_nil unrelated.reload.canonical_package_id
    get "/p/old-publisher-name"
    assert_redirected_to "/p/#{canonical.slug}"
    assert_equal "Publisher's own description", other.reload.description
  end
end
