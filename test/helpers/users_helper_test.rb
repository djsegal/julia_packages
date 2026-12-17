require "test_helper"

class UsersHelperTest < ActionView::TestCase
  test "a public publisher uses our image endpoint" do
    assert_equal "/publisher-photos/SciML", publisher_photo_url("https://github.com/SciML")
  end

  test "only an exact GitHub namespace can provide a photo" do
    [nil, "", "http://github.com/Test", "https://github.com.evil.example/Test",
     "https://github.com/@Test", "https://gitlab.com/Test", "https://github.com/..",
     "https://github.com/Other/User", "https://github.com/A?a", "https://github.com/B#frag",
     "https://github.com/a%2fb", "https://github.com/Test\n"].each do |url|
      assert_nil publisher_photo_url(url)
    end
  end
end
