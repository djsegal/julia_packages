require "test_helper"
require "rake"
require "tmpdir"

class EvidencePassagesTest < ActiveSupport::TestCase
  test "excludes evidence for the contradictory registry coordinate and retains its stored passage" do
    package = packages(:one)
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    package.update!(catalog_metadata: {
      "latest_version" => "2.0", "registrations" => [{
        "registry" => { "uuid" => registry },
        "versions" => { "1.0" => { "git-tree-sha1" => tree }, "2.0" => { "git-tree-sha1" => tree } }
      }],
      "readme_source_conflict" => { "release_project_conflict" => { "registry" => registry, "release" => "2.0", "tree" => tree } }
    })
    base = { package_uuid: package.uuid, tree: tree, kind: "paragraph", excerpt: "An exact archive excerpt" }
    EvidencePassage.create!(**base, id: "foreign-release", locator: { "registry" => registry, "version" => "2.0" })
    EvidencePassage.create!(**base, id: "historical-release", locator: { "registry" => registry, "version" => "1.0" })
    owners = Package.where(id: package.id)
    assert EvidencePassage.exists?("foreign-release")
    assert_empty EvidencePassage.release_scope(owners, nil)
    assert_equal ["historical-release"], EvidencePassage.release_scope(owners, "1.0").pluck(:id)
    assert_equal ["historical-release"], EvidencePassage.attributable.where(package_uuid: package.uuid).pluck(:id)
    metadata = package.catalog_metadata.except("readme_source_conflict")
    metadata["release_identity_conflicts"] = [{ "registry" => registry, "version" => "2.0", "tree" => tree }]
    package.update!(catalog_metadata: metadata)
    assert_empty EvidencePassage.release_scope(owners, nil)
    assert_equal ["historical-release"], EvidencePassage.attributable.where(package_uuid: package.uuid).pluck(:id)
    assert EvidencePassage.exists?("foreign-release")
  end

  test "rejects a bad late shard or duplicate and replays valid historical membership atomically" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("catalog:passages")
    task = Rake::Task["catalog:passages"]
    uuid = packages(:one).uuid
    registry = "23338594-aafe-5451-b93e-139f81909106"
    tree = "a" * 40
    packages(:one).update!(catalog_metadata: {
      "latest_version" => "2.0", "registrations" => [{
        "registry" => { "uuid" => registry },
        "versions" => { "1.0" => { "git-tree-sha1" => tree },
                        "0.9" => { "git-tree-sha1" => tree, "yanked" => true } }
      }]
    })
    excerpt = "An exact historical release excerpt"
    row = { uuid: uuid, name: "Example", registry: registry, tree: tree, blob: "b" * 40, version: "1.0",
            path: "README.md", kind: "paragraph", first_line: 1, last_line: 1, excerpt: excerpt,
            sha256: Digest::SHA256.hexdigest(excerpt) }
    original = ENV["JULIAPACKAGES_PASSAGE_MANIFEST"]
    Dir.mktmpdir do |dir|
      first, late, manifest = %w[first late manifest].map { |file| File.join(dir, file) }
      File.write(first, row.to_json + "\n")
      ENV["JULIAPACKAGES_PASSAGE_MANIFEST"] = manifest
      write_manifest = lambda do
        File.write(manifest, [first, late].map { |path| "#{Digest::SHA256.file(path).hexdigest}  #{path}\n" }.join)
      end
      File.write(late, "{bad\n")
      write_manifest.call
      assert_no_difference "EvidencePassage.count" do
        assert_raises(ArgumentError) { task.reenable; task.invoke }
      end
      File.write(late, row.to_json + "\n")
      write_manifest.call
      assert_no_difference "EvidencePassage.count" do
        assert_raises(ActiveRecord::RecordNotUnique) { task.reenable; task.invoke }
      end
      File.write(late, row.merge(version: "0.9", first_line: 2, last_line: 2).to_json + "\n")
      assert_no_difference "EvidencePassage.count" do
        assert_raises(ArgumentError) { task.reenable; task.invoke }
      end
      write_manifest.call
      assert_difference "EvidencePassage.count", 1 do
        task.reenable
        task.invoke
      end
      assert_equal "1.0", EvidencePassage.find_by!(package_uuid: uuid).locator.fetch("version")
      assert_no_difference "EvidencePassage.count" do
        task.reenable
        task.invoke
      end
      first_id = EvidencePassage.find_by!(package_uuid: uuid).id
      package = packages(:one)
      metadata = package.catalog_metadata
      metadata.fetch("registrations").first.fetch("versions")["2.0"] = { "git-tree-sha1" => tree }
      package.update!(catalog_metadata: metadata)
      File.write(late, row.merge(version: "2.0").to_json + "\n")
      write_manifest.call
      assert_difference "EvidencePassage.count", 1 do
        task.reenable
        task.invoke
      end
      assert_equal "1.0", EvidencePassage.find(first_id).locator.fetch("version")
      assert_equal ["1.0", "2.0"], EvidencePassage.where(package_uuid: uuid).map { |passage| passage.locator.fetch("version") }.sort
      assert_no_difference "EvidencePassage.count" do
        task.reenable
        task.invoke
      end
    ensure
      ENV["JULIAPACKAGES_PASSAGE_MANIFEST"] = original
    end
  end
end
