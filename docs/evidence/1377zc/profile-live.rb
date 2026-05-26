require "json"

db = Package.connection
timed = ->(&block) do
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  value = block.call
  {ms: (1000 * (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)).round(3), value: value}
end
Package.transaction do
  db.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
  db.execute("SET LOCAL statement_timeout = '15s'")
  scope = Package.where.not(uuid: nil)
  %w[Time Plot Array Matrix].each do |query|
    ranked = PackageSearch.call(scope, query, shallow: false, sorted: false)
    members = ranked.except(:select, :order)
    terms = "plainto_tsquery('english', #{db.quote(query.downcase)})"
    membership = timed.call do
      db.select_value("SELECT count(*) FROM packages WHERE #{PackageSearch::VECTOR} @@ #{terms}")
    end
    counts = timed.call { members.count }
    rank = timed.call { ranked.limit(20).to_a }
    excerpts = timed.call { EvidencePassage.for_results(rank[:value]).size }
    puts({query: query, text_membership: membership, candidate_count: counts,
          row_rank: rank.merge(value: rank[:value].size), excerpt_loading: excerpts}.to_json)
  end
end
