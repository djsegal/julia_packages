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
end
