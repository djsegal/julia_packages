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

  private

  def record(uuid, stars)
    { uuid: uuid, name: "Dominoes", registrations: [], repository: "https://github.com/#{uuid}/Dominoes.jl",
      forge: { stargazerCount: stars } }
  end
end
