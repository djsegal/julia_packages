require "test_helper"

class UsersControllerTest < ActionDispatch::IntegrationTest
  test "renders users_url" do
    get users_url
    assert_response :success
  end

  test "renders user_url(users(:one))" do
    get user_url(users(:one))
    assert_response :success
  end
end
