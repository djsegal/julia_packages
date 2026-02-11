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
