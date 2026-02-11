require "test_helper"

class AnalyticsControllerTest < ActionDispatch::IntegrationTest
  test "renders analytics_url" do
    get analytics_url
    assert_response :success
  end
end
