module BrowserHelper
  PACKAGE_SECTIONS = JSON.parse(Rails.root.join("config/package_sections.json").read).freeze

  def package_browser_card(package)
    return unless controller_name == "packages" && action_name == "index"
    store = Rails.configuration.x.package_browser
    return unless defined?(BrowserRows) && store.is_a?(BrowserRows)

    return unless package.uuid && !package.julia_runtime? && !package.fixture_excluded? && !package.unresolved_source?
    return if package.matched_source_claim(params[:s] || params[:search]) || package.registry_deprecations.any?
    return if params[:depth] == "deep" || @excluded_identities.present?

    snapshot = (@card_receipt ||= CatalogCacheVersion.receipt)["catalog_sha256"]
    return unless snapshot && (@browser_pin ||= Package.connection_pool.internal_metadata[CatalogImport::SNAPSHOT_KEY]) == snapshot

    item = store.fetch(snapshot, package.uuid)
    return unless item && item["name"] == package.name && item["version"] == package.catalog_metadata["latest_version"].presence

    item.merge("path" => pkg_path(package), "ownerPath" => usr_path(package.user))
  end
end
