class CatalogCacheVersion
  RECEIPTS = %w[catalog-refresh.json passage-refresh.json publisher-readme-refresh.json].freeze

  def self.read
    data = ENV.fetch("JULIAPACKAGES_DATA", "${JULIAPACKAGES_DATA}")
    receipts = Pathname.new(data).join("maintenance")
    snapshot = JSON.parse(receipts.join(RECEIPTS.first).read)["catalog_sha256"]
    return unless snapshot.is_a?(String) && snapshot.match?(/\A[a-f0-9]{64}\z/)

    stamps = RECEIPTS.map do |name|
      version = receipts.join(name)
      version.stat.mtime.to_r.to_s if version.file?
    end
    [snapshot, *stamps]
  rescue Errno::ENOENT, JSON::ParserError
    nil
  end
end
