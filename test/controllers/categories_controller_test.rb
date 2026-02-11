require "test_helper"

class CategoriesControllerTest < ActionDispatch::IntegrationTest
  test "renders categories_url" do
    get categories_url
    assert_response :success
  end

  test "renders category_url(categories(:one))" do
    get category_url(categories(:one))
    assert_response :success
  end
end
