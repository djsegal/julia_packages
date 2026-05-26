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
    package.readme.update!(revision: evidence["oid"], source_url: source)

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

  test "ordinary README rebuild restores checked lexical text once and honors conflicts and empty blobs" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("custom_seed:catalog_readmes")
    task = Rake::Task["custom_seed:catalog_readmes"]
    package = packages(:one)
    source = "https://github.com/display/example/blob/#{'a' * 40}/README.md"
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
        metadata = { "readme" => { "oid" => oid, "source" => source } }
        metadata["label_review"] = { "readme_conflict" => { "revision" => oid } } if conflict
        package.update!(catalog_metadata: metadata)
        oid
      end

      text = "Electrostatic spectral marker"
      oid = select.call(text)
      package.readme.update!(revision: oid, source_url: source, is_empty: false)
      base = [package.name, package.description].compact.join(" ")
      package.update!(search: base)
      assert_includes run.call, "reindexed 1"
      assert_equal "#{base} #{text}", package.reload.search
      matches = PackageSearch.call(Package.all, "electrostatic", shallow: false, sorted: false)
      assert_includes matches.pluck(:id), package.id
      assert_includes run.call, "reindexed 0"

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
    end
  ensure
    ENV["JULIAPACKAGES_DATA"] = old_data
  end
end
