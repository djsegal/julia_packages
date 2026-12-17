require "test_helper"

class UsersControllerTest < ActionDispatch::IntegrationTest
  test "owner collisions persist across rebuilds and preserve old links" do
    original = User.create!(name: "ExampleOrg")
    other = User.create!(name: "exampleorg")
    stable = other.slug
    assert_equal "exampleorg-#{Digest::SHA256.hexdigest(other.name).first(8)}", stable
    old = "exampleorg-#{SecureRandom.uuid}"
    other.update!(slug: old)
    2.times { User.stabilize_slugs! }
    assert_equal stable, other.reload.slug
    assert_equal original, User.find_permalink("exampleorg")
    assert_equal other, User.find_permalink(old)
    assert_equal other, User.find_permalink(stable)
    assert_not_equal old, User.create!(name: old).slug
    get usr_path(old)
    assert_response :success
    get user_path(stable)
    assert_response :success
  end

  test "publisher lists declared release authors without requiring a repository move" do
    package = packages(:one)
    registry = SecureRandom.uuid
    tree = "a" * 40
    registration = { registry: { uuid: registry }, versions: { "1.0.0" => { "git-tree-sha1" => tree } } }
    release = { registry: registry, version: "1.0.0", tree: tree,
      project: { path: "Project.toml", blob: "b" * 40, authors: ["Declared Author"] } }
    package.update!(catalog_metadata: { registrations: [registration], release_fields: [release] })
    get user_path(package.user)
    assert_response :success
    assert_select "section[aria-labelledby=publisher-history] li", /Declared Author/
    package.update!(catalog_metadata: { registrations: [registration], release_fields: [release.merge(tree: "c" * 40)] })
    get usr_path(package.user)
    assert_response :success
    assert_select "section[aria-labelledby=publisher-history]", count: 0
  end

  test "previous publisher sees moves for a package owned by another user" do
    package = packages(:one)
    previous = users(:two)
    packages(:two).update!(repository_url: "https://github.com/JuliaComputing/Fixture.jl")
    move = { "kind" => "publisher_repository_move", "repository" => package.repository_url,
      "previous_repository" => "https://github.com/juliacomputing/Example.jl",
      "source" => "https://github.com/JuliaLang/Example.jl/blob/#{"f" * 40}/README.md#L1",
      "declaration_blob" => "e" * 40, "destination_project" => { "uuid" => package.uuid } }
    package.update!(catalog_metadata: { "source_history" => [move] })
    get usr_path(previous)
    assert_response :success
    assert_select "a[href=?]", move.fetch("source"), text: "Documented repository move"
    package.update!(catalog_metadata: {})
    get user_path(previous)
    assert_response :success
    assert_select "a[href=?]", move.fetch("source"), count: 0
  end

  test "fixture-only owners disappear from both routes until they have an active package" do
    owner = User.create!(name: "FixtureOnly")
    retired = Package.create!(name: "TestOnly", user: owner, uuid: SecureRandom.uuid)
    retired.update!(fixture_excluded: true)
    User.update_counters(owner.id, packages_count: -1)
    [usr_path(owner), user_path(owner), user_path(owner, format: :json)].each do |route|
      get route
      assert_response :not_found
    end
    assert User.exists?(owner.id)
    assert Package.unscoped.exists?(retired.id)
    Package.create!(name: "PublicExample", user: owner, uuid: SecureRandom.uuid)
    get usr_path(owner)
    assert_response :success
    assert_select "a[href=?]", pkg_path(retired), count: 0
  end

  test "renders users_url" do
    get users_url
    assert_response :success
  end

  test "renders user_url(users(:one))" do
    get user_url(users(:one))
    assert_response :success
  end

  test "browse routes agree on invalid, empty, and missing pages" do
    routes = [packages_path, trending_path, users_path, usr_path(users(:one)), cat_path(categories(:one)), suggestions_path]
    routes.each do |route|
      get "#{route}?page="
      assert_response :ok
      %w[page=0 page=-1 page=word page=2x page%5B%5D=1 page%5Ba%5D=2 page=999999 page=400].each do |query|
        get "#{route}?#{query}"
        assert_response :not_found, "#{route}?#{query}"
      end
    end
    get "#{packages_path}?page=-1&sort=name"
    assert_select "a", text: "Return to first page" do |links|
      assert_equal "/packages?sort=name", links.first["href"]
    end
    [packages_path, trending_path, users_path, cat_path(categories(:one))].each do |route|
      get "#{route}.json?page=-1"
      assert_response :not_found
      assert_equal "Page not found", response.parsed_body.fetch("error")
      get "#{route}.json?page=1"
      assert_response :ok
    end
  end

  test "the namespace directory reaches beyond 500 and keeps the unattributed alias" do
    User.insert_all!(501.times.map { |i| { name: "Owner #{i}", slug: "owner-#{i}", packages_count: 2 } })
    User.create!(name: "Unknown", packages_count: 3)
    get users_path
    assert_select "main ul a[href='/u/unknown']", count: 0
    assert_select "a[href='/u/unknown']", "Browse packages without a known publisher"
    get users_path, params: { namespace: "Unknown" }
    assert_select "main ul a[href='/u/unknown']", count: 0
    get users_path, params: { page: 21 }
    assert_response :ok
    assert_select "[aria-current='page']", text: "Page 21"
    assert_select "main ul li", count: 1
    get users_path, params: { page: 22 }
    assert_response :not_found
    get "/u/unknown"
    assert_select "h1", "Unattributed packages"
    assert_select "main img", count: 0
    assert_select "main p", /without a known publisher/
  end

  test "publisher lookup matches names literally and retains pagination" do
    owners = 26.times.map { |i| { name: "Team #{i}", slug: "team-#{i}", packages_count: 4 } }
    User.insert_all!(owners + [{ name: "Team", slug: "team", packages_count: 2 }])
    get users_path, params: { namespace: "tEaM" }
    assert_response :ok
    assert_select "main ul li:first-child a[href='/u/team']"
    assert_select "a[rel='next'][href=?]", users_path(namespace: "tEaM", page: 2)
    get users_path, params: { namespace: "team", page: 2 }
    assert_response :ok
    assert_select "main ul li", count: 2
    get users_path, params: { namespace: "%" }
    assert_response :ok
    assert_select "main", /No matching publishers/
  end

  test "an exact single-package slug ranks first and publisher links retain package filters" do
    package = packages(:one)
    owner = package.user
    owner.update!(name: "Exact Forge Namespace", slug: "exact-match", packages_count: 1)
    User.create!(name: "Broad exact-match namespace", packages_count: 9)

    get users_path, params: { namespace: "EXACT-MATCH", registration: "registered", sort: "updated" }
    assert_response :ok
    assert_select "main ul li:first-child a[href=?]", usr_path(owner, registration: "registered", sort: "updated"),
                  text: /Exact Forge Namespace.*1 package/m
  end

  test "publisher icons follow the matching GitHub namespace only" do
    get users_path, params: { namespace: "JuliaLang" }
    expected = publisher_photo_path(login: "JuliaLang")
    assert_select 'main img[src=?][referrerpolicy="no-referrer"]', expected, count: 1
    assert_select 'main img[style=?][onload=?]', 'opacity:0', 'this.style.opacity=1', count: 1
    assert_select 'main img[onerror=?]', 'this.remove()', count: 1
    packages(:one).update!(repository_url: "https://github.com/Other/Example.jl")
    get users_path, params: { namespace: "JuliaLang" }
    assert_select "main img", count: 0
  end
end
