require "set"
require "zlib"

root = ENV.fetch("JULIAPACKAGES_DATA")
work = File.join(root, "maintenance", "1377zzzk")
records = JSON.parse(File.read(File.join(work, "cache-prepared-final.json"))).fetch("records")
cache = CatalogReadmeCache.new(root)
targets = records.to_h { |row| [row.fetch("evidence").fetch("oid"), true] }
start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
outcomes = File.open(File.join(root, "maintenance", "refresh.lock"), "r+") do |lock|
  lock.flock(File::LOCK_EX)
  pin = File.read(File.join(root, "catalog.sha256")).split.first
  snapshot = File.join(root, "snapshots", pin, "catalog.jsonl.gz")
  raise "Catalog digest changed" unless Digest::SHA256.file(snapshot).hexdigest == pin
  wanted = records.map { |row| row.fetch("uuid") }.to_set
  owners = {}
  Zlib::GzipReader.open(snapshot).each_line do |line|
    owner = JSON.parse(line)
    owners[owner["uuid"]] = owner if wanted.include?(owner["uuid"])
  end
  checks = records.map do |row|
    package = Package.find_by!(uuid: row.fetch("uuid"))
    metadata = package.catalog_metadata
    owner = owners.fetch(package.uuid)
    proof = owner["project_declarations"] || {}
    evidence = row.fetch("evidence")
    oid, source = evidence.values_at("oid", "source")
    raise "Publisher identity changed" unless package.catalog_metadata["readme"] == row.fetch("prior_readme") &&
      metadata["source_authority"].blank? &&
      owner["readme"] == metadata["readme"] &&
      owner["repository"] == row.fetch("repository") &&
      owner.dig("forge", "defaultBranchRef", "target", "oid") == evidence.fetch("revision") &&
      (owner["project_blob"] || proof["project_blob"]) == row.fetch("project_blob") &&
      (owner["module_oid"] || proof.dig("module", "blob")) == row.fetch("module_oid")
    path = row.fetch("source_file")
    raise "Staged cache digest changed" unless Digest::SHA256.file(path).hexdigest == row.fetch("payload_sha256")
    raise "Staged source changed" unless JSON.parse(File.read(path)).fetch("source") == source
    raise "Staged blob changed" unless cache.read(path, targets, expected: oid)&.last&.bytesize == row.fetch("bytes")

    destination, *other_keys = cache.keys(package.uuid, evidence)
    raise "Invalid cache destination" unless destination && File.basename(destination) == "#{oid}.json"
    existing = [destination, *other_keys].find { |key| cache.read(key, targets, expected: oid) }
    [row, package, oid, path, destination, existing]
  end
  checks.map do |row, package, oid, path, destination, existing|
    if existing.nil?
      File.link(path, destination)
      raise "Stored blob changed" unless cache.read(destination, targets, expected: oid)
    end
    row.except("source_file").merge(status: existing ? "already_keyed" : "admitted",
      prior_rendered_blob: package.readme&.revision, stored_bytes: File.size(existing || destination),
      allocated_bytes: File.stat(existing || destination).blocks * 512)
  end
end
puts JSON.pretty_generate(seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - start, records: outcomes)
