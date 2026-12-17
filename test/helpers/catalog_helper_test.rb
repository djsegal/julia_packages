require "test_helper"

class CatalogHelperTest < ActionView::TestCase
  test "additional topic links require the pinned file, claim and package location" do
    CatalogHelper::PINNED_TOPIC_READMES.each do |uuid, proof|
      readme = { "status" => "observed", "source" => proof["source"], "revision" => proof["commit"], "oid" => proof["blob"] }
      metadata = { "subdir" => proof["subdir"], "readme" => readme }
      package = Package.new(uuid: uuid, name: proof["name"], repository_url: proof["repository"], catalog_metadata: metadata)
      proof.fetch("citations").each do |category, subcategory, line|
        claim = { "method" => "astra_evidence_review", "category" => category, "subcategory" => subcategory,
                  "revision" => proof["blob"], "source" => "#{proof['source']}#L#{line}" }
        assert_equal claim.merge("line" => line), topic_source(package, claim)
        assert_nil topic_source(package, claim.merge("evidence" => { "lines" => [999] }))
        assert_nil topic_source(package, claim.merge("source" => "#{proof['source']}#L999999"))
        assert_nil topic_source(package, claim.merge("subcategory" => "other"))
        assert_nil topic_source(package, claim.merge("revision" => "0" * 40))
        package.catalog_metadata = metadata.merge("subdir" => "../other")
        assert_nil topic_source(package, claim)
        package.catalog_metadata = metadata.merge("readme" => readme.merge("revision" => "0" * 40))
        assert_nil topic_source(package, claim)
        package.catalog_metadata = metadata
      end
    end
  end

  test "citation links require the same publisher, release and pinned file" do
    package = Package.new(uuid: "02685ad9-2d12-40c3-9f73-c6aeda6a7ff5")
    repository = "https://github.com/example/Package.jl"
    tree = "a" * 40
    commit = "b" * 40
    fallback = "#{repository}/tree/#{commit}"
    file = "#{repository}/blob/#{commit}/CITATION.cff"
    registration = { "registry" => { "uuid" => "general" }, "repository" => "#{repository}.git",
                     "versions" => { "1.0.0" => { "git-tree-sha1" => tree } } }
    package.catalog_metadata = { "registrations" => [registration] }
    citation = { "uuid" => package.uuid, "registry" => "general", "version" => "1.0.0", "tree" => tree,
                 "source" => fallback, "original_file_source" => file, "original_commit" => commit, "path" => "CITATION.cff" }
    assert_equal file, citation_file_url(package, citation)
    { "original_file_source" => file.sub("example", "unrelated"), "tree" => "c" * 40,
      "uuid" => "other", "registry" => "other", "original_commit" => nil, "version" => "2.0.0",
      "path" => "../CITATION.cff" }.each do |key, value|
      assert_equal fallback, citation_file_url(package, citation.merge(key => value))
    end
    assert_equal fallback, citation_file_url(package, citation.slice("source"))
  end

  test "repository citations need matching release and bare Git evidence" do
    package = Package.new(uuid: "02685ad9-2d12-40c3-9f73-c6aeda6a7ff5", name: "Example")
    repo = "https://github.com/example/Example.jl"
    source = "#{repo}.git"
    tree, commit, blob, project = %w[a b c d].map { |char| char * 40 }
    url = "#{repo}/blob/#{commit}/CITATION.cff"
    coord = { "registry" => "general", "version" => "1.0", "tree" => tree }
    citation = coord.merge("name" => package.name, "source" => source, "path" => "CITATION.cff",
                           "blob" => blob, "project_blob" => project)
    registration = { "registry" => { "uuid" => "general" }, "uuid" => package.uuid, "name" => package.name,
                     "repository" => source, "versions" => { "1.0" => { "git-tree-sha1" => tree } } }
    row = coord.merge("uuid" => package.uuid, "source" => source, "project" => { "path" => "Project.toml", "blob" => project },
                      "citations" => [{ "path" => "CITATION.cff", "blob" => blob, "source" => url }])
    bare = row.merge("name" => package.name, "repository" => repo, "verification" => "exact_bare_git_tree",
                     "commit" => commit, "source" => "#{repo}/tree/#{commit}")
    metadata = { "registrations" => [registration], "release_fields" => [row], "bare_release_fields" => [bare] }
    package.catalog_metadata = metadata
    assert_equal url, citation_file_url(package, citation)
    %w[registry version tree name path blob project_blob uuid].each do |key|
      assert_equal source, citation_file_url(package, citation.merge(key => "e" * 40))
    end
    [[], [bare, bare], [bare.merge("commit" => "f" * 40)], [bare.merge("citations" => [])]].each do |proofs|
      package.catalog_metadata = metadata.merge("bare_release_fields" => proofs)
      assert_equal source, citation_file_url(package, citation)
    end
    package.catalog_metadata = metadata.merge("release_identity_conflicts" => [coord])
    assert_equal source, citation_file_url(package, citation)
  end

  test "shipped topic citations require the matching runtime and reviewed module" do
    revision = "a" * 40
    url = "https://github.com/JuliaIO/ArgTools.jl/blob/#{revision}/src/ArgTools.jl"
    record = Package.new(name: "ArgTools", uuid: "0dad84c5-d112-42e6-8d28-ef12dabb789f")
    evidence = { "method" => "reviewed_shipped_purpose", "source" => url, "path" => "src/ArgTools.jl",
                 "lines" => [3, 8], "revision" => revision, "julia_version" => "1.13.5",
                 "project_sha256" => "b" * 64, "module_blob" => "c" * 40 }
    runtime = evidence.slice("project_sha256", "julia_version").merge("uuid" => record.uuid, "name" => record.name,
      "repo_revision" => revision, "repository" => "https://github.com/JuliaIO/ArgTools.jl")
    record.catalog_metadata = { "stdlib" => runtime, "description_evidence" => evidence }
    claim = evidence.merge("subcategory" => "Streams")
    linked = topic_source(record, claim)
    assert_equal "#{url}#L3-L8", linked.fetch("source")
    assert_equal "lines 3–8", source_line_label(linked.dig("evidence", "lines"))
    assert_equal url, claim["source"]
    %w[source path revision julia_version project_sha256 module_blob lines].each do |key|
      assert_nil topic_source(record, claim.merge(key => nil))
    end
    record.stdlib["repo_revision"] = "d" * 40
    assert_nil topic_source(record, claim)
    record.stdlib["repo_revision"] = revision
    record.catalog_metadata["description_evidence"]["lines"] = [8, 3]
    assert_nil topic_source(record, claim.merge("lines" => [8, 3]))
    record.catalog_metadata.delete("stdlib")
    assert_nil topic_source(record, claim)
  end

  test "publisher topic links require the reviewed package, commit, document and claim" do
    uuid, proof = CatalogHelper::PUBLISHER_TOPICS.find { |_, entry| entry["name"] == "Irrigation" }
    repo, commit = proof.values_at("repository", "commit")
    package = Package.new(uuid: uuid, name: "Irrigation", registered: false, repository_url: repo)
    package.catalog_metadata = {
      "publisher_repository" => repo, "forge" => { "defaultBranchRef" => { "target" => { "oid" => commit } } },
      "readme" => { "revision" => commit, "oid" => proof["readme_blob"], "status" => "observed",
                    "source" => "#{repo}/blob/#{commit}/README.md" }
    }
    source = "#{repo}/blob/#{commit}/docs/src/index.md#L5"
    claim = { "method" => "astra_evidence_review", "source" => source, "category" => "Engineering",
              "subcategory" => "Control systems", "revision" => proof["document_blob"] }
    assert_equal source, topic_source(package, claim).fetch("source")
    assert_equal 5, topic_source(package, claim).fetch("line")
    claim.each_key { |key| assert_nil topic_source(package, claim.merge(key => "changed")), key }
    %w[name uuid repository_url].each do |key|
      changed = package.dup
      changed[key] = key == "uuid" ? SecureRandom.uuid : "changed"
      assert_nil topic_source(changed, claim), key
    end
    package.registered = true
    assert_nil topic_source(package, claim)
    package.registered = false
    metadata = package.catalog_metadata
    %w[subdir readme_source_conflict publisher_repository source_authority].each do |key|
      package.catalog_metadata = metadata.merge(key => (key == "source_authority" ? { "status" => "unresolved" } : "changed"))
      assert_nil topic_source(package, claim), key
    end
    package.catalog_metadata = metadata
    package.catalog_metadata["readme"]["oid"] = "0" * 40
    assert_nil topic_source(package, claim)
  end

  test "links an unchanged reviewed line only at its matching README and project" do
    uuid, proof = CatalogHelper::README_LINE_MOVES.find { |_, row| row["name"] == "Solids" }
    line = proof.fetch("lines").first
    claim = line.slice("category", "subcategory", "source", "revision").merge("method" => "astra_evidence_review")
    package = Package.new(uuid: uuid, name: proof["name"], repository_url: proof["repository"])
    readme = { "revision" => proof["commit"], "source" => proof["source"], "oid" => proof["blob"], "status" => "observed" }
    package.catalog_metadata = { "readme" => readme }
    original = claim.dup
    link = topic_source(package, claim)
    assert_equal "#{proof['source']}#L31", link["source"]
    assert_equal proof["blob"], link["revision"]
    assert_equal original, claim
    %w[source category subcategory revision].each do |field|
      assert_nil topic_source(package, claim.merge(field => "changed"))
    end
    %w[source revision oid].each do |field|
      package.catalog_metadata = { "readme" => readme.merge(field => "changed") }
      assert_nil topic_source(package, claim)
    end
    package.catalog_metadata = { "readme" => readme, "readme_source_conflict" => true }
    assert_nil topic_source(package, claim)
    package.catalog_metadata = { "readme" => readme }
    package.repository_url = "https://github.com/example/different"
    assert_nil topic_source(package, claim)
  end

end
