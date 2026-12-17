require "test_helper"
require "rake"
require "tempfile"

class PassageLineCorrectionsTest < ActionDispatch::IntegrationTest
  setup do
    @file = JSON.parse(Rails.root.join("config/passage_lines.jsonl").each_line.first)
    @kind, first, last, sha, @start, @finish = @file.fetch("lines").first
    excerpt = "function beamforming(csm::A,v::B) where {T1<:AbstractFloat,T2<:AbstractFloat, N,  A<:AbstractArray{Complex{T1},N},B<:AbstractArray{Complex{T2},N}}"
    assert_equal sha, Digest::SHA256.hexdigest(excerpt)
    @old = @file.slice("uuid", "registry", "tree", "blob", "name", "path", "version").merge(
      "first_line" => first, "last_line" => last, "kind" => @kind, "symbol" => "beamforming",
      "sha256" => sha, "excerpt" => excerpt, "source" => @file.fetch("archive_source"), "source_scope" => "exact_local_archive")
    @legacy = Digest::SHA256.hexdigest(@old.values_at(*EvidencePassage::COORDINATE_FIELDS).to_json)
    @canonical = PassageLineCorrections::ALIASES.fetch(@legacy)
    packages(:one).update!(uuid: @old["uuid"], catalog_metadata: {
      "latest_version" => @old["version"], "registrations" => [{
        "registry" => { "uuid" => @old["registry"] },
        "versions" => { @old["version"] => { "git-tree-sha1" => @old["tree"] } }
      }]
    })
    Rails.application.load_tasks unless Rake::Task.task_defined?("catalog:passages")
  end

  test "old and corrected evidence URLs resolve to the same pinned source after replay" do
    existing = legacy_passage
    get "/evidence/#{@legacy}.json"
    assert_response :success
    assert_equal existing.locator["first_line"], response.parsed_body.fetch("first_line")
    assert_no_difference "EvidencePassage.count" do
      import(@old)
      import(@old.merge("first_line" => @start, "last_line" => @finish))
      import(@old)
    end
    assert_not EvidencePassage.exists?(@legacy)
    [@legacy, @canonical].each do |id|
      get "/evidence/#{id}.json"
      assert_response :success
      assert_equal "/evidence/#{@canonical}", response.parsed_body.fetch("url")
      assert_equal "#{@file['source']}#L#{@start}-L#{@finish}", response.parsed_body.fetch("source")
    end
  end

  test "conflicting original evidence prevents replacement" do
    existing = legacy_passage
    existing.update!(excerpt: "different evidence")
    assert_raises(RuntimeError) { import(@old) }
    assert_equal "different evidence", existing.reload.excerpt
    assert_not EvidencePassage.exists?(@canonical)
  end

  test "incoming evidence must agree with the reviewed source and excerpt" do
    assert_no_difference "EvidencePassage.count" do
      assert_raises(ArgumentError) { import(@old.merge("commit" => "0" * 40)) }
      assert_raises(ArgumentError) { import(@old.merge("excerpt" => "changed", "sha256" => Digest::SHA256.hexdigest("changed"))) }
    end
  end

  test "mirror replay is restricted to the exact reviewed publisher file" do
    row = mirror_row
    refute_equal @file.fetch("archive_source"), row.fetch("archive_source")
    url = row.fetch("archive_source")
    altered = [url.sub("1oly", "other"), url.sub("AeroAcoustics", "Other"), url.downcase,
               url.sub("https:", "http:"), url.delete_suffix(".git"), "#{url}/", "#{url}/more"]
    bad = altered.map { |source| { "archive_source" => source } }
    bad += [{ "commit" => nil }, { "source" => nil }, { "source_scope" => "exact_local_archive" },
            @old.slice("first_line", "last_line")]
    assert_no_difference "EvidencePassage.count" do
      bad.each do |change|
        error = assert_raises(ArgumentError) { import(row.merge(change)) }
        assert_match(/Conflicting passage source/, error.message)
      end
      error = assert_raises(ArgumentError) do
        import(row.merge("excerpt" => "changed", "sha256" => Digest::SHA256.hexdigest("changed")))
      end
      assert_match(/Conflicting passage excerpt/, error.message)
    end
    assert_difference "EvidencePassage.count", 1 do
      import(row)
      import(row)
      import(@old)
    end
    saved = EvidencePassage.find(@canonical)
    assert_equal @file.fetch("archive_source"), saved.locator.fetch("archive_source")
    assert_equal row.fetch("source"), saved.locator.fetch("source")
  end

  test "mirror upgrades a legacy passage and keeps its alias" do
    legacy_passage
    assert_no_difference "EvidencePassage.count" do
      import(mirror_row)
      import(@old)
      import(mirror_row)
    end
    assert_not EvidencePassage.exists?(@legacy)
    get "/evidence/#{@legacy}.json"
    assert_response :success
    assert_equal "/evidence/#{@canonical}", response.parsed_body.fetch("url")
    assert_equal mirror_row.fetch("source"), response.parsed_body.fetch("source")
  end

  test "an original mirror must match the reviewed repository, scope and unpinned state" do
    old = legacy_passage
    mirror = mirror_row
    local = old.locator.merge("source" => mirror.fetch("archive_source"))
    [{ "source" => "https://github.com/other/AeroAcoustics.jl.git" }, { "commit" => @file.fetch("commit") },
     { "source_scope" => nil }, { "archive_source" => @file.fetch("archive_source") },
     { "sha256" => "0" * 64 }].each do |change|
      old.update!(locator: local.merge(change))
      error = assert_raises(RuntimeError) { import(mirror) }
      assert_match(/Conflicting original passage/, error.message)
      assert_not EvidencePassage.exists?(@canonical)
    end
    old.update!(locator: local)
    assert_no_difference "EvidencePassage.count" do
      import(mirror)
      import(mirror)
    end
    assert_not EvidencePassage.exists?(@legacy)
    assert_equal @file.fetch("archive_source"), EvidencePassage.find(@canonical).locator.fetch("archive_source")
  end

  test "a dump of an original mirror can seed or replay the reviewed correction" do
    original = @old.merge("source" => mirror_row.fetch("archive_source"))
    assert_no_difference "EvidencePassage.count" do
      [original.merge("commit" => @file.fetch("commit")), original.merge("source_scope" => nil),
       original.merge("source" => "https://github.com/other/AeroAcoustics.jl.git"),
       @old.merge("archive_source" => "https://github.com/other/AeroAcoustics.jl.git")].each do |bad|
        assert_raises(ArgumentError) { import(bad) }
      end
    end
    assert_difference "EvidencePassage.count", 1 do
      import(original)
      import(mirror_row)
      import(original)
    end
    assert_equal mirror_row.fetch("source"), EvidencePassage.find(@canonical).locator.fetch("source")
  end

  test "a dump of an original mirror can upgrade the same stored mirror" do
    old = legacy_passage
    original = @old.merge("source" => mirror_row.fetch("archive_source"))
    old.update!(locator: old.locator.merge("source" => original.fetch("source")))
    assert_no_difference "EvidencePassage.count" do
      import(original)
      import(original)
    end
    assert_not EvidencePassage.exists?(@legacy)
    assert_equal mirror_row.fetch("source"), EvidencePassage.find(@canonical).locator.fetch("source")
  end

  test "a mirror of the corrected paragraph retains the reviewed replacement" do
    kind, _, _, _, start, finish, replacement = @file.fetch("lines").find { |entry| entry[6] }
    sha = Digest::SHA256.hexdigest(replacement)
    row = mirror_row(start, finish).merge("kind" => kind, "symbol" => nil, "excerpt" => replacement, "sha256" => sha)
    assert_difference "EvidencePassage.count", 1 do
      import(row)
      import(row)
    end
    saved = EvidencePassage.find_by!(package_uuid: row.fetch("uuid"), excerpt: replacement)
    assert_equal sha, saved.locator.fetch("sha256")
    assert_equal @file.fetch("archive_source"), saved.locator.fetch("archive_source")
  end

  test "non-GitHub reviewed sources cannot opt into the GitHub mirror rule" do
    rule = PassageLineCorrections::FILES.fetch(@file.fetch("blob")).values.find { |r| r.id == @canonical }
    other = rule.locator.merge("source" => rule.locator.fetch("source").sub("github.com", "gitlab.com"))
    refute rule.with(locator: other).accepts_source?(other.merge("archive_source" => "https://gitlab.com/1oly/AeroAcoustics.jl.git"), @canonical)
  end

  private

  def mirror_row(start = @start, finish = @finish)
    @old.merge("first_line" => start, "last_line" => finish, "commit" => @file.fetch("commit"),
      "source_scope" => "exact_release_locator", "source" => "#{@file.fetch('source')}#L#{start}-L#{finish}",
      "archive_source" => "https://github.com/1oly/AeroAcoustics.jl.git", "subdir" => nil)
  end

  def legacy_passage
    EvidencePassage.create!(id: @legacy, package_uuid: @old["uuid"], tree: @old["tree"], symbol: @old["symbol"],
      kind: @kind, excerpt: @old["excerpt"], locator: @old.except("uuid", "tree", "kind", "symbol", "excerpt"))
  end

  def import(row)
    saved = ENV["JULIAPACKAGES_PASSAGES"]
    Tempfile.create("passages") do |file|
      file.puts row.to_json
      file.flush
      ENV["JULIAPACKAGES_PASSAGES"] = file.path
      capture_io { Rake::Task["catalog:passages"].execute }
    end
  ensure
    ENV["JULIAPACKAGES_PASSAGES"] = saved
  end
end
