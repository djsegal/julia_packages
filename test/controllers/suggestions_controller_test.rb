require "test_helper"

class SuggestionsControllerTest < ActionDispatch::IntegrationTest
  test "sorts the same archive rows for HTML and CSV" do
    %w[date package category sub_category].each do |sort|
      get suggestions_url, params: { sort: sort }
      assert_response :success
      assert_select "tbody tr", 40
      assert_select "nav[aria-label='Suggestions pages'] a[href*='sort=#{sort}']"
      get suggestions_url(format: :csv), params: { sort: sort }
      assert_response :success
      rows = CSV.parse(response.body)
      assert_equal %w[package category sub_category], rows.shift
      assert_equal 109, rows.size
      assert rows.any? { |row| row.first == "XmlStructTools" }
      assert_equal 2, rows.count { |row| row.first == "LinA" }
    end
    get "/p/xmlstructtools"
    assert_response :success
    assert_select "h1", "XmlStructTools workspace"
  end

  setup { SuggestionsController::RATE_LIMIT_STORE.clear }

  test "validates corrections and queues the pinned identity without adding a label" do
    package = packages(:one)
    category = categories(:one)
    sub_category = Category.create!(name: $category_map.values.flatten.find { |name| !$category_map.fetch(category.name).include?(name) })
    get package_correction_path(package.slug)
    assert_response :success
    assert_select "form[action=?]", suggestions_path
    assert_select "input[name='suggestion[package_uuid]'][value=?]", package.uuid

    input = { package_slug: package.slug, package_uuid: package.uuid, category_slug: category.slug,
              source_url: "https://example.com/project" }
    assert_no_difference "Suggestion.count" do
      post suggestions_path, params: { spinner: captcha_spinner, suggestion: input.merge(sub_category_slug: sub_category.slug) }
      assert_response :unprocessable_entity
      assert_select "[role=alert]", /must belong/
      post suggestions_path, params: { spinner: captcha_spinner, suggestion: input.merge(package_uuid: SecureRandom.uuid) }
      assert_response :unprocessable_entity
    end

    assert_no_difference "Label.count" do
      assert_difference "Suggestion.pending_review.count", 1 do
        post suggestions_path, params: { spinner: captcha_spinner, suggestion: input }
        assert_response :see_other
        assert_redirected_to pkg_path(package)
      end
    end
    assert_equal package.uuid, Suggestion.pending_review.last.correction_evidence.fetch("uuid")
    assert_equal input.fetch(:source_url), Suggestion.pending_review.last.correction_evidence.fetch("source_url")
    get package_correction_path(package.slug)
    assert_no_difference "Suggestion.pending_review.count" do
      post suggestions_path, params: { spinner: captcha_spinner, suggestion: input }
      assert_response :unprocessable_entity
    end
  end
  test "rate limits suggestion posts per client" do
    SuggestionsController::RATE_LIMIT_STORE.clear
    5.times { post suggestions_path, params: { suggestion: { package_slug: "x" } } }
    post suggestions_path, params: { suggestion: { package_slug: "x" } }
    assert_redirected_to suggestions_path
    assert_equal "Too many suggestions. Please try again in a minute.", flash[:alert]
  ensure
    SuggestionsController::RATE_LIMIT_STORE.clear
  end

  private

  def captcha_spinner
    Nokogiri::HTML(response.body).at_css("input[name=spinner]")["value"]
  end
end

class RuntimeManualSearchTest < ActionDispatch::IntegrationTest
  test "returns runtime bindings without a package UUID" do
    { "Base.invmod" => "Base.invmod", "@enum" => "Base.Enums.@enum",
      "Base.==" => "Base.:(==)", "Core.===" => "Core.:(===)" }.each do |query, binding|
      get "/api/v1/evidence", params: { search: query }
      assert_response :success
      match = response.parsed_body.fetch("passages").first
      assert_equal binding, match.fetch("symbol")
      assert_equal "1.13.5", match.fetch("julia_version")
      assert_nil match["uuid"]
      assert match.fetch("sources").any? { |source| source.include?(match.fetch("julia_revision")) }
    end
    get "/api/v1/search", params: { search: "Core.eval" }
    assert_equal "Core.eval", response.parsed_body.dig("runtime_evidence", "symbol")
    assert response.parsed_body.fetch("packages").all? { |row| row["uuid"].present? }
  end
end
