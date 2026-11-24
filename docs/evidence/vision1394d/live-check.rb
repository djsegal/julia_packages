require "digest"
require "json"
require "net/http"
require "nokogiri"
require "uri"
require "zlib"

ORIGIN = URI("http://[::1]:3778")
EXAMPLE = "7876af07-990d-54b4-ab0e-23690620f79a"
CASES = { EXAMPLE => "Example", "75509e46-8d8c-4f7e-9072-0d95c5edd9e4" => "VoronoiSpheres",
          "00050de8-5ab0-44ad-ad08-8f6b0ddc01dd" => "ReactiveKernelsBatchingExamples",
          "0ae4d431-9932-4135-a8f1-51ee5e017775" => "OutMacro" }.freeze

def check(condition, message)
  raise message unless condition
end

def get(path)
  uri = ORIGIN.merge(path)
  check(uri.origin == ORIGIN.origin, "Expected loopback link: #{path}")
  response = Net::HTTP.start(uri.hostname, uri.port, nil, open_timeout: 3, read_timeout: 25) { |http| http.get(uri.request_uri) }
  check(response.code == "200", "#{uri.request_uri}: HTTP #{response.code}")
  response
end

def json(path)
  JSON.parse(get(path).body)
end

def html(path)
  Nokogiri::HTML(get(path).body)
end

def datum(page, label)
  page.at_xpath("//dt[normalize-space(.)='#{label}']/following-sibling::dd[1]")&.text&.strip
end

index = html("/packages")
coverage_href = index.at_css("footer a[href='/coverage']")["href"]
coverage = html(coverage_href)
observed = coverage.at_css("main time")["datetime"]
check(observed == json("/api/v1/coverage").fetch("observed_at"), "Coverage timestamp mismatch")
puts "S03 index and coverage timestamp #{observed}"

category = "/c/machine-learning"
filters = "registration=registered&search=XGBoost&sort=name"
results = html("#{category}?#{filters}&order=desc")
check(results.at_css("h1").text.include?("Machine Learning"), "Category changed during search")
check(results.at_css("#packages_table a[href='/p/jlboost']"), "Missing scoped JLBoost result")
toggle = results.at_css('a.cs-active[href*="sort=name"]')["href"]
check(toggle.start_with?("#{category}?") && toggle.include?("order=asc") && toggle.include?(filters), "Sort lost URL filters")
check(html(toggle).at_css("#packages_table a[href='/p/jlboost']"), "Changing order lost the result")
puts "S07 category search retained registration, terms and sort after toggling order"

packages = CASES.map do |uuid, name|
  path = "/api/v1/packages/#{uuid}"
  record = json(path)
  page = html(record.fetch("url"))
  check(page.at_css("h1").text.include?(name), "#{name} package heading mismatch")
  check(json(page.at_css("a[href='#{path}']")["href"]) == record, "#{name} UUID link mismatch")
  check(page.at_css("#official-manual")&.[]("href") == record["documentation"], "#{name} manual mismatch")
  if (docs = record["documentation_evidence"])&.any?
    check(page.at_css("#documentation-evidence time")["datetime"] == docs.first.fetch("observed_at"), "#{name} documentation date mismatch")
  end
  if record["registered"]
    release_path = page.at_css("a[href^='/releases/#{uuid}/']")["href"]
    release = json("/api/v1#{release_path}")
    registry = release.dig("registry", "uuid")
    version = record.fetch("latest_version")
    check(html(release_path).at_css("h1").text.include?(version), "#{name} release heading mismatch")
    registration = record.fetch("registrations").find { |entry| entry.dig("registry", "uuid") == registry }
    tree = registration.dig("versions", version, "git-tree-sha1")
    check(release.values_at("uuid", "version", "source_tree") == [uuid, version, tree], "#{name} release coordinate mismatch")
    check(datum(page, "Latest registered version") == version, "#{name} displayed version mismatch")
    check(record["build_source_scope"] == release["build_source_scope"], "#{name} release build scope mismatch") if record["build"]
    runtime = record.fetch("runtime_observations")
    if runtime.any? && runtime.none? { |event| event["environment_current"] }
      check(datum(page, "Build check") == "Earlier registry environment observed for #{version}", "#{name} runtime scope mismatch")
    end
    %w[install precompile load].each do |phase|
      next unless record.dig("build", phase)

      check(release.dig("local_build", phase) && datum(page, "#{phase.capitalize} check") == "Passed", "#{name} #{phase} mismatch")
    end
    if (example = record["documented_example"])
      check(release["documented_example"] == example && page.text.include?(example.fetch("code").strip), "#{name} example mismatch")
    end
  else
    proof = record.fetch("project_declarations")
    check(record.fetch("install").include?(proof.fetch("revision")) && record.fetch("subdir") == proof.fetch("subdir"), "#{name} source coordinate mismatch")
    check(page.at_css("#install-command").text.include?(record.fetch("install")), "#{name} pinned command mismatch")
  end
  puts "S19/S14/S20 #{name} #{record['latest_version'] || record.dig('project_declarations', 'version')} docs=#{!record['documentation'].nil?} build=#{datum(page, 'Build check') || 'unmeasured'}"
  record
end

