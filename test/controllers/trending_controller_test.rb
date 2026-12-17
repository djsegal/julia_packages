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
    assert_select "[data-request-window] time[datetime='2026-12-10']"
    assert_select "#packages_table li", count: 1
    assert_select "#packages_table li", /0 requests/
    assert_select ".cs-tab[href='#{trending_path}']", text: "Trending"
    assert_select ".ranking-tabs [aria-current=page]", text: "Name Z–A"
    get root_url, params: { sort: "updated", registration: "registered" }
    assert_select ".ranking-tabs .cs-tab[aria-current=page]", count: 1, text: "Updated"
    assert_select ".cs-tab[href='#{trending_path(registration: "registered", view: "requests")}']", text: "Most requested"
    assert_select "a[href='#{root_path(sort: "updated")}']", text: "Clear filters"
    assert_select "select[name=depth]", count: 0

    write.call(older, "2026-11-12", "2026-12-11", 7)
    get root_url
    assert_select "[data-request-window] time[datetime='2026-12-11']"
    assert_select "#packages_table li", count: 1
    assert_select "#packages_table li", /7 requests/
    get trending_url, params: { view: "requests", registration: "legacy" }
    assert_select "[data-request-window] time[datetime='2026-12-11']"
    assert_select "#packages_table li", count: 0

    newer.update!(catalog_metadata: {})
    older.update!(catalog_metadata: {})
    get trending_url, params: { view: "requests" }
    assert_select "p", "No package-server request window has been observed."
    assert_select "#packages_table li", count: 0
  end

  test "uses both request dates and keeps updated and ID tie ordering" do
    metadata = { "downloads" => { "start" => "2026-11-12", "end" => "2026-12-11",
                                  "successful_user_requests" => 7 } }
    older, newer, missing, other_start, legacy = 5.times.map do |index|
      Package.create!(name: "Rank #{index}", uuid: SecureRandom.uuid, updated: Date.new(2026, 12, 10),
                      user: packages(:one).user, catalog_metadata: metadata)
    end
    newer.update!(updated: Date.new(2026, 12, 11))
    missing.update!(catalog_metadata: { "downloads" => metadata["downloads"].merge("successful_user_requests" => nil) })
    other_start.update!(catalog_metadata: { "downloads" => metadata["downloads"].merge("start" => "2026-11-11") })
    legacy.update!(uuid: nil)

    get root_url
    assert_select "#packages_table > li > a", count: 2 do |rows|
      assert_equal [pkg_path(newer), pkg_path(older)], rows.map { |row| row["href"] }
    end
    newer.update!(updated: older.updated)
    get root_url
    assert_select "#packages_table > li > a", count: 2 do |rows|
      assert_equal [pkg_path(older), pkg_path(newer)], rows.map { |row| row["href"] }
    end
    newer.update!(updated: nil)
    get root_url
    assert_select "#packages_table > li > a", count: 2 do |rows|
      assert_equal [pkg_path(newer), pkg_path(older)], rows.map { |row| row["href"] }
    end
  end
end
