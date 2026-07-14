require "test_helper"

class TrendingControllerTest < ActionDispatch::IntegrationTest
  test "renders root_url" do
    get root_url
    assert_response :success
  end

  test "renders trending_url" do
    get trending_url
    assert_response :success
  end

  test "ranks observed zero in the newest shared request window through rollover" do
    newer, older = packages(:one), packages(:two)
    older.update!(uuid: "401da18f-175f-4f4f-9f35-0dc0af20eca6")
    write = lambda do |package, start, finish, count|
      downloads = { "start" => start, "end" => finish, "successful_user_requests" => count }
      package.update!(catalog_metadata: { "downloads" => downloads })
    end
    write.call(newer, "2026-11-11", "2026-12-10", 0)
    write.call(older, "2026-11-10", "2026-12-09", 200)
    get trending_url, params: { view: "requests", sort: "name", order: "desc" }
    assert_select "[data-request-window] time", text: "2026-12-10"
    assert_select "#packages_table li", count: 1
    assert_select "#packages_table li", /0 requests/
    assert_select ".cs-tab[href*='sort=name'][href*='order=desc']", text: "Trending"

    write.call(older, "2026-11-12", "2026-12-11", 7)
    get root_url
    assert_select "[data-request-window] time", text: "2026-12-11"
    assert_select "#packages_table li", count: 1
    assert_select "#packages_table li", /7 requests/
    get trending_url, params: { view: "requests", registration: "legacy" }
    assert_select "[data-request-window] time", text: "2026-12-11"
    assert_select "#packages_table li", count: 0

    newer.update!(catalog_metadata: {})
    older.update!(catalog_metadata: {})
    get trending_url, params: { view: "requests" }
    assert_select "p", "No package-server request window has been observed."
    assert_select "#packages_table li", count: 0
  end
end
