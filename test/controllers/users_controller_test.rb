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

  test "browse routes agree on invalid, empty, and missing pages" do
    routes = [packages_path, trending_path, users_path, usr_path(users(:one)), cat_path(categories(:one)), suggestions_path]
    routes.each do |route|
      get "#{route}?page="
      assert_response :ok
      %w[page=0 page=-1 page=word page=2x page%5B%5D=1 page%5Ba%5D=2 page=999999 page=400].each do |query|
        get "#{route}?#{query}"
        assert_response :not_found, "#{route}?#{query}"
      end
    end
    get "#{packages_path}?page=-1&sort=name"
    assert_select "a", text: "Return to first page" do |links|
      assert_equal "/packages?sort=name", links.first["href"]
    end
    [packages_path, trending_path, users_path, cat_path(categories(:one))].each do |route|
      get "#{route}.json?page=-1"
      assert_response :not_found
      assert_equal "Page not found", response.parsed_body.fetch("error")
      get "#{route}.json?page=1"
      assert_response :ok
    end
  end

  test "the namespace directory reaches beyond 500 and keeps the unattributed alias" do
    User.insert_all!(501.times.map { |i| { name: "Owner #{i}", slug: "owner-#{i}", packages_count: 2 } })
    User.create!(name: "Unknown", packages_count: 3)
    get users_path
    assert_select "a[href='/u/unknown']", /Unattributed packages/
    get users_path, params: { page: 21 }
    assert_response :ok
    assert_select "[aria-current='page']", text: "Page 21"
    assert_select "main ul li", count: 2
    get users_path, params: { page: 22 }
    assert_response :not_found
    get "/u/unknown"
    assert_select "h1", "Unattributed packages"
  end

  test "publisher lookup matches names literally and retains pagination" do
    owners = 26.times.map { |i| { name: "Team #{i}", slug: "team-#{i}", packages_count: 4 } }
    User.insert_all!(owners + [{ name: "Team", slug: "team", packages_count: 2 }])
    get users_path, params: { namespace: "tEaM" }
    assert_response :ok
    assert_select "main ul li:first-child a[href='/u/team']"
    assert_select "a[rel='next'][href=?]", users_path(namespace: "tEaM", page: 2)
    get users_path, params: { namespace: "team", page: 2 }
    assert_response :ok
    assert_select "main ul li", count: 2
    get users_path, params: { namespace: "%" }
    assert_response :ok
    assert_select "main", /No matching publishers/
  end

  test "an exact single-package slug ranks first and publisher links retain package filters" do
    package = packages(:one)
    owner = package.user
    owner.update!(name: "Exact Forge Namespace", slug: "exact-match", packages_count: 1)
    User.create!(name: "Broad exact-match namespace", packages_count: 9)

    get users_path, params: { namespace: "EXACT-MATCH", registration: "registered", sort: "updated" }
    assert_response :ok
    assert_select "main ul li:first-child a[href=?]", usr_path(owner, registration: "registered", sort: "updated"),
                  text: /Exact Forge Namespace.*1 verified/m
  end
end
