require "set"

root = ENV.fetch("JULIAPACKAGES_DATA")
work = File.join(root, "maintenance", "1377zzzj")
packet = JSON.parse(File.read(File.join(work, "cache-intake.json")))
cache = CatalogReadmeCache.new(root)
results = []
start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
packet.fetch("records").each do |row|
  package = Package.find_by!(uuid: row.fetch("uuid"))
  evidence = row.fetch("evidence")
  oid, source = evidence.values_at("oid", "source")
  raise "Current catalog coordinates changed" unless package.catalog_metadata["readme"] == evidence
  path = cache.keys(package.uuid, evidence).first
  _, raw = cache.read(path, Set[oid], expected: oid)
  readme = package.readme
  raise "Rendered README mismatch" unless raw && readme && readme.revision == oid && readme.source_url == source
  raise "Missing README search text" unless package.search.include?(raw.scrub.delete("\0").first(150_000))

  results << {name: package.name, uuid: package.uuid, oid: oid, bytes: raw.bytesize, raw_sha256: Digest::SHA256.hexdigest(raw),
    html_sha256: Digest::SHA256.hexdigest(readme.html), search_sha256: Digest::SHA256.hexdigest(package.search),
    file_bytes: File.size(path), allocated_bytes: File.stat(path).blocks * 512}
end
puts JSON.pretty_generate(seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - start, records: results)
