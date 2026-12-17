# Saved IDs and comparison choices stay in the browser. Serve the same public index for everyone.
class PackageToolsController < ApplicationController
  TITLES = { "saved" => "Saved packages", "compare" => "Compare packages", "charts" => "Catalog charts" }.freeze

  def show
    @section = request.path_parameters.fetch(:section)
    @title = TITLES.fetch(@section)
    @fields = package_fields_path(@section == "charts" ? "charts" : "library")
  end

  def fields
    key = request.path_parameters.fetch(:kind)
    snapshot = CatalogCacheVersion.receipt["catalog_sha256"]
    source = Rails.configuration.x.package_browser
    if defined?(BrowserRows) && source.is_a?(BrowserRows) && snapshot &&
       Package.connection_pool.internal_metadata[CatalogImport::SNAPSHOT_KEY] == snapshot
      bytes = source.website_data(snapshot, key)
    end
    bytes ||= public_records(snapshot, key)
    response.headers["Vary"] = "Accept-Encoding"
    response.headers["Cache-Control"] = "private, no-cache"
    compressed = request.accept_encoding.to_s.split(",").any? { |part| accepts_gzip?(part) }
    return unless stale?(etag: [Digest::SHA256.hexdigest(bytes), compressed])

    if compressed
      response.headers["Content-Encoding"] = "gzip"
      send_data bytes, type: "application/json", disposition: "inline"
    else
      render body: Zlib.gunzip(bytes), content_type: "application/json"
    end
  end

  private

  def accepts_gzip?(part)
    coding, *options = part.strip.downcase.split(/\s*;\s*/)
    return false unless coding == "gzip"

    weight = options.find { |option| option.start_with?("q=") }
    weight.nil? || weight.delete_prefix("q=").to_f.positive?
  end

  def public_records(snapshot, key)
    # A standalone Rails checkout can browse without a prepared index or any desktop files.
    columns = %w[packages.uuid packages.name packages.slug users.name packages.stars packages.repository_url]
    columns.push("packages.description", Arel.sql("packages.catalog_metadata->>'latest_version'")) unless key == "charts"
    rows = Package.joins(:user).where.not(uuid: nil).reorder(nil).pluck(*columns).map do |id, name, slug, owner, stars, repo, description, version|
      { id: id, name: name, path: "/p/#{slug}", by: owner, stars: stars, repo: repo,
        about: description, version: version }.compact
    end
    Zlib.gzip(JSON.generate(rows: rows, snapshot: snapshot, date: catalog_loaded_at&.to_date))
  end
end
