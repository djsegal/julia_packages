require "json"
require_relative "../../../app/services/registry_release"

counts = Hash.new(0)
records = 0
File.foreach(ARGV.fetch(0)) do |line|
  row = JSON.parse(line)
  registrations = { "compat" => row.fetch("ranges").transform_values { |value| { "julia" => value } } }
  row.fetch("targets").zip(row.fetch("states")).each do |target, expected|
    actual = RegistryRelease.julia_compatibility(registrations, row.fetch("version"), target).fetch(:status)
    abort "#{row.values_at('name', 'registry', 'version', 'tree')} on #{target}: #{actual} != #{expected}" unless actual == expected
    counts["#{target} #{actual}"] += 1
  end
  records += 1
end
abort "No Pkg observations" if records.zero?
puts JSON.pretty_generate(records: records, counts: counts)
