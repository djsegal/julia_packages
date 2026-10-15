rows = File.readlines(ARGV.fetch(0)).map { |line| JSON.parse(line) }
row = rows.first
package = Package.find_by!(uuid: row.fetch("uuid"), name: row.fetch("name"))
evidence = package.catalog_metadata.fetch("readme")
oid = evidence.fetch("oid")
raise "Publisher README changed" unless oid == row.fetch("readme_blob") && evidence.fetch("revision") == row.fetch("commit")
cache = CatalogReadmeCache.new(ENV.fetch("JULIAPACKAGES_DATA"))
file, body = cache.keys(package.uuid, evidence).filter_map do |path|
  found = cache.read(path, [oid], expected: oid)
  [path, found.last] if found
end.first
raise "Missing checked cache" unless body
lines = body.lines.map(&:chomp)
rows.each do |span|
  source = lines[(span.fetch("first_line") - 1)..(span.fetch("last_line") - 1)].join("\n")
  raise "README span differs at #{span.fetch('first_line')}" unless source.include?(span.fetch("excerpt"))
end
rendered = package.readme
raise "Publisher README rendering mismatch" unless rendered.revision == oid && rendered.source_url == evidence.fetch("source")
puts JSON.generate(name: package.name, uuid: package.uuid, source: rendered.source_url, oid: oid, bytes: body.bytesize,
  cache_bytes: File.size(file), raw_sha256: Digest::SHA256.hexdigest(body), html_sha256: Digest::SHA256.hexdigest(rendered.html),
  search_sha256: Digest::SHA256.hexdigest(package.search))
