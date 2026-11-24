require "test_helper"

class DiscoverySignalsTest < ActiveSupport::TestCase
  test "growth compares two complete weeks and distinguishes missing from zero" do
    counts = [0, 20, 20, 20, 20, 20, 20] + [30] * 7
    observation = { "start" => "2026-11-29", "end" => "2026-12-12", "daily_counts" => counts }
    assert_equal({ previous: 120, current: 210, growth: Rational(3, 4), ending: Date.new(2026, 12, 12) },
      DiscoverySignals.growth(observation))
    assert_nil DiscoverySignals.growth(observation.merge("start" => "2026-12-01"))
    assert_nil DiscoverySignals.growth(observation.merge("daily_counts" => [nil] + counts.drop(1)))
    assert_nil DiscoverySignals.growth(observation.merge("daily_counts" => [14] * 7 + counts.last(7)))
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
