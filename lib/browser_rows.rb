# A private preview is optional. A stale or missing row leaves Rails search untouched.
require "digest"
require "json"
require "zlib"

class BrowserRows
  def initialize(folder)
    @root = folder.join("private")
    @index = load_index
    @cache = {}
    @lock = Mutex.new
  end

  def fetch(snapshot, uuid)
    return unless snapshot && snapshot == @index["snapshot"]
    return unless uuid.is_a?(String) && uuid.match?(/\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z/)

    key = uuid[0, 2]
    cards = @lock.synchronize { @cache[key] ||= load_shard(key) }
    row = cards[uuid]
    row if row.is_a?(Hash) && row["id"] == uuid
  end

  # Use only the verified images explicitly included in this local catalog.
  def portrait(snapshot, login)
    return unless snapshot && snapshot == @index["snapshot"] && login.match?(/\A[a-zA-Z0-9_-]{1,39}\z/)
    key = login.downcase
    extension, expected = @index.dig("photos", key)
    type = { "jpg" => "image/jpeg", "png" => "image/png", "webp" => "image/webp" }[extension]
    return unless type && expected

    file = @root.parent.join("web", "photos", "#{key}.#{extension}")
    return unless file.realpath == file && file.size <= 256 * 1024

    body = file.binread
    { body: body, type: type, digest: expected, until: 0 } if Digest::SHA256.hexdigest(body) == expected
  rescue SystemCallError
    nil
  end

  def name_index?(snapshot)
    return false unless snapshot && snapshot == @index["snapshot"]
    index = @lock.synchronize { @names ||= load_shard("names") }
    index["matches"].is_a?(Hash) && index["ids"].is_a?(Array)
  end

  # Integer positions keep the search index compact, even for one-letter queries.
  # Only send the visible rows to PostgreSQL and the page.
  def matches(snapshot, query)
    return unless snapshot && snapshot == @index["snapshot"]
    key = query.unicode_normalize(:nfkd).gsub(/[\u0300-\u036f]/, "").downcase.delete_suffix(".jl")
    index = @lock.synchronize { @names ||= load_shard("names") }
    record = index.dig("matches", key)
    return unless record.is_a?(Array) && record.size == 2

    count, positions = record
    ids = index["ids"]
    return unless ids.is_a?(Array) && positions.is_a?(Array) && count.is_a?(Integer) && count.between?(1, positions.size)
    return unless positions.all? { |i| i.is_a?(Integer) && i.between?(0, ids.length - 1) }

    [count, positions.map { |i| ids[i] }]
  end

  # These two indexes contain display fields only. Do not serve raw shards or accept file names.
  def website_data(snapshot, section)
    return unless snapshot && snapshot == @index["snapshot"]
    return unless %w[charts library].include?(section)

    @lock.synchronize { @cache[section] ||= checked_bytes(section) }
  end

  private

  def load_index
    file = @root.join("cards.json")
    return {} unless file.realpath == file

    value = JSON.parse(file.binread)
    value.is_a?(Hash) && value["files"].is_a?(Hash) ? value : {}
  rescue SystemCallError, JSON::ParserError
    {}
  end

  def checked_bytes(key)
    expected = @index["files"][key] || @index.dig("extra", key)
    return unless expected

    file = @root.join("#{key}.json.gz")
    return unless file.realpath == file

    bytes = file.binread
    bytes if Digest::SHA256.hexdigest(bytes) == expected
  rescue SystemCallError
    nil
  end

  def load_shard(key)
    bytes = checked_bytes(key)
    return {} unless bytes

    cards = JSON.parse(Zlib.gunzip(bytes))
    cards.is_a?(Hash) ? cards : {}
  rescue SystemCallError, JSON::ParserError, Zlib::Error
    {}
  end
end
