require "test_helper"

class UiHelperTest < ActionView::TestCase
  test "buttons and links keep native activation and disabled semantics" do
    assert_dom fragment(ui_button("Search", type: "submit")), "button[type='submit']", text: "Search"
    assert_dom fragment(ui_button("Search", disabled: true)), "button[disabled]"
    assert_dom fragment(ui_button("Browse", href: "/packages")), "a[href='/packages']"
    assert_dom fragment(ui_button("Browse", href: "/packages", disabled: true)), "span[aria-disabled=true]:not([href])"
    assert_dom fragment(ui_link("Browse", "/packages", current: "page")), "a[aria-current=page]"
  end

  test "fields connect names hints and validation without discarding caller attributes" do
    html = fragment(ui_input("package[query]", label: "Search", hint: "Use a name", error: "Required",
      id: "query", aria: { describedby: "help" }, required: true))
    assert_dom html, "label[for=query]", text: "Search"
    assert_dom html, "input#query[required][name='package[query]'][aria-invalid=true][aria-describedby='help query-hint query-error']"
    assert_dom html, "p#query-error", text: "Required"
    assert_dom fragment(ui_select("registry", [["General", "general"], ["Other", "other"]],
      label: "Registry", selected: "other", disabled: true)), "select[disabled] option[value=other][selected]"
  end

  test "navigation uses current page with native links" do
    html = fragment(ui_tabs([["Packages", "/packages"], ["Topics", "/categories"]], label: "Browse", current: "/packages"))
    assert_dom html, "nav[aria-label=Browse] a[aria-current=page][href='/packages']", count: 1
    assert_dom html, "a[href='/categories']:not([aria-current])", count: 1
    assert_dom fragment(ui_nav_item("Topics", "/categories", current: true)), "a[aria-current=page]"
  end

  test "content helpers escape strings and accept Rails safe values" do
    html = fragment(ui_description_list([["<Registry>", tag.strong("General")]]))
    assert_dom html, "dt", text: "<Registry>"
    assert_dom html, "dd strong", text: "General"
    assert_dom fragment(ui_list_row("<Package>", "/p/example")), "li a[href='/p/example'] p", text: "<Package>"
  end

  private

  def fragment(html)
    Nokogiri::HTML.fragment(html)
  end
end
