class PackageFeeds
  class Invalid < StandardError; end

  def self.read(snapshot, uuid)
    new(snapshot).history(uuid)
  end

  def initialize(snapshot)
    return unless snapshot.is_a?(String) && snapshot.match?(/\A[a-f0-9]{64}\z/)

    @snapshot = snapshot
    @root = CatalogCacheVersion.data_root.join("snapshots", snapshot)
  end

  def bytes(name)
    return unless @root && %w[changes.json observations.json].include?(name)

    manifest = metadata("manifest-compact.json") || metadata("manifest.json") || {}
    checked_read(@root.join(name), manifest, "#{name.delete_suffix('.json')}_sha256")
  end

  def rows(name)
    data = bytes(name)
    parse(data, Array) if data
  end

  def history(uuid)
    return unless @root && PackageSearch::UUID.match?(uuid.to_s)

    directory = @root.join("package-feeds")
    full = metadata("manifest.json")
    shards = full&.fetch("package_feeds", {})
    count = metadata("manifest-compact.json")&.fetch("package_feed_shards", nil)
    raise Invalid if full && !shards.is_a?(Hash)
    raise Invalid if count && shards&.size != count
    return unless directory.directory?

    prefix = uuid.first(3)
    path = directory.join("#{prefix}.json")
    return {} if full&.key?("package_feeds") && !shards.key?(prefix)

    data = checked_read(path, shards || {}, prefix)
    return {} unless data

    entry = parse(data, Hash).fetch(uuid, {})
    raise Invalid unless entry.is_a?(Hash) && %w[observations releases].all? { |key| entry.fetch(key, []).is_a?(Array) }

    entry
  end

  private

  def metadata(name)
    path = @root.join(name)
    return unless path.file?

    manifest = parse(path.binread, Hash)
    raise Invalid unless manifest["snapshot"] == @snapshot

    manifest
  rescue SystemCallError
    raise Invalid
  end

  def checked_read(path, manifest, key)
    return unless manifest.key?(key) || path.file?

    data = path.binread
    raise Invalid if manifest.key?(key) && Digest::SHA256.hexdigest(data) != manifest[key]

    data
  rescue SystemCallError
    raise Invalid
  end

  def parse(data, type)
    value = JSON.parse(data)
    raise Invalid unless value.is_a?(type)

    value
  rescue JSON::ParserError
    raise Invalid
  end
end
