require "set"

root = ENV.fetch("JULIAPACKAGES_DATA")
work = File.join(root, "maintenance", "1377zzzj")
packet = JSON.parse(File.read(File.join(work, "cache-prepared.json")))
cache = CatalogReadmeCache.new(root)
targets = packet.fetch("records").to_h { |row| [row.fetch("evidence").fetch("oid"), true] }
start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
outcomes = []
File.open(File.join(root, "maintenance", "refresh.lock"), "r+") do |lock|
  lock.flock(File::LOCK_EX)
  paths = Dir.glob(CatalogReadmeCache::DIRECTORIES.map { |dir| File.join(root, "raw", dir, "*.json") })
  misses = JSON.parse(File.read(File.join(root, "raw", "catalog-readme-misses.json")))
  negative_inventory_current = cache.send(:inventory_signature, paths) == misses["inventory"]
  known_missing = negative_inventory_current ? misses.fetch("missing").to_set : Set.new
  hits = {}
  remaining = targets.keys.to_set - known_missing
  unless remaining.empty?
    paths.each do |path|
      match = cache.read(path, remaining)
      next unless match

      hits[match.first] = path
      remaining.delete(match.first)
      break if remaining.empty?
    end
  end
  packet.fetch("records").each do |row|
    uuid = row.fetch("uuid")
    evidence = row.fetch("evidence")
    oid, source = evidence.values_at("oid", "source")
    package = Package.find_by!(uuid: uuid)
    raise "README coordinates changed for #{uuid}" unless package.catalog_metadata["readme"] == evidence
    raise "Source authority changed for #{uuid}" if package.catalog_metadata["source_authority"].present?
    keys = cache.keys(uuid, evidence)
    destination = keys.first
    raise "Unexpected keyed path for #{uuid}" unless destination && File.basename(destination) == "#{oid}.json"
    existing = keys.find { |path| cache.read(path, targets, expected: oid) } || hits[oid]
    if existing
      status = "already_cached"
    else
      raise "Refusing to overwrite #{oid}" if File.exist?(destination)
      path = row.fetch("source_file")
      record = File.binread(path)
      raise "Cache file digest changed" unless Digest::SHA256.hexdigest(record) == row.fetch("payload_sha256")
      raise "README source changed" unless JSON.parse(record).fetch("source") == source
      raise "Guarded read failed" unless cache.read(path, targets, expected: oid)&.last&.bytesize == row.fetch("bytes")

      Tempfile.create(["publisher-readme", ".pending"], File.dirname(destination)) do |file|
        file.binmode
        file.write(record)
        file.close
        File.link(file.path, destination)
      end
      raise "Guarded keyed replay failed" unless cache.read(destination, targets, expected: oid)
      status = "admitted"
    end
    outcomes << row.except("source_file").merge(status: status, keys_checked: keys.size,
      prior_rendered_blob: package.readme&.revision)
  end
end
puts JSON.pretty_generate(seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - start, records: outcomes)
