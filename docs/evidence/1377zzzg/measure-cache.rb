# Recheck the previously selected public README sample via the ordinary resolver.
require "active_support"
require "active_support/core_ext/object/blank"
require "json"
require "zlib"
require_relative "../../../app/services/catalog_readme_cache"

root = ENV.fetch("JULIAPACKAGES_DATA")
sample = JSON.parse(File.read(File.join(root, "maintenance/owner-after-1377zzzf-readme/targeted-cache-readme-key-sample.json")))
catalog = File.join(root, "snapshots", sample.fetch("catalog"), "catalog.jsonl.gz")
raise "Catalog digest differs" unless Digest::SHA256.file(catalog).hexdigest == sample.fetch("catalog")

wanted = sample.fetch("records").to_h { |row| [row.fetch("uuid"), row.fetch("group")] }
rows = Zlib::GzipReader.open(catalog) do |stream|
  stream.each_line.filter_map do |line|
    row = JSON.parse(line)
    [wanted[row["uuid"]], row["uuid"], row.fetch("readme")] if wanted.key?(row["uuid"])
  end
end
raise "A sample identity was dropped" unless rows.size == wanted.size

cache = CatalogReadmeCache.new(root)
counts = Hash.new(0)
start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
rows.each do |group, uuid, evidence|
  oid = evidence.fetch("oid")
  result = cache.keys(uuid, evidence).any? { |path| cache.read(path, {oid => true}, expected: oid) }
  counts["#{group}:#{result ? 'verified' : 'fallback'}"] += 1
end
puts JSON.pretty_generate(catalog: sample.fetch("catalog"), groups: counts,
                          seconds: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - start).round(3))