stamp = packages.first.values_at("schema_version", "catalog_revision")
revision = stamp.last
check(packages.all? { |record| record.values_at("schema_version", "catalog_revision") == stamp }, "UUID snapshot changed mid-check")
check(json("/api/v1/packages").values_at("schema_version", "catalog_revision") == stamp, "List snapshot mismatch")
manifest = json("/api/v1/snapshots/#{revision}?view=compact")
check(manifest.values_at("schema_version", "snapshot") == stamp, "Manifest snapshot mismatch")
check(get("/api/v1/catalog.sha256").body.split.first == revision, "Checksum and manifest differ")
archive = get("/api/v1/catalog.jsonl.gz")
check([archive["X-Catalog-Schema-Version"].to_i, archive["X-Catalog-Revision"]] == stamp, "Bulk headers differ")
check(Digest::SHA256.hexdigest(archive.body) == revision, "Archive bytes differ from checksum")
File.binwrite(File.join(ARGV.fetch(0), "live-catalog.jsonl.gz"), archive.body)
File.write(File.join(ARGV.fetch(0), "live-manifest.json"), JSON.generate(manifest))
check(get("/llms.txt").body.include?("/api/v1/catalog.jsonl.gz"), "Discovery lost bulk link")
puts "Q25 schema=#{stamp.first} revision=#{revision} compressed_bytes=#{archive.body.bytesize}"

["/changes.atom", "/observations.atom?kind=registry_yank", "/observations.atom?kind=runtime_regression"].each do |path|
  document = Nokogiri::XML(get(path).body) { |options| options.strict }.remove_namespaces!
  check(document.at_xpath("/feed/link[@rel='self']")["href"] == ORIGIN.merge(path).to_s, "Atom self link for #{path}")
  count = document.xpath("/feed/entry").size
  check(count.positive?, "Empty release feed") if path == "/changes.atom"
  puts "Q22 #{path} entries=#{count}"
end

if (fixture = ARGV[1])
  uuid = EXAMPLE
  releases = json("/changes.json?uuid=#{uuid}&snapshot=#{fixture}").fetch("releases")
  check(releases.size == 1, "Expected one pinned publisher release")
  release = releases.first
  pinned = Nokogiri::XML(get("/changes.atom?uuid=#{uuid}&snapshot=#{fixture}").body).remove_namespaces!
  check(pinned.at_xpath("/feed/entry/link")["href"] == release.fetch("source"), "Pinned publisher release link mismatch")
  %w[registry_yank runtime_regression].each do |kind|
    filter = "kind=#{kind}&uuid=#{uuid}&snapshot=#{fixture}"
    events = json("/observations.json?#{filter}").fetch("observations")
    check(events.size == 1, "Expected one pinned #{kind} observation")
    event = events.first
    feed = Nokogiri::XML(get("/observations.atom?#{filter}").body).remove_namespaces!
    entry = feed.at_xpath("/feed/entry")
    check(feed.xpath("/feed/entry").size == 1, "Expected one pinned #{kind} entry")
    check(entry.at_xpath("updated").text == event.fetch("observed_at"), "Pinned event date mismatch")
    link = entry.at_xpath("link")["href"]
    source_tree = json("/api/v1#{URI(link).request_uri}").fetch("source_tree")
    check(source_tree == event.fetch("tree"), "Pinned event links to another tree")
    if kind == "runtime_regression"
      check(entry.at_xpath("summary").text == event.fetch("summary"), "Regression summary mismatch")
      check(entry.at_xpath("id").text.include?(event.fetch("baseline_receipt_sha256")), "Missing baseline receipt identity")
    end
  end
  puts "Q22 pinned fixture #{fixture} release=1 yank=1 regression=1 with exact release links"
end

pilot_examples = { "02685ad9-2d12-40c3-9f73-c6aeda6a7ff5" => "DataPipes",
                   "0478ce59-e586-55af-83e7-894d8531a7d3" => "CasADiSWIG_jll",
                   "30b0a656-2188-435a-8636-2ec0e6a096e2" => "ArrayInterfaceCore" }
pilot_examples.each do |uuid, name|
  row = json("/api/v1/packages/#{uuid}")
  check(row.values_at("uuid", "name", "catalog_revision") == [uuid, name, revision], "Pilot UUID differs from live catalog")
end
puts "S29 sampled live pilot identities #{pilot_examples.values.join(', ')}"

evidence = "/api/v1/evidence?search=ForwardDiff.jacobian&scope=definitions"
passages = json(evidence).fetch("passages")
check(passages.any? && passages.uniq.size == passages.size, "Missing or duplicate current passages")
check(json("#{evidence}&version=0.1.0").fetch("passages").empty?, "Unindexed release produced current passages")
locator = passages.first
check(html(locator.fetch("url")).text.include?(locator.fetch("path")), "Evidence link rendered another source path")
fields = %w[uuid registry version tree blob path first_line last_line]
check(json("#{locator.fetch('url')}.json").slice(*fields) == locator.slice(*fields), "Evidence permalink changed coordinates")
puts "S33–S35 live symbol=#{locator.fetch('symbol')} records=#{passages.size} tree=#{locator.fetch('tree')} blob=#{locator.fetch('blob')}"
