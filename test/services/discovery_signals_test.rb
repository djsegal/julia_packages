require "test_helper"

class DiscoverySignalsTest < ActiveSupport::TestCase
  test "discovery only trusts row IDs from the database that prepared them" do
    original = ENV["JULIAPACKAGES_DATA"]
    Dir.mktmpdir do |dir|
      ENV["JULIAPACKAGES_DATA"] = dir
      snapshot = "b" * 64
      folder = Pathname.new(dir).join("snapshots", snapshot)
      folder.mkpath
      file = folder.join("explore-v1.json")
      file.write({ snapshot: snapshot, loaded_at: "now", owners: [["test", { ids: [123] }]] }.to_json)
      read = -> { DiscoverySignals.new(catalog_revision: snapshot, catalog_loaded_at: "now").owners }
      metadata = Package.connection_pool.internal_metadata
      metadata[DiscoverySignals::PROJECTION_KEY] = "c" * 64
      refute read.call.key?("test")
      metadata[DiscoverySignals::PROJECTION_KEY] = Digest::SHA256.file(file).hexdigest
      assert_equal [123], read.call.fetch("test").fetch(:ids)
      metadata[DiscoverySignals::PROJECTION_KEY] = nil
      refute read.call.key?("test")
    end
  ensure
    ENV["JULIAPACKAGES_DATA"] = original
  end

  test "growth compares two complete weeks and distinguishes missing from zero" do
    counts = [0, 20, 20, 20, 20, 20, 20] + [30] * 7
    observation = { "start" => "2026-11-29", "end" => "2026-12-12", "daily_counts" => counts }
    assert_equal({ previous: 120, current: 210, growth: Rational(3, 4), ending: Date.new(2026, 12, 12) },
      DiscoverySignals.growth(observation))
    assert_nil DiscoverySignals.growth(observation.merge("start" => "2026-12-01"))
    assert_nil DiscoverySignals.growth(observation.merge("daily_counts" => [nil] + counts.drop(1)))
    assert_nil DiscoverySignals.growth(observation.merge("daily_counts" => [14] * 7 + counts.last(7)))
  end

  test "related alternatives count only shared claims within the same category and request window" do
    target = packages(:one)
    category = categories(:one)
    downloads = { "start" => "2026-11-29", "end" => "2026-12-12", "successful_user_requests" => 100 }
    target.update!(catalog_metadata: { downloads: downloads })
    first = { category: category.name, subcategory: "Euler's methods" }
    second = { category: category.name, subcategory: "Linear algebra" }
    labels(:one).update!(catalog_evidence: [first, second])
    add = lambda do |name, claims, changes = {}|
      peer = Package.create!(name: name, user: target.user, uuid: SecureRandom.uuid,
        catalog_metadata: { downloads: downloads.merge(changes) })
      Label.create!(package: peer, category: category, catalog_evidence: claims)
      peer
    end
    both = add.call("Both", [first, first, second], "successful_user_requests" => 400)
    single = add.call("Single", first)
    add.call("Mismatch", [first.merge(category: "Other")])
    add.call("Unrelated", [first.merge(subcategory: "Statistics")])
    add.call("Stale", [first], "end" => "2026-12-11")
    add.call("Outside", [first], "successful_user_requests" => 24)
    neighbor = add.call("Dependency", [first])
    Dependency.create!(depender: target, dependee: neighbor, shallow: true)
    rows = DiscoverySignals.new.related(target).fetch(:alternatives)
    assert_equal [[both.id, 2], [single.id, 1]], rows.map { |row| row.values_at(:id, :count) }
  end

  test "ecosystem core requires a majority of distinct member packages" do
    target = packages(:one)
    other = packages(:two)
    other.update!(uuid: SecureRandom.uuid)
    members = 4.times.map do |index|
      Package.create!(name: "Member#{index}", user: target.user, uuid: SecureRandom.uuid)
    end
    members.first(3).each { |member| Dependency.create!(depender: member, dependee: target, shallow: true) }
    members.first(2).each { |member| Dependency.create!(depender: member, dependee: other, shallow: true) }
    assert_equal [
      { id: target.id, count: 3, core: true }, { id: other.id, count: 2, core: false }
    ], DiscoverySignals.new.ecosystem([target.id, *members.map(&:id)])[:clusters]
  end
end
