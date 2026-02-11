require "test_helper"

class SuggestionsControllerTest < ActionDispatch::IntegrationTest
  test "renders suggestions_url" do
    get suggestions_url
    assert_response :success
  end
end
