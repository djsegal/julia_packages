require "test_helper"
require Rails.root.join("lib/browser_rows")

class BrowserRowsTest < ActiveSupport::TestCase
  ID = "33000000-0000-0000-0000-000000000001"
  OTHER = "33000000-0000-0000-0000-000000000002"

  def with_store(id = ID)
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir).realpath
      card = {"name" => "Example", "id" => id}
      root.join("private").mkdir
      file = root.join("private/33.json.gz")
      file.binwrite(Zlib.gzip(JSON.generate(ID => card)))
      index = {"snapshot" => "base", "files" => {"33" => Digest::SHA256.file(file).hexdigest}}
      root.join("private/cards.json").write(JSON.generate(index))
      yield root, file, card
    end
  end

  test "a card must match the imported snapshot and full UUID" do
    with_store do |root, _, card|
      rows = BrowserRows.new(root)
      assert_nil rows.fetch("updated", ID)
      assert_nil rows.fetch("base", OTHER)
      assert_nil rows.fetch("base", "../")
      assert_equal card, rows.fetch("base", ID)
    end
    with_store(OTHER) { |root, _, _| assert_nil BrowserRows.new(root).fetch("base", ID) }
  end

  test "a missing or damaged private index leaves the conventional results available" do
    with_store do |root, file, _|
      file.binwrite("corrupt")
      assert_nil BrowserRows.new(root).fetch("base", ID)
      file.unlink
      assert_nil BrowserRows.new(root).fetch("base", ID)
      root.join("private/cards.json").unlink
      assert_nil BrowserRows.new(root).fetch("base", ID)
    end
  end
end
