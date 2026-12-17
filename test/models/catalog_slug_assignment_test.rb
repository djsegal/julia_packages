require "test_helper"
require "tmpdir"

class CatalogSlugAssignmentTest < ActiveSupport::TestCase
  test "refresh ranks new and changed records alongside existing namesakes" do
    first = "11111111-0000-4000-8000-000000000001"
    second = "22222222-0000-4000-8000-000000000001"
    Dir.mktmpdir do |directory|
      catalog = File.join(directory, "catalog.jsonl")
      importer = -> { CatalogImport.new(registry_path: catalog, legacy_path: File.join(directory, "absent.csv")).call }

      File.write(catalog, record(first, 1).to_json + "\n")
      importer.call
      assert_equal first, Package.find_permalink("dominoes").uuid

      File.write(catalog, record(second, 2).to_json + "\n")
      importer.call
      assert_equal second, Package.find_permalink("dominoes").uuid
      assert_equal first, Package.find_permalink("dominoes-11111111").uuid
      assert_empty Package.slug_history

      File.write(catalog, record(first, 3).to_json + "\n")
      importer.call
      assert_equal first, Package.find_permalink("dominoes").uuid
      assert_equal second, Package.find_permalink("dominoes-22222222").uuid
      assert_equal first, Package.find_permalink("dominoes-11111111").uuid
      assert_no_difference "Package.slug_history.count" do
        importer.call
        assert_empty Package.reassign_slugs(dry_run: true).moves
      end
    end
  end

  test "a retired URL stays reserved on fresh import and repairs a misplaced namesake" do
    uuid = "05e73fc9-5677-47be-adfa-3166f7236474"
    Dir.mktmpdir do |directory|
      catalog = File.join(directory, "catalog.jsonl")
      File.write(catalog, record(uuid, 1).merge(name: "Bootcamp").to_json + "\n")
      CatalogImport.new(registry_path: catalog, legacy_path: File.join(directory, "absent.csv")).call
      active = Package.find_by!(uuid: uuid)
      assert_equal "bootcamp-05e73fc9", active.slug
      active.update_column(:slug, "bootcamp")
      Package.reassign_slugs
      assert_equal "bootcamp-05e73fc9", active.reload.slug
      assert_nil Package.permalink_record("bootcamp")
      assert_empty Package.reassign_slugs(dry_run: true).moves
      refute Package.reserved_package_slug?("bootcamp", Package::RETIRED_SLUGS.fetch("bootcamp"))
    end
  end

  test "the retired OddFrames test path cannot move to another Test package" do
    retired = "18a1604b-bf8b-4013-a677-65860b13cafc"
    active = "58cf205f-539a-4e9d-856d-221131505388"
    assert_equal retired, Package::RETIRED_SLUGS.fetch("test")
    refute Package.reserved_package_slug?("test", retired)
    Dir.mktmpdir do |directory|
      catalog = File.join(directory, "catalog.jsonl")
      File.write(catalog, record(active, 1).merge(name: "Test").to_json + "\n")
      CatalogImport.new(registry_path: catalog, legacy_path: File.join(directory, "absent.csv")).call
      assert_equal "test-58cf205f", Package.find_by!(uuid: active).slug
      assert_nil Package.permalink_record("test")
    end
  end

  private

  def record(uuid, stars)
    { uuid: uuid, name: "Dominoes", registrations: [], repository: "https://github.com/#{uuid}/Dominoes.jl",
      forge: { stargazerCount: stars } }
  end
end
