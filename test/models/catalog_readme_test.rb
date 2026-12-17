require "test_helper"
require "digest/sha1"
require "rake"
require "tmpdir"

class CatalogReadmeTest < ActiveSupport::TestCase
  test "catalog import retains the exact alias README and clears stale or out-of-scope text" do
    package = packages(:one)
    source = "https://github.com/display/example/blob/#{'a' * 40}/README.md"
    evidence = { "oid" => "b" * 40, "source" => source }
    repository = "https://github.com/registry/example.git"
    forge = { "url" => "https://github.com/display/example", "description" => "Pinned example" }
    record = { "uuid" => package.uuid, "name" => package.name, "registrations" => [{}],
               "repository" => repository, "forge" => forge, "readme" => evidence }
    package.update!(repository_url: forge["url"], description: forge["description"],
                    catalog_metadata: { "readme" => evidence }, search: "Example Pinned example lexicalbody")
    package.readme.update!(revision: evidence["oid"], source_url: source, html: "<p>lexicalbody</p>", is_empty: false)

    Dir.mktmpdir do |dir|
      path = File.join(dir, "catalog.jsonl")
      import = ->(row) do
        File.write(path, JSON.generate(row) + "\n")
        CatalogImport.new(registry_path: path, legacy_path: File.join(dir, "absent.csv")).call
        package.reload.search
      end

      assert_equal "Example Pinned example lexicalbody", import.call(record)
      assert_equal "Example Pinned example", import.call(record.merge("readme" => evidence.merge("source" => source.sub("/display/", "/other/"))))
      package.update!(search: "Example Pinned example lexicalbody")
      assert_equal "Example Pinned example", import.call(record.merge("readme" => evidence.merge("oid" => "c" * 40)))
      package.update!(search: "Example Pinned example lexicalbody")
      assert_equal "Example", import.call(record.merge("subdir" => "nested", "readme" => nil))
      assert package.readme.reload.is_empty?
      assert_nil package.readme.html
      assert_nil package.readme.revision
      assert_nil package.readme.source_url
    end
  end

  test "catalog conflict clears the foreign rendered README and prior forge description" do
    package = packages(:one)
    repository = "https://github.com/registry/example"
    package.update!(repository_url: repository, website: "#{repository}/docs",
                    description: "Foreign prose", search: "Example Foreign prose lexicalbody")
    package.readme.update!(revision: "b" * 40, source_url: "#{repository}/README.md", is_empty: false)
    record = { "uuid" => package.uuid, "name" => package.name, "registrations" => [{}],
               "repository" => repository, "forge" => { "description" => "Foreign prose" },
               "readme_source_conflict" => { "status" => "different_publisher_uuid" } }

    Dir.mktmpdir do |dir|
      path = File.join(dir, "catalog.jsonl")
      File.write(path, JSON.generate(record) + "\n")
      2.times { CatalogImport.new(registry_path: path, legacy_path: File.join(dir, "absent.csv")).call }
    end

    assert_nil package.reload.description
    assert_nil package.website
    assert_equal package.name, package.search
    assert package.readme.reload.is_empty?
    assert_equal repository, package.repository_url
  end

  test "install recipes skip empty and yanked registry releases while preserving legacy metadata" do
    package = packages(:one)
    general = { "registry" => { "name" => "General" }, "versions" => {} }
    package.assign_attributes(registered: true, catalog_metadata: { "registrations" => [general], "latest_version" => "1.0" })
    general = package.catalog_metadata["registrations"].first
    build = { "version" => "1.0", "install" => true }
    [{}, { "1.0" => { "yanked" => true, "git-tree-sha1" => "b" * 40 } }].each do |versions|
      general["versions"] = versions
      assert_nil package.install_command
      assert_empty package.general_shortcut_commands
      assert_nil package.verified_install_command(build)
    end
    general["versions"]["2.0"] = { "git-tree-sha1" => "c" * 40 }
    assert_includes package.install_command, package.uuid
    assert_nil package.verified_install_command(build)
    general.delete("versions")
    assert_includes package.verified_install_command(build), 'version=v"1.0"'
  end

  test "withholds a registry recipe when the selected archive declares a different UUID" do
    package = packages(:one)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    observation = { "registry" => registry, "version" => "1.0", "tree" => tree, "declared_uuid" => "another UUID" }
    registration = { "registry" => { "name" => "General", "uuid" => registry },
                     "versions" => { "1.0" => { "git-tree-sha1" => tree } } }
    metadata = { "registrations" => [registration], "latest_version" => "1.0", "release_identity_conflicts" => [observation] }
    package.assign_attributes(registered: true, catalog_metadata: metadata)
    assert_nil package.install_command
    assert_nil package.verified_install_command({ "install" => true, "version" => "1.0" })
    assert_nil package.release_identity_conflict(registry, "1.0", "b" * 40)
    assert_nil package.release_identity_conflict("other", "1.0", tree)
    package.catalog_metadata["latest_version"] = "2.0"
    assert_includes package.install_command, package.uuid
  end

  test "catalog import preserves registry observations without adopting redirected forge metadata" do
    package = packages(:one)
    repository = "https://github.com/registry/example"
    redirected = "https://github.com/other/example"
    source = "#{redirected}/blob/#{'a' * 40}/README.md"
    package.update!(repository_url: redirected, description: "Redirect target prose",
                    catalog_metadata: { "readme" => { "oid" => "b" * 40, "source" => source } })
    package.readme.update!(revision: "b" * 40, source_url: source, is_empty: false)
    observation = { "repo" => redirected, "status" => "current_project_differs" }
    historical = { "type" => "partial_registry_package_observation", "versions" => {} }
    record = { "uuid" => package.uuid, "name" => package.name, "registrations" => [{}], "repository" => repository,
               "historical_registry_observation" => historical, "registry_origin_redirects" => [observation] }

    Dir.mktmpdir do |dir|
      path = File.join(dir, "catalog.jsonl")
      File.write(path, JSON.generate(record) + "\n")
      metadata = File.join(dir, "raw", "github-registered")
      FileUtils.mkdir_p(metadata)
      File.write(File.join(metadata, "retained.json"), JSON.generate(
        "registry/example" => { "url" => redirected, "nameWithOwner" => "other/example", "description" => "Redirect target prose" }
      ))
      CatalogImport.new(registry_path: path, legacy_path: File.join(dir, "absent.csv")).call
    end

    assert_equal repository, package.reload.repository_url
    assert_nil package.description
    assert_empty package.catalog_metadata["forge"]
    assert_equal [observation], package.catalog_metadata["registry_origin_redirects"]
    assert_equal historical, package.catalog_metadata["historical_registry_observation"]
    assert package.readme.reload.is_empty?
  end

  test "catalog import supersedes publisher text with trailing whitespace" do
    package = packages(:one)
    repository = "https://github.com/owner/example"
    package.update!(repository_url: repository, description: "Exact old summary ")
    evidence = { "supersedes" => "Exact old summary", "excerpt" => "Reviewed package role" }
    record = { "uuid" => package.uuid, "name" => package.name, "registrations" => [],
               "repository" => repository, "description_evidence" => evidence }

    Dir.mktmpdir do |dir|
      path = File.join(dir, "catalog.jsonl")
      File.write(path, JSON.generate(record) + "\n")
      CatalogImport.new(registry_path: path, legacy_path: File.join(dir, "absent.csv")).call
    end

    assert_equal evidence, package.reload.catalog_metadata["description_evidence"]
    assert_equal "Reviewed package role", package.description
  end

  test "catalog import retains source tests and earlier description review states" do
    package = packages(:one)
    review = { "state" => "earlier_release_only", "selected_version" => "2.0.0" }
    tests = { "scope" => "verified_publisher_source_named_load_and_files",
              "runtimes" => { "1.13.5" => { "named_load" => "verified" } } }
    record = { "uuid" => package.uuid, "name" => package.name, "registrations" => [],
               "repository" => "https://codeberg.org/owner/example", "description_review_status" => review,
               "publisher_source_tests" => tests }

    Dir.mktmpdir do |dir|
      path = File.join(dir, "catalog.jsonl")
      File.write(path, JSON.generate(record) + "\n")
      CatalogImport.new(registry_path: path, legacy_path: File.join(dir, "absent.csv")).call
    end

    assert_equal tests, package.reload.catalog_metadata["publisher_source_tests"]
    assert_equal review, package.catalog_metadata["description_review_status"]
  end

  test "rendered imports require current undisputed source and verified bytes" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("custom_seed:current_readmes")
    task = Rake::Task["custom_seed:current_readmes"]
    package = packages(:one)
    repository = package.repository_url
    source = "#{repository}/blob/#{'a' * 40}/README.md"
    text = "Current README π"
    oid = Digest::SHA1.hexdigest("blob #{text.bytesize}\0#{text}")
    row = { repository: repository, source_url: source, revision: oid, text: text, html: "<p>#{text}</p>" }
    pin = { "readme" => { "oid" => oid, "source" => source } }
    old_data = ENV["JULIAPACKAGES_DATA"]
    Dir.mktmpdir do |dir|
      ENV["JULIAPACKAGES_DATA"] = dir
      import = lambda do |record|
        File.write(File.join(dir, "rendered-readmes.jsonl"), JSON.generate(record) + "\n")
        capture_io { task.execute }.first
      end
      before = package.search
      [{}, pin.merge("source_authority" => { "status" => "unresolved" }),
       pin.merge("readme_source_conflict" => { "status" => "different_publisher_uuid" }),
       pin.merge("label_review" => { "readme_conflict" => { "revision" => oid } })].each do |metadata|
        package.update!(catalog_metadata: metadata)
        assert_includes import.call(row), "Imported 0"
      end
      package.update!(catalog_metadata: pin)
      [row.merge(text: "other"), row.merge(source_url: source.sub("aaa", "bbb")),
       row.merge(revision: Digest::SHA1.hexdigest("blob 5\0other"), text: "other")].each do |record|
        assert_includes import.call(record), "Imported 0"
      end
      assert_equal before, package.reload.search
      package.readme.update!(revision: oid, source_url: source.sub("aaa", "bbb"))
      assert_includes import.call(row), "Imported 1"
      assert_equal source, package.reload.readme.source_url
      assert_includes package.search, text
      assert_includes import.call(row), "Imported 0"
    end
  ensure
    ENV["JULIAPACKAGES_DATA"] = old_data
  end

  test "ordinary README rebuild restores checked lexical text once and honors conflicts and empty blobs" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("custom_seed:catalog_readmes")
    task = Rake::Task["custom_seed:catalog_readmes"]
    package = packages(:one)
    source = "https://github.com/display/example/blob/#{'a' * 40}/readme.md"
    old_data = ENV["JULIAPACKAGES_DATA"]

    Dir.mktmpdir do |dir|
      ENV["JULIAPACKAGES_DATA"] = dir
      blobs = File.join(dir, "raw", "github-readmes")
      FileUtils.mkdir_p(blobs)
      run = -> { task.reenable; capture_io { task.invoke }.first }
      select = ->(text, conflict: false) do
        oid = Digest::SHA1.hexdigest("blob #{text.bytesize}\0#{text}")
        File.write(File.join(blobs, "a-invalid.json"), JSON.generate("status" => "observed", "oid" => oid, "text" => "wrong bytes"))
        File.write(File.join(blobs, "b-valid.json"), JSON.generate("status" => "observed", "oid" => oid, "text" => text))
        metadata = { "readme" => { "oid" => oid, "source" => source, "revision" => "a" * 40 } }
        metadata["label_review"] = { "readme_conflict" => { "revision" => oid } } if conflict
        package.update!(catalog_metadata: metadata)
        oid
      end

      text = "Electrostatic spectral marker"
      oid = select.call(text)
      direct = File.join(blobs, "#{Digest::SHA256.hexdigest("display/example@#{'a' * 40}")}.json")
      File.rename(File.join(blobs, "b-valid.json"), direct)
      package.readme.update!(revision: oid, source_url: source, is_empty: false)
      base = [package.name, package.description].compact.join(" ")
      package.update!(search: base)
      assert_includes run.call, "reindexed 1"
      assert_equal "#{base} #{text}", package.reload.search
      matches = PackageSearch.call(Package.all, "electrostatic", shallow: false, sorted: false)
      assert_includes matches.pluck(:id), package.id
      assert_includes run.call, "reindexed 0"

      markup = "<table><tr><td>Observed</td></tr></table>\n\n```html\n<table>Example</table>\n```\n\n&lt;table&gt;Literal&lt;/table&gt;"
      markup_oid = select.call(markup)
      File.write(direct, "{invalid JSON")
      package.readme.update!(revision: markup_oid, source_url: source, html: "<pre>&lt;table&gt;cached</pre>")
      original_search = "#{base} #{markup}"
      package.update!(search: original_search)
      assert_includes run.call, "reindexed 1"
      html = Nokogiri::HTML.fragment(package.readme.reload.html)
      assert_equal ["Observed"], html.css("table").map(&:text)
      assert_includes html.text, "<table>Example</table>"
      assert_includes html.text, "<table>Literal</table>"
      assert_equal original_search, package.reload.search
      sanitized = Nokogiri::HTML.fragment(ApplicationController.helpers.package_readme(package))
      assert_equal ["Observed"], sanitized.css("table").map(&:text)
      assert_includes sanitized.text, "<table>Literal</table>"

      select.call(text, conflict: true)
      run.call
      assert_equal base, package.reload.search
      assert_equal oid, package.readme.revision

      empty_oid = select.call(" \n")
      assert_includes run.call, "reindexed 1"
      assert_equal base, package.reload.search
      assert_equal empty_oid, package.readme.revision
      assert package.readme.is_empty?
      assert_includes run.call, "reindexed 0"

      pending = "Pending fallback text"
      pending_oid = select.call(pending)
      legacy = File.join(blobs, "b-valid.json")
      File.write(legacy, JSON.generate("status" => "observed", "oid" => pending_oid, "text" => "x" * pending.bytesize))
      assert_includes run.call, "reindexed 0"
      assert_includes run.call, "reindexed 0"
      File.write(legacy, JSON.generate("status" => "observed", "oid" => pending_oid, "text" => pending))
      assert_includes run.call, "reindexed 1"
      assert_equal "#{base} #{pending}", package.reload.search
    end
  ensure
    ENV["JULIAPACKAGES_DATA"] = old_data
  end
end
