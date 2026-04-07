require "test_helper"

class AnalyticsControllerTest < ActionDispatch::IntegrationTest
  test "renders analytics_url" do
    get analytics_url
    assert_response :success
    assert_select "h2", text: "Visits by country"
    assert_select "script[src*='analytics-']", count: 1
    assert_no_match(/GeoChart/, response.body)

    get root_url
    assert_response :success
    assert_select "script[src*='analytics-']", count: 0
  end
end
