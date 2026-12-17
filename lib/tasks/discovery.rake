namespace :catalog do
  desc "Prepare discovery pages for the published catalog and its local database"
  task prepare_discovery: :environment do
    expected = ENV.fetch("JULIAPACKAGES_DISCOVERY_SNAPSHOT")
    abort "Discovery data root differs" unless CatalogCacheVersion.data_root.realpath == Pathname.new(ENV.fetch("JULIAPACKAGES_DISCOVERY_ROOT")).realpath
    receipt = CatalogCacheVersion.data_root.join("maintenance/catalog-refresh.json")
    publication = JSON.parse(receipt.read)
    abort "Discovery snapshot changed" unless publication.fetch("catalog_sha256") == expected

    loaded = publication.fetch("loaded_at")
    digest = DiscoverySignals.new(catalog_revision: expected, catalog_loaded_at: loaded).precompute_landing!
    abort "Discovery publication changed" unless JSON.parse(receipt.read).values_at("catalog_sha256", "loaded_at") == [expected, loaded]

    puts({ snapshot: expected, loaded_at: loaded, sha256: digest }.to_json)
  end
end
