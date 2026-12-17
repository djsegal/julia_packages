require "test_helper"

class ExploreControllerTest < ActionDispatch::IntegrationTest
  setup do
    @package = packages(:one)
    @subject = categories(:one)
    @subcategory = Category.create!(name: "Linear Algebra")
    Label.find_or_initialize_by(package: @package, category: @subject).update!(
      catalog_evidence: [{ category: @subject.name, subcategory: @subcategory.name }]
    )
    @package.update!(catalog_metadata: {
      downloads: { start: "2026-11-29", end: "2026-12-12",
                   daily_counts: [25] * 7 + [50] * 7, successful_user_requests: 525,
                   http_statuses: [200, 302] }
    })
  end

  test "hub links to an evidence-backed subject landing" do
    get explore_path
    assert_response :success
    assert_select "a[href=?]", explore_topic_path(@subject.slug), @subject.name
    assert_select "li", /350 from 2026-12-06 through 2026-12-12, up from 175/

    get explore_topic_path(@subject.slug)
    assert_response :success
    assert_select "h2", "Start here"
    assert_select "a[href=?]", cat_path(@subcategory), @subcategory.name
    assert_select "h2", "How do I…"

    get explore_topic_path(@subcategory.slug)
    assert_response :not_found
  end

  test "ecosystem membership is based on the repository owner and threshold" do
    4.times do |index|
      Package.create!(name: "Member#{index}", uuid: SecureRandom.uuid,
        repository_url: "https://github.com/julialang/Member#{index}.jl", user: @package.user)
    end
    get explore_ecosystems_path(owner: "JuliaLang")
    assert_response :success
    assert_select "a[href=?]", explore_ecosystem_path("github.com/julialang")

    get explore_ecosystem_path("github.com/julialang")
    assert_response :success
    assert_select "h2", "Members"
    assert_select "#ecosystem-members + ul li", 5

    get explore_ecosystem_path("github.com/unknown")
    assert_response :not_found
  end

  test "weekly HTML advertises an Atom feed with request evidence" do
    get explore_weekly_path
    assert_response :success
    assert_select "link[type='application/atom+xml']"

    get explore_weekly_path(format: :atom)
    assert_response :success
    assert_equal "application/atom+xml", response.media_type
    xml = Nokogiri::XML(response.body) { |config| config.strict }
    assert_equal "http://www.w3.org/2005/Atom", xml.root.namespace.href
    assert_includes xml.at_xpath("//atom:entry/atom:summary", "atom" => xml.root.namespace.href).text, "350 successful user requests"
  end

  test "weekly Atom keeps the same rising entry when a package changes slugs" do
    id = explore_weekly_url(anchor: "#{@package.uuid}-rising-2026-12-12")
    %w[example example-7876af07].each do |slug|
      @package.update_column(:slug, slug)
      get explore_weekly_path(format: :atom)
      assert_response :success
      xml = Nokogiri::XML(response.body) { |config| config.strict }
      entry = xml.at_xpath("//a:entry[a:id=$id]", { "a" => xml.root.namespace.href }, { "id" => id })
      assert entry, "missing stable entry #{id}"
      assert_equal pkg_url(@package), entry.at_xpath("./a:link", "a" => xml.root.namespace.href)["href"]
    end
  end

  test "package page links to declared dependency highlights" do
    downstream = packages(:two)
    downstream.update!(uuid: SecureRandom.uuid)
    Dependency.create!(depender: downstream, dependee: @package, shallow: true)
    get pkg_path(@package)
    assert_response :success
    assert_select "#related-packages-heading", "Related packages"
    assert_select "a[href=?]", pkg_path(downstream), downstream.name
    assert_select "a[href=?]", explore_path, "Explore Julia packages"
  end
end
