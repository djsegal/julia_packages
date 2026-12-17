# A viewer requests a public image. No upload, session, visit or background job.
class PublisherPhotosController < ActionController::Base
  skip_before_action :track_ahoy_visit

  def show
    login = params.fetch(:login)
    photo = if ENV["JULIAPACKAGES_READ_ONLY"] == "1"
      preview_photo(login)
    else
      PublisherPhoto.fetch(login) { verified_publisher?(login) }
    end
    response.set_header("X-Content-Type-Options", "nosniff")
    response.set_header("Cross-Origin-Resource-Policy", "same-origin")
    response.set_header("Content-Security-Policy", "default-src 'none'")
    response.set_header("Referrer-Policy", "no-referrer")
    unless photo
      response.set_header("Cache-Control", "private, no-store")
      return head :not_found
    end

    # A conditional browser request still passes through origin revalidation.
    remaining = [photo[:until] - Time.now.to_i, 0].max
    policy = photo[:can_use_offline] ? "stale-if-error=#{PublisherPhoto::GRACE - remaining}" : "must-revalidate"
    response.set_header("Cache-Control", remaining.positive? ? "public, max-age=#{remaining}, #{policy}" : "private, no-store")
    response.set_header("X-Photo-Cache", photo[:state]) if ENV["JULIAPACKAGES_PHOTO_QA"] == "1"
    if stale?(etag: photo[:digest], public: remaining.positive?)
      send_data photo[:body], type: photo[:type], disposition: "inline"
    end
  end

  private

  def preview_photo(login)
    return if PublisherPhoto::HIDDEN.include?(login.downcase)

    source = Rails.configuration.x.package_browser
    return unless defined?(BrowserRows) && source.is_a?(BrowserRows)

    snapshot = CatalogCacheVersion.receipt["catalog_sha256"]
    return unless snapshot && Package.connection_pool.internal_metadata[CatalogImport::SNAPSHOT_KEY] == snapshot

    source.portrait(snapshot, login)
  end

  def verified_publisher?(login)
    return true if request.env["juliapackages.photo_login"] == login

    user = User.find_by(name: login)
    return false unless user

    user.packages.where.not(uuid: nil).pluck(:repository_url, :github_url).any? do |repo, github|
      user.namespace_url(repo || github) == "https://github.com/#{login}"
    end
  end
end
