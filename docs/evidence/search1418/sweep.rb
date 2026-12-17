# Weight sweep on the old held-out and dev splits, in process. Run with `bundle exec rails runner` on anvil.
# Never reads the fresh set. Usage: sweep.rb CONFIGS_JSON > sweep.json
require "csv"
perf = Rails.root.join("docs/evidence/perf1407")
cases = CSV.read(perf.join("query-pairs.tsv"), col_sep: "\t", headers: true, quote_char: "\u0000").each_with_index.map { |row, i| [format("p%03d", i + 1), row] }
splits = CSV.read(perf.join("splits.tsv"), col_sep: "\t", headers: true).to_h { [_1["id"], _1["split"]] }
grades = CSV.read(perf.join("grades.tsv"), col_sep: "\t", headers: true).to_h { [_1["id"], [_1["targets_a"], _1["targets_b"]]] }
identities = JSON.parse(perf.join("target-uuids.json").read)
require "net/http"
require "puma"
port = Integer(ENV.fetch("SPEED_PORT")) + 1
server = Puma::Server.new(Rails.application, nil, min_threads: 1, max_threads: 1)
server.add_tcp_listener("127.0.0.1", port)
server.run
configs = JSON.parse(ARGV.fetch(0))
results = configs.map do |config|
  weights = PackageTaskRanking::WEIGHTS.merge(config.transform_keys(&:to_sym)).freeze
  PackageTaskRanking.send(:remove_const, :WEIGHTS)
  PackageTaskRanking.const_set(:WEIGHTS, weights)
  Rails.cache.clear
  tally = Hash.new { |h, k| h[k] = [0, 0] }
  misses = []
  rows = {}
  cases.each do |id, row|
    %w[a b].each_with_index do |variant, index|
      query = row["query_#{variant}"]
      uri = URI("http://127.0.0.1:#{port}/api/v1/search?#{URI.encode_www_form(search: query, summary: 'compact')}")
      response = Net::HTTP.get_response(uri)
      raise "#{query}: #{response.code} #{response.body[0, 300]}" unless response.code == "200"
      packages = JSON.parse(response.body)["packages"].first(10).map { [_1["uuid"], _1["url"].split("/").last.downcase] }
      targets = grades[id][index].split(",") - ["-"]
      expected = targets.filter_map { identities[_1] }
      window = row["intent"] == "identity" ? packages.first(1) : packages.first(5)
      hit = window.any? { |uuid, slug| expected.include?(uuid) || (targets - identities.keys).include?(slug) }
      key = "#{splits[id]}:#{row['intent']}"
      tally[key][0] += hit ? 1 : 0
      tally[key][1] += 1
      misses << "#{id}#{variant}" if !hit && splits[id] == "heldout"
      rows["#{id}#{variant}"] = packages.map(&:last) if splits[id] == "heldout" && %w[task symbol alternatives].include?(row["intent"])
    end
  end
  { config: config, tally: tally.sort.to_h, heldout_misses: misses, heldout_top10: rows }
end
puts JSON.generate(results)
