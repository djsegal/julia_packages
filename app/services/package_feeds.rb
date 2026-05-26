class PackageFeeds
  def self.read(snapshot, uuid)
    return unless snapshot.to_s.match?(/\A[a-f0-9]{64}\z/) && PackageSearch::UUID.match?(uuid.to_s)

    directory = Pathname.new(ENV.fetch("JULIAPACKAGES_DATA", "${JULIAPACKAGES_DATA}"))
      .join("snapshots", snapshot, "package-feeds")
    return unless directory.directory?

    shard = directory.join("#{uuid.first(3)}.json")
    shard.file? ? JSON.parse(shard.read).fetch(uuid, {}) : {}
  end
end
