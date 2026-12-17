require "test_helper"

class SocialTitlesTest < ActionDispatch::IntegrationTest
  test "only package pages add a Julia package suffix to their share title" do
    package = packages(:one)
    get pkg_path(package)
    assert_response :success
    assert_select 'meta[property="og:title"][content=?]', "#{package.name}.jl", count: 1

    get categories_path
    assert_response :success
    assert_select 'meta[property="og:title"][content=?]', "Topics", count: 1

    get packages_path, params: { search: "Flux" }
    assert_response :success
    assert_select 'meta[property="og:title"][content=?]', "Search results for Flux", count: 1
  end
end
