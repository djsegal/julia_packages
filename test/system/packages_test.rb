require "application_system_test_case"

class PackagesTest < ApplicationSystemTestCase
  test "browse a package and follow its category without JavaScript" do
    visit packages_path
    click_on "Example"
    assert_selector "h1", exact_text: "Example"
    assert_selector "h2", text: "Install"
    assert_text 'Pkg.add("Example")'
    labels(:one).update!(catalog_evidence: { "category" => "Mathematics", "subcategory" => "Abstract algebra" })
    visit category_path(categories(:one))
    assert_text "Example"
  end
end
