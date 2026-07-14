require "test_helper"

class PackagesControllerTest < ActionDispatch::IntegrationTest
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
