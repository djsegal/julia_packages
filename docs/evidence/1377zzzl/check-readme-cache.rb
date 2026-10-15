root = ENV.fetch("JULIAPACKAGES_DATA")
prior = File.read(Rails.root.join("docs/evidence/1377zzzk/cache-intake.json"))
cache = CatalogReadmeCache.new(root)
records = JSON.parse(prior).fetch("records").map do |control|
  package = Package.find_by!(uuid: control.fetch("uuid"))
  evidence = package.catalog_metadata.fetch("readme")
  raise "README provenance changed for #{package.name}" unless evidence == control.fetch("evidence")
  oid = evidence.fetch("oid")
  path, body = cache.keys(package.uuid, evidence).filter_map do |key|
    next unless found = cache.read(key, [oid], expected: oid)
    [key, found.last]
  end.first
  raise "README bytes unavailable for #{package.name}" unless body&.bytesize == control.fetch("bytes")
  rendered = package.readme
  raise "README rendering changed for #{package.name}" unless rendered.revision == oid && rendered.source_url == evidence.fetch("source") &&
    package.search.include?(body.scrub.delete("\0").first(150_000))
  {name: package.name, uuid: package.uuid, source: evidence.fetch("source"), oid: oid, bytes: body.bytesize,
   cache: File.basename(File.dirname(path)), cache_bytes: File.size(path), raw_sha256: Digest::SHA256.hexdigest(body),
   html_sha256: Digest::SHA256.hexdigest(rendered.html), search_sha256: Digest::SHA256.hexdigest(package.search)}
end
puts JSON.pretty_generate(records: records)
