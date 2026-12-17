require "test_helper"

class ReleaseVersionNotesTest < ActionDispatch::IntegrationTest
  test "an exact version discrepancy is visible without implying a different UUID" do
    package = packages(:one)
    note = Package::RELEASE_VERSION_NOTES.fetch("b8b3a5fb-3772-5a86-9e24-bf4afc28128a").sole
    registry, version, tree = note.values_at("registry", "version", "tree")
    package.update!(name: note.fetch("name"), uuid: note.fetch("uuid"), catalog_metadata: {
      "registrations" => [{ "registry" => { "uuid" => registry, "name" => "General" },
                            "versions" => { version => { "git-tree-sha1" => tree } } }],
      "latest_version" => version
    })
    refute package.reviewed_release_blocks_install?
    release = "/releases/#{package.uuid}/#{registry}/#{version}"
    get "/p/#{package.slug}"
    assert_response :success
    assert_select "a[href*='#{tree}'][href$='#release-project-version']", count: 1
    get release
    assert_response :success
    assert_select "#release-project-version", text: /registry lists version 0\.3\.0.*declares version 0\.1\.1/m
    assert_select "#release-project-version code", text: note.fetch("project_blob")
    get "/api/v1#{release}"
    assert_equal note, response.parsed_body.fetch("release_version_note")
    get "/api/v1/packages/#{package.uuid}"
    assert_equal [note], response.parsed_body.fetch("release_version_notes")

    package.update!(catalog_metadata: package.catalog_metadata.merge("latest_version" => "1.0.0"))
    get "/p/#{package.slug}"
    assert_select "a[href$='#release-project-version']", count: 0
    get release
    assert_select "#release-project-version", count: 1
  end

  test "missing project versions require exact registration and source identity" do
    note = Package::RELEASE_VERSION_NOTES.fetch("a921213e-d44a-5460-ac04-5d720a99ba71").sole
    package = packages(:one)
    package.assign_attributes(name: note.fetch("name"), uuid: note.fetch("uuid"))
    registry, version, tree = note.values_at("registry", "version", "tree")
    metadata = lambda do |id, v, t|
      { "registrations" => [{ "registry" => { "uuid" => id }, "versions" => { v => { "git-tree-sha1" => t } } }] }
    end
    [[package.uuid, version, tree], [registry, "1.0", tree], [registry, version, "b" * 40]].each do |args|
      package.catalog_metadata = metadata.call(*args)
      assert_empty package.release_version_notes
    end
    package.catalog_metadata = metadata.call(registry, version, tree)
    assert_equal "version_omitted", package.release_version_notes.sole.fetch("status")
    package.catalog_metadata["release_identity_conflicts"] = [note.slice("registry", "version", "tree")]
    assert_empty package.release_version_notes
  end
end
