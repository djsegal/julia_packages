require "test_helper"
require "tmpdir"
require "zlib"

class VerifiedCatalogDeltaTest < ActiveSupport::TestCase
  test "bootstraps an unmarked database then imports a receipt-only change" do
    package, unaffected = packages(:one, :two)
    base, target = "a" * 64, "b" * 64
    record = package_record(package, "Pinned purpose")
    other = package_record(unaffected, "Unchanged purpose")
    changed = record.merge("build" => {"version" => "0.5.5", "install" => true})

    Dir.mktmpdir do |directory|
      catalog = File.join(directory, "catalog.jsonl")
      options = {registry_path: catalog, legacy_path: File.join(directory, "absent-legacy.csv")}
      File.write(catalog, [record, other].map(&:to_json).join("\n") + "\n")
      CatalogImport.new(**options, snapshot: base, delta_base: "0" * 64,
                        delta_path: File.join(directory, "absent-delta"), delta_sha256: "0" * 64).call
      assert_equal "Unchanged purpose", unaffected.reload.description
      untouched = unaffected.attributes

      delta = write_delta(directory, [{"op" => "changed", "uuid" => package.uuid, "package" => changed}])
      options[:registry_path] = File.join(directory, "absent-catalog")
      CatalogImport.new(**options, snapshot: target, delta_base: base, delta_path: delta,
                        delta_sha256: Digest::SHA256.file(delta).hexdigest).call

      assert_equal "Pinned purpose", package.reload.description
      assert_equal changed["build"], package.catalog_metadata["build"]
      assert_equal untouched, unaffected.reload.attributes
      assert_equal target, Package.connection_pool.internal_metadata[CatalogImport::SNAPSHOT_KEY]
    end
  end

  test "imports checksummed delta records without decoding the full catalog" do
    package = packages(:one)
    record = package_record(package, "Reviewed exact delta purpose")

    Dir.mktmpdir do |directory|
      rows = [{"op" => "changed", "uuid" => package.uuid, "package" => record},
              {"op" => "deleted", "uuid" => "f0000000-0000-0000-0000-000000000001"}]
      delta = write_delta(directory, rows)
      checksum = Digest::SHA256.file(delta).hexdigest
      CatalogImport.new(registry_path: File.join(directory, "absent-catalog.jsonl"),
                        legacy_path: File.join(directory, "absent-legacy.csv"),
                        delta_path: delta, delta_sha256: checksum).call
    end

    assert_equal "Reviewed exact delta purpose", package.reload.description
  end

  test "verified batches retain order, preload labels and preserve the matching UUID" do
    existing = packages(:one)
    record = package_record(existing, "Existing package").merge("uuid" => existing.uuid.upcase)
    additions = Array.new(CatalogImport::IMPORT_BATCH_SIZE) do |index|
      uuid = "f0000000-0000-0000-0000-%012d" % index
      { "op" => "added", "uuid" => uuid, "package" => { "uuid" => uuid } }
    end
    rows = additions + [{ "op" => "changed", "uuid" => record["uuid"], "package" => record }]
    Dir.mktmpdir do |directory|
      delta = write_delta(directory, rows)
      importer = CatalogImport.new(registry_path: File.join(directory, "absent"), legacy_path: File.join(directory, "no.csv"),
                                   delta_path: delta, delta_sha256: Digest::SHA256.file(delta).hexdigest)
      pairs = importer.enum_for(:each_catalog_record, true).to_a
      assert_equal rows.pluck("package"), pairs.map(&:first)
      assert pairs.take(additions.length).all? { |_, package| package.nil? }
      loaded = pairs.last.last
      assert_equal existing.id, loaded.id
      assert loaded.association(:labels).loaded?
      assert_equal existing.labels.ids.sort, loaded.labels.map(&:id).sort
    end
  end

  test "review metadata and labels survive a verified update and stale evidence is removed" do
    package = packages(:one)
    record = package_record(package, "Existing package")
    claim = { "category" => "Mathematics", "subcategory" => "Optimization" }
    review = { "state" => "insufficient_evidence" }
    Dir.mktmpdir do |directory|
      [record.merge("labels" => [claim]), record.merge("review" => review), record].each do |row|
        delta = write_delta(directory, [{ "op" => "changed", "uuid" => package.uuid, "package" => row }])
        CatalogImport.new(registry_path: File.join(directory, "absent"), legacy_path: File.join(directory, "no.csv"),
                          delta_path: delta, delta_sha256: Digest::SHA256.file(delta).hexdigest).call
        assert_equal row.slice("review").transform_keys { "label_review" }, package.reload.catalog_metadata.slice("label_review")
        assert_equal row.fetch("labels", []), package.labels.where.not(catalog_evidence: nil).pluck(:catalog_evidence).flatten.uniq
      end
    end
  end

  test "full imports consume prefetched rows once and reload repeated identities" do
    package = packages(:one)
    first = package_record(package, "First")
    last = package_record(package, "Last")
    Dir.mktmpdir do |directory|
      catalog = File.join(directory, "catalog.jsonl")
      File.write(catalog, [first, last].map(&:to_json).join("\n") + "\n")
      importer = CatalogImport.new(registry_path: catalog, legacy_path: File.join(directory, "no.csv"))
      pairs = importer.enum_for(:each_catalog_record, false).to_a
      assert_equal package.id, pairs.first.last.id
      assert_nil pairs.last.last
      importer.call
      assert_equal "Last", package.reload.description
    end
  end

  test "keeps the existing changed UUID fallback for callers without a checksum" do
    package = packages(:one)
    record = package_record(package, "Full reader source")

    Dir.mktmpdir do |directory|
      catalog = File.join(directory, "catalog.jsonl")
      File.write(catalog, JSON.generate(record) + "\n")
      delta = write_delta(directory, [{"op" => "changed", "uuid" => package.uuid}])
      CatalogImport.new(registry_path: catalog, legacy_path: File.join(directory, "absent-legacy.csv"),
                        delta_path: delta).call
    end

    assert_equal "Full reader source", package.reload.description
  end

  test "rejects a modified file before publishing and rolls back a malformed later record" do
    package = packages(:one)
    original = package.description
    row = {"op" => "changed", "uuid" => package.uuid, "package" => package_record(package, "Would replace purpose")}

    Dir.mktmpdir do |directory|
      invalid = {"op" => "added", "uuid" => "f0000000-0000-0000-0000-000000000002", "package" => row["package"]}
      delta = write_delta(directory, [row, invalid])
      verified = Digest::SHA256.file(delta).hexdigest
      import = ->(checksum) do
        ActiveRecord::Base.transaction(requires_new: true) do
          CatalogImport.new(registry_path: File.join(directory, "absent-catalog.jsonl"),
                            legacy_path: File.join(directory, "absent-legacy.csv"),
                            delta_path: delta, delta_sha256: checksum).call
        end
      end
      assert_equal "Catalog delta checksum mismatch", assert_raises(ArgumentError) { import.call("0" * 64) }.message
      assert_equal original, package.reload.description
      assert_equal "Invalid catalog delta record", assert_raises(ArgumentError) { import.call(verified) }.message
    end

    assert_equal original, package.reload.description
  end

  test "rejects malformed or repeated identities before advancing the snapshot" do
    package = packages(:one)
    original = package.description
    base, target = "a" * 64, "b" * 64
    marker = Package.connection_pool.internal_metadata
    marker[CatalogImport::SNAPSHOT_KEY] = base
    record = package_record(package, "Uncommitted change")
    row = { "op" => "changed", "uuid" => package.uuid, "package" => record }
    invalid = row.merge("uuid" => "bad", "package" => record.merge("uuid" => "bad"))
    deletion = { "op" => "deleted", "uuid" => package.uuid.upcase }

    Dir.mktmpdir do |directory|
      [row, deletion, invalid, []].each do |second|
        delta = write_delta(directory, [row, second])
        error = assert_raises(ArgumentError) do
          Package.transaction(requires_new: true) do
            CatalogImport.new(registry_path: File.join(directory, "absent"), legacy_path: File.join(directory, "no.csv"),
                              snapshot: target, delta_base: base, delta_path: delta,
                              delta_sha256: Digest::SHA256.file(delta).hexdigest).call
          end
        end
        assert_equal "Invalid catalog delta record", error.message
        assert_equal original, package.reload.description
        assert_equal base, marker[CatalogImport::SNAPSHOT_KEY]
      end
    end
  end

  test "a reviewed deletion must leave the active projection before the snapshot advances" do
    prior_path = ENV.delete("JULIAPACKAGES_FIXTURE_TOMBSTONES")
    package = packages(:one)
    base, target = "a" * 64, "b" * 64
    marker = Package.connection_pool.internal_metadata
    marker[CatalogImport::SNAPSHOT_KEY] = base
    Dir.mktmpdir do |directory|
      row = { "op" => "deleted", "uuid" => package.uuid, "reason" => "reviewed_fixture_exclusion" }
      delta = write_delta(directory, [row])
      options = { registry_path: File.join(directory, "absent"), legacy_path: File.join(directory, "no.csv"),
                  snapshot: target, delta_base: base, delta_path: delta, delta_sha256: Digest::SHA256.file(delta).hexdigest }
      assert_raises(ArgumentError) { CatalogImport.new(**options).call }
      assert_equal base, marker[CatalogImport::SNAPSHOT_KEY]
      assert Package.exists?(uuid: package.uuid)
      path = File.join(directory, "review.json")
      ENV["JULIAPACKAGES_FIXTURE_TOMBSTONES"] = path
      [[], [{}], [{ uuid: packages(:two).uuid, disposition: "package_local_test_fixture" }]].each do |invalid|
        File.write(path, { package.uuid => invalid }.to_json)
        assert_raises(ArgumentError) { CatalogImport.new(**options).call }
        assert_equal base, marker[CatalogImport::SNAPSHOT_KEY]
        assert Package.exists?(uuid: package.uuid)
      end
      File.write(path, { package.uuid => [{ registry: { uuid: "test" }, disposition: "package_local_test_fixture" }] }.to_json)
      catalog = File.join(directory, "active.jsonl")
      File.write(catalog, package_record(package, "Still active").to_json + "\n")
      assert_raises(ArgumentError) do
        CatalogImport.new(registry_path: catalog, legacy_path: options[:legacy_path], snapshot: target).call
      end
      assert_equal base, marker[CatalogImport::SNAPSHOT_KEY]
      assert Package.exists?(uuid: package.uuid)

      CatalogImport.new(**options).call
      assert_equal target, marker[CatalogImport::SNAPSHOT_KEY]
      assert_not Package.exists?(uuid: package.uuid)
      assert_equal "historical_fixture", Package.unscoped.find(package.id).excluded_project_status
    end
  ensure
    ENV["JULIAPACKAGES_FIXTURE_TOMBSTONES"] = prior_path
  end

  private

  def package_record(package, description)
    {"uuid" => package.uuid, "name" => package.name, "registrations" => [],
     "repository" => "https://github.com/owner/example", "forge" => {"description" => description}}
  end

  def write_delta(directory, rows)
    path = File.join(directory, "delta.jsonl.gz")
    Zlib::GzipWriter.open(path) { |stream| rows.each { |row| stream.puts(JSON.generate(row)) } }
    path
  end
end
