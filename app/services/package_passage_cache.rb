require "digest"

class PackagePassageCache
  def self.fetch(kind, scope, query, runtime: nil)
    return yield unless Rails.application.config.action_controller.perform_caching

    snapshot, *stamps = CatalogCacheVersion.read
    return yield unless snapshot

    key = Digest::SHA256.hexdigest([kind, scope.to_sql, query, runtime, *stamps].join("\0"))
    Rails.cache.fetch(["package-passage-candidates", snapshot, key], expires_in: 3.minutes) { yield }
  end
end
