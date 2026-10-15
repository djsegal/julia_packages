require "active_support"
require "active_support/core_ext/object/blank"
require "json"
require_relative "../../../app/services/catalog_readme_cache"

root = ENV.fetch("JULIAPACKAGES_DATA")
rows = File.readlines(ARGV.fetch(0)).map { |line| JSON.parse(line) }
cache = CatalogReadmeCache.new(root)
results = []
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
rows.each do |receipt|
  uuid, registry, tree = receipt.values_at("uuid", "registry", "tree")
  path = File.join(root, "raw", "release-readmes", "#{uuid}-#{registry}-#{tree}.json")
  next unless File.file?(path)

  raw = JSON.parse(File.read(path))
  oid = raw.fetch("oid")
  evidence = raw.merge("source_kind" => "release_tree")
  attempts = 0
  match = cache.keys(uuid, evidence).find do |candidate|
    attempts += 1
    cache.read(candidate, {oid => true}, expected: oid)
  end
  raise "Unverified README for #{uuid}" unless match && raw.fetch("source") == receipt.fetch("source")

  results << {name: receipt.fetch("name"), version: receipt.fetch("version"), blob: oid,
              payload_bytes: raw.fetch("text").bytesize, keyed_reads: attempts}
end
puts JSON.pretty_generate(seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started,
                          archive_receipts: rows.size, verified_readmes: results)
