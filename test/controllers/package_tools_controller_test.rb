require "test_helper"

class PackageToolsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @downloads = ENV["JULIAPACKAGES_DOWNLOADS"]
    @browser = Rails.configuration.x.package_browser
    ENV["JULIAPACKAGES_DOWNLOADS"] = "0"
    Rails.configuration.x.package_browser = nil
  end

  teardown do
    ENV["JULIAPACKAGES_DOWNLOADS"] = @downloads
    Rails.configuration.x.package_browser = @browser
  end

  test "public tools and results are linked without app routes" do
    [packages_path(search: "Example"), saved_packages_path, selected_packages_path, package_charts_path].each do |url|
      get url
      assert_response :ok
      assert_select "a[href^='/app'], a[href^='/download'], input[type=password]", count: 0
      %w[/saved /compare/selection /charts].each do |path|
        assert_select "a[href=?]", path, minimum: 1
      end
      assert_select "script[src='/jp-browse.js']", count: 1
    end
  end

  test "published fields do not depend on visitor selections or an application" do
    %w[library charts].each do |key|
      url = package_fields_path(key)
      get url, headers: { "Accept-Encoding" => "gzip;q=0" }
      assert_response :ok
      assert_nil response.headers["Content-Encoding"]
      data = JSON.parse(response.body)
      row = data.fetch("rows").find { |item| item["id"] == packages(:one).uuid }
      assert_equal pkg_path(packages(:one)), row.fetch("path")
      assert_not row.key?("catalog_metadata")
      assert_not row.key?("user_id")
      get url, headers: { "Accept-Encoding" => "br, gzip" }
      assert_response :ok
      assert_equal "gzip", response.headers["Content-Encoding"]
      assert_equal "Accept-Encoding", response.headers["Vary"]
      assert_equal data, JSON.parse(Zlib.gunzip(response.body))
    end
    assert_raises(ActionController::RoutingError) { get "/catalog/fields/unknown" }
  end

  test "all the section jumps have one real destination" do
    get pkg_path(packages(:one))
    assert_response :ok
    buttons = css_select("[data-package-sections] [data-jump]")
    assert_predicate buttons, :present?
    buttons.each { |button| assert_select "##{button['data-jump']}", count: 1 }
    assert_select "a[data-publisher][href=?]", usr_path(packages(:one).user)
    assert_select "button[data-compare-package=?]", packages(:one).uuid
    assert_select "a[href='/saved']"
    assert_select "a[href='/charts']"
    assert_select "a[href^='/app/']", count: 0
  end
end
