require "test_helper"
require "tmpdir"
require "zlib"

class VerifiedCatalogDeltaTest < ActiveSupport::TestCase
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
