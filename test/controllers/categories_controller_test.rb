require "test_helper"

class CategoriesControllerTest < ActionDispatch::IntegrationTest
  test "topics and both sidebars include the whole taxonomy even without imported category rows" do
    Category.create!(name: "Obsolete category")
    get categories_path
    assert_response :success
    assert_select "main section[data-taxonomy-subject]", $category_map.size
    assert_select "main section[data-taxonomy-subject] li", $category_map.values.sum(&:size)
    assert_select "main h2", text: "Obsolete category", count: 0
    assert_select "details summary", text: "Show all subcategories", minimum: 1
    assert_select "main a[href='/c/embedded-hardware-interfaces']", /Embedded hardware interfaces\s*0 packages/

    get packages_path
    assert_response :success
    assert_select ".cs-sidebar-nav__desktop details[data-taxonomy-subject]", $category_map.size
    assert_select ".cs-sidebar-nav__mobile details[data-taxonomy-subject]", $category_map.size
    assert_select ".cs-sidebar-nav__mobile details[data-taxonomy-subject] li", $category_map.values.sum(&:size)

    get categories_path(sub_category: "engineering")
    assert_select "main section[data-taxonomy-subject=engineering]", 1
    assert_select "main section[data-taxonomy-subject]", 1

    get cat_path("embedded-hardware-interfaces")
    assert_response :success
    assert_select "h1", "Embedded hardware interfaces Packages"
    assert_select "p", /0 labeled packages/
  end

  test "one grouped query counts distinct reviewed packages and excludes legacy labels" do
    mathematics = categories(:one)
    algebra = Category.create!(name: "Abstract algebra")
    claim = { "category" => mathematics.name, "subcategory" => algebra.name }
    labels(:one).update!(catalog_evidence: claim)
    2.times { Label.create!(category: algebra, package: packages(:one), catalog_evidence: [claim, claim]) }
    Label.create!(category: mathematics, package: packages(:one), catalog_evidence: [claim])
    Label.create!(category: mathematics, package: packages(:two))
    queries = []
    ActiveSupport::Notifications.subscribed(->(*args) { queries << args.last[:sql] }, "sql.active_record") do
      get api_v1_topics_path
    end
    assert_response :success
    assert_equal 1, queries.count { |sql| sql.match?(/COUNT\(DISTINCT .*GROUP BY.*categories/i) }
    body = response.parsed_body
    assert_equal $category_map.size, body.fetch("subjects").size
    assert_equal $category_map.values.sum(&:size), body.fetch("topics").size
    assert_equal 1, body.fetch("subjects").find { |row| row.fetch("slug") == mathematics.slug }.fetch("package_count")
    assert_equal 1, body.fetch("topics").find { |row| row.fetch("slug") == algebra.slug }.fetch("package_count")

    get cat_path(algebra)
    assert_select "p", /1 labeled package/
    assert_select "#packages_table a[href=?]", pkg_path(packages(:one)), 1
    assert_select "#packages_table a[href=?]", pkg_path(packages(:two)), 0
  end

  test "legacy URLs permanently redirect to current topics or the directory" do
    CategoriesController::LEGACY_TOPICS.each do |slug, current|
      get cat_path(slug)
      assert_response :moved_permanently
      assert_redirected_to cat_path(current)
      assert_includes Category.taxonomy_names_by_slug, current
    end
    get category_path("file-io", registration: "registered")
    assert_response :moved_permanently
    assert_redirected_to cat_path("data-and-i-o", registration: "registered")

    Category.create!(name: "Computer vision", slug: "computer-vision-imported")
    get cat_path("computer-vision-imported")
    assert_response :moved_permanently
    assert_redirected_to cat_path("computer-vision")

    get cat_path("retired-unmapped")
    assert_response :moved_permanently
    assert_redirected_to categories_path

    %w[mathematics chemistry optimization physics].each do |current|
      get cat_path(current)
      assert_response :success
    end
  end
end
