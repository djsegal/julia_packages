class CatalogCacheVersion
  RECEIPTS = %w[catalog-refresh.json passage-refresh.json publisher-readme-refresh.json].freeze

  def self.data_root
    Pathname.new(ENV.fetch("JULIAPACKAGES_DATA") { Rails.root.join("data").to_s })
  end

  class InvalidReceipt < StandardError; end

  def self.receipt
    row = JSON.parse(data_root.join("maintenance", RECEIPTS.first).read)
    raise InvalidReceipt unless row.is_a?(Hash) && %w[loaded_at catalog_sha256 inputs_sha256].any? { |key| row.key?(key) }
    %w[catalog_sha256 inputs_sha256].each do |key|
      next unless row.key?(key)

      raise InvalidReceipt unless row[key].is_a?(String) && row[key].match?(/\A[a-f0-9]{64}\z/)
    end
    if row.key?("loaded_at")
      stamp = row["loaded_at"]
      raise InvalidReceipt unless stamp.is_a?(String) && stamp.match?(/(?:Z|[+-]\d\d:\d\d)\z/)

      Date.iso8601(stamp[0, 10])
      Time.iso8601(stamp)
    end
    row
  rescue Errno::ENOENT
    {}
  rescue JSON::ParserError, ArgumentError, TypeError
    raise InvalidReceipt
  end

  def self.read
    receipts = data_root.join("maintenance")
    snapshot = receipt["catalog_sha256"]
    return unless snapshot.is_a?(String) && snapshot.match?(/\A[a-f0-9]{64}\z/)

    stamps = RECEIPTS.map do |name|
      version = receipts.join(name)
      version.stat.mtime.to_r.to_s if version.file?
    end
    [snapshot, *stamps]
  rescue Errno::ENOENT, InvalidReceipt
    nil
  end
end
