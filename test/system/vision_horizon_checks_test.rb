require "application_system_test_case"

class VisionHorizonChecksTest < ApplicationSystemTestCase
  test "follows the package index to the dated catalog coverage" do
    stamp = "2026-12-10T00:00:00Z"
    previous_root = ENV["JULIAPACKAGES_DATA"]
    Dir.mktmpdir do |root|
      ENV["JULIAPACKAGES_DATA"] = root
      FileUtils.mkdir_p(File.join(root, "maintenance"))
      File.write(File.join(root, "maintenance", "catalog-refresh.json"), { loaded_at: stamp }.to_json)
      File.write(File.join(root, "catalog-summary.json"), { observed_at: stamp, catalog_uuids: 1, registry_identities: 1,
        packages_by_host: { registered: { "github.com" => 1 }, unregistered: {} } }.to_json)
      visit packages_path
      within("footer") { click_link "Catalog coverage" }
      assert_current_path coverage_path
      assert_selector "h1", text: /coverage/i
      assert_selector "main time[datetime='#{stamp}']"
      assert_selector :xpath, "//dt[normalize-space(.)='Catalog package identities']/following-sibling::dd[1]", text: "1"
    end
  ensure
    ENV["JULIAPACKAGES_DATA"] = previous_root
  end

  test "preserves category and explicit URL filters during native search" do
    category = categories(:one)
    filters = { sort: "name", order: "desc", registration: "registered" }
    visit category_path(category, **filters)
    assert_selector "form[role=search][action='#{cat_path(category)}'] #search:not([data-package-search])"

    labels(:one).update!(catalog_evidence: { "category" => category.name, "subcategory" => "Algebra" })
    visit category_path(category, **filters)
    form = find("#search").ancestor("form")
    assert_equal packages_path, form[:action]
    within form do
      assert_selector "#search[data-package-search]"
      assert_selector "input[name=topic][value='#{category.slug}']", visible: :all
      assert_selector "input[name=registration][value=registered]", visible: :all
      assert_selector "input[name=sort][value=name]", visible: :all
      assert_selector "input[name=order][value=desc]", visible: :all
    end
    visit packages_path(**filters, search: "Example", topic: category.slug)
    assert_selector "#packages_table a[href='#{pkg_path(packages(:one))}']", text: /Example/
    assert_no_selector "#packages_table a[href='#{pkg_path(packages(:two))}']"
  end

  test "walks four native package pages and compares their UUID API evidence" do
    general = "23338594-aafe-5451-b93e-139f81909106"
    alternate = "4ce79c9b-a6c3-4293-a589-1456a01f7d8e"
    tree = "a" * 40
    commit = "b" * 40
    stamp = "2026-12-10T00:00:00Z"
    version = "0.5.5"
    repository = "https://github.com/example/workspace"
    example = packages(:one)
    non_general = Package.create!(name: "AlternateFixture", slug: "alternate-fixture", uuid: SecureRandom.uuid,
      registered: true, repository_url: "https://github.com/example/alternate", user: example.user)
    monorepo = Package.create!(name: "MonorepoFixture", slug: "monorepo-fixture", uuid: SecureRandom.uuid,
      registered: false, repository_url: repository, user: example.user)
    missing = Package.create!(name: "UndocumentedFixture", slug: "undocumented-fixture", uuid: SecureRandom.uuid,
      registered: true, repository_url: "https://github.com/example/undocumented", user: example.user)
    register = ->(id, name) do
      { "latest_version" => version, "registrations" => [{ "registry" => { "uuid" => id, "name" => name,
        "url" => "https://github.com/example/#{name}" },
        "versions" => { version => { "git-tree-sha1" => tree } } }] }
    end
    manual = { "url" => "https://example.org/stable/", "role" => "manual", "title" => "Example manual",
      "version_context" => "Stable manual for 0.5.5", "source" => "#{example.repository_url}/blob/#{commit}/README.md",
      "observed_at" => stamp }
    snippet = { "version" => version, "registry" => general, "tree" => tree, "source" => manual.fetch("source"),
      "path" => "README.md", "lines" => [3, 4], "code" => "using Example\nExample.domath(7)", "expected" => "12" }
    example.update!(catalog_metadata: register.call(general, "General").merge("documentation_evidence" => [manual],
      "documented_example" => snippet,
      "build" => { "version" => version, "source_tree" => tree, "julia" => "1.13.5", "platform" => "arm64 macOS",
        "observed_at" => stamp, "install" => true, "precompile" => true, "load" => true }))
    non_general.update!(catalog_metadata: register.call(alternate, "FixtureRegistry"))
    missing.update!(catalog_metadata: register.call(general, "General"))
    subdir = "packages/MonorepoFixtureWithLongProjectDirectoryName"
    project_path = "#{subdir}/Project.toml"
    project_source = "#{repository}/blob/#{commit}/#{project_path}"
    monorepo.update!(repository_url: repository, catalog_metadata: { "subdir" => subdir,
      "project_declarations" => { "scope" => "verified_repository_commit", "revision" => commit,
        "repository" => repository, "subdir" => subdir, "path" => project_path, "source" => project_source } })

    [example, non_general, monorepo, missing].each do |package|
      visit pkg_path(package)
      assert_selector "h1", text: package.name
      html = Nokogiri::HTML(page.html)
      click_link "JSON record"
      detail = JSON.parse(page.body)
      assert_equal package.uuid, detail.fetch("uuid")
      assert_equal version, detail["latest_version"] if package.registered?
      if (url = detail["documentation"])
        assert_equal url, html.at_css("#official-manual")[:href]
        date = detail.fetch("documentation_evidence").first.fetch("observed_at")
        assert_equal date, html.at_css("#documentation-evidence time")[:datetime]
      else
        assert_nil html.at_css("#official-manual")
      end
      unless detail["build"]
        labels = html.css("dt").map { |node| node.text.strip }
        assert_empty labels & ["Local build", "Install check", "Precompile check", "Load check", "Test check"]
      end
      if package.registered?
        assert_includes html.at_css("#install-command").text, detail.fetch("install")
        registry = detail.fetch("registrations").first.dig("registry", "uuid")
        href = html.at_css("a[href^='/releases/#{package.uuid}/#{registry}/']")[:href]
        visit href
        assert_selector "h1", text: /#{package.name}.*#{version}/
        visit "/api/v1#{href}"
        release = JSON.parse(page.body)
        assert_equal [detail.fetch("uuid"), registry, detail.fetch("latest_version"), tree],
          [release.fetch("uuid"), release.dig("registry", "uuid"), *release.values_at("version", "source_tree")]
        if (documented = detail["documented_example"])
          assert_equal documented, release.fetch("documented_example")
          assert_equal documented.fetch("code"), html.at_css("#usage-command").text
          assert_includes html.text, "Documented output."
        end
        if detail["build"]
          assert_equal detail["build"].slice("install", "precompile", "load"), release.fetch("local_build").slice("install", "precompile", "load")
          assert_equal "Passed", html.at_xpath("//dt[normalize-space(.)='Load check']/following-sibling::dd[1]").text.strip
        else
          assert_includes html.text, "Pending for #{version}"
        end
      else
        assert_equal subdir, detail.fetch("subdir")
        assert_includes html.at_css("#install-command").text, detail.fetch("install")
        assert_includes html.text, "Verified source at #{detail.fetch('project_declarations').fetch('revision')}"
        assert_equal project_source, html.at_css("section[aria-labelledby='project-declarations'] a")[:href]
        assert_includes html.text, subdir
      end
    end
  end
end
