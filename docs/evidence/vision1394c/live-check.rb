require "json"
require "net/http"
require "uri"
require "nokogiri"

ORIGIN = "http://127.0.0.1:3778"
EXAMPLE = "7876af07-990d-54b4-ab0e-23690620f79a"
GENERAL = "23338594-aafe-5451-b93e-139f81909106"
TREE = "e1f0e1a832ccd8e97d6d0348dec33ee139a5aeaf"

def get(path)
  accept = path.start_with?("/api/") ? "application/json" : "text/html"
  response = Net::HTTP.get_response(URI("#{ORIGIN}#{path}"), "Accept" => accept,
    "Ahoy-Visit" => "00000000-0000-4000-8000-000000000001")
  abort "#{path} returned #{response.code}" unless response.code == "200"

  response.body
end

def read_json(path)
  JSON.parse(get(path))
end

release = "/releases/#{EXAMPLE}/#{GENERAL}/0.5.5"
disk = JSON.parse(File.read(ARGV.fetch(0)))
api = read_json("/api/v1#{release}")
build = api.fetch("local_build")
abort "Example receipt diverged" unless build.slice(*disk.keys) == disk
abort "Example source scope changed" unless api.fetch("build_source_scope") == "version_only"
abort "Wrong exact example release" unless api.dig("documented_example", "tree") == TREE
html = Nokogiri::HTML(get(release))
abort "Exact example missing" unless html.at_css("#usage-example").parent.text.include?("Ran on Julia #{disk.fetch('julia')}")
wrong_target = Nokogiri::HTML(get("#{release}?julia_version=1.12.0")).at_css("#usage-example").parent
abort "Evidence leaked across Julia versions" if wrong_target.text.include?("Ran on Julia")
puts "Example disk receipt, exact snippet, and mismatched HTML target verified"

example_target = api.fetch("documented_example")
platform = example_target.dig("observation", "platform")
runtime = example_target.dig("observation", "julia")
{
  "julia_version=#{runtime}&platform=#{platform}" => true,
  "julia_version=1.12.0&platform=#{platform}" => false,
  "julia_version=#{runtime}&platform=x86_64-linux-gnu" => false
}.each do |query, same_target|
  candidate = read_json("/api/v1#{release}?#{query}").fetch("documented_example")
  abort "Documented example changed for #{query}" unless candidate.except("observation") == example_target.except("observation")
  expected = same_target ? example_target["observation"] : nil
  abort "Wrong JSON execution observation for #{query}" unless candidate["observation"] == expected
end
puts "Release JSON preserves documentation and checks both target selectors"


coverage = Nokogiri::HTML(get("/coverage")).text
rate = coverage.match(/(\d+(?:\.\d+)?) roots per elapsed hour/)
abort "Scheduled census missing" unless coverage.include?("Scheduled census progress") && rate
puts "Scheduled census rate #{rate[1]} roots per elapsed hour"

indexed = read_json("/api/v1/packages/f57f5aa1-a3ce-4bc8-8ab9-96f992907883")
native = Nokogiri::HTML(get(indexed.fetch("url")))
example = indexed.fetch("documented_example")
abort "Indexed example was labeled executed" if example["observation"]
abort "Indexed example HTML differs" unless native.at_css("#usage-command").text == example.fetch("code")
puts "#{indexed.fetch('name')} indexed example matches HTML"

publisher = Nokogiri::HTML(get("/u/juliaaplavin"))
abort "Reviewed transfer missing" unless publisher.text.include?("from https://gitlab.com/aplavin/DataPipes.jl")
puts "Verified DataPipes repository move in namespace history"

{
  "juliaaplavin" => { author: 687995, transfers: [], declared: %w[DataPipes PlutoStyles PyFormattedStrings] },
  "aplavin" => { author: 687995, transfers: [], declared: %w[DataPipes PlutoStyles PyFormattedStrings] },
  "quinnj" => { author: 2896623, transfers: [36460077], declared: %w[CSV DataAPI Tables] },
  "juliadata" => { transfers: [4992873, 36460077] },
  "juliastats" => { transfers: [4992873] }
}.each do |slug, proof|
  profile = Nokogiri::HTML(get("/u/#{slug}"))
  transfers = profile.css("a").filter_map { |link| link["href"][/\Ahttps:\/\/api\.github\.com\/repositories\/(\d+)\z/, 1]&.to_i if link["href"] }
  abort "Verified transfer mismatch for #{slug}" unless transfers.sort == proof.fetch(:transfers).sort
  authors = profile.at_css("section[aria-labelledby=author-history]")
  abort "Unexpected author attribution for #{slug}" unless (!!authors) == proof.key?(:author)
  next unless authors
  abort "Wrong author identity for #{slug}" unless authors.at_css("a[href='https://api.github.com/user/#{proof[:author]}']")
  abort "Wrong declaration set for #{slug}" unless authors.css("li a").map { |link| link.text.split.first }.sort == proof.fetch(:declared).sort
end
puts "Two reviewed author identities and five namespace transfer/author surfaces verified"


citation = read_json("/api/v1/packages/85f8d34a-cbdd-5861-8df4-14fed0d494ab")
abort "Citation missing" if Array(citation["citation_metadata"]).empty?
license = read_json("/api/v1/packages/86223c79-3864-5bf0-83f7-82e725a168b6")
abort "License release locator missing" if Array(license.dig("license_evidence", "releases")).empty?
puts "NCDatasets citation and Graphs release license verified"

uuid = "14a6ec33-bcac-448e-845f-2fb6769698f1"
historical = "/releases/#{uuid}/#{GENERAL}/2.0.1?compare_version=2.0.0"
stored = Nokogiri::HTML(get(historical)).at_css("#snapshot-diff").parent
permalink = stored.at_css("a[href*='comparison_snapshot=']")['href']
pinned = Nokogiri::HTML(get(permalink)).at_css("#snapshot-diff").parent
abort "Pinned comparison changed" unless stored.text == pinned.text
abort "Missing recorded NEWS blobs" unless pinned.text.include?("2554df2c5605966f4909bf6870223ab0f091015f") &&
  pinned.text.include?("9f0c29de74a78225a9192e1f26b921a1dea28621")
latest = read_json("/api/v1/packages/#{uuid}").fetch("latest_version")
abort "Newer release control missing" unless latest == "2.1.0"
puts "MacroEconometricModels 2.0.0→2.0.1 NEWS diff is reproducible with 2.1.0 current"
