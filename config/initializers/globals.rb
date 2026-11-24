require "digest"
require "json"

julia_root = ENV.fetch("JULIAPACKAGES_JULIA_ROOT") { Rails.root.join("../JuliaPackages.jl") }
taxonomy_path = File.join(julia_root, "data", "taxonomy.toml")
taxonomy = File.read(taxonomy_path)
Rails.application.config.taxonomy_revision = Digest::SHA256.hexdigest(taxonomy)

# The [subjects] table uses one quoted name and one array of quoted strings per line.
# Parse their JSON-compatible TOML syntax without requiring Julia at runtime.
$category_map = taxonomy.each_line.drop_while { |line| line.strip != "[subjects]" }.drop(1)
  .take_while { |line| !line.strip.start_with?("[") }
  .reject { |line| line.strip.empty? || line.lstrip.start_with?("#") }
  .to_h do |line|
    name, topics = line.match(/\A\s*("(?:[^"\\]|\\.)*")\s*=\s*(\[.*\])\s*(?:\#.*)?\z/)&.captures
    raise ArgumentError, "Expected a subject and an array in #{taxonomy_path}: #{line}" unless name

    [JSON.parse(name).freeze, JSON.parse(topics).map(&:freeze).freeze]
  end.freeze
raise ArgumentError, "Missing [subjects] entries in #{taxonomy_path}" if $category_map.empty?

$sub_category_map = $category_map.flat_map do |subject, topics|
  topics.map { |topic| [topic, subject] }
end.to_h.freeze
