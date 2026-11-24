require "digest"
require "rack/conditional_get"

class SnapshotResponseCache
  PATHS = %w[/sitemap.xml /sitemap.xml.gz /api/v1/topics].freeze
  HEADERS_TO_REGENERATE = %w[set-cookie x-request-id x-runtime server-timing].freeze

  def initialize(app)
    @app = app
    @conditional = Rack::ConditionalGet.new(method(:response))
  end

  def call(env)
    if env["REQUEST_METHOD"] == "GET" && PATHS.include?(env["PATH_INFO"]) &&
        env["QUERY_STRING"].to_s.empty? && env["HTTP_AUTHORIZATION"].blank? &&
        env["SCRIPT_NAME"].blank?
      @conditional.call(env)
    else
      @app.call(env)
    end
  end

  private

  def response(env)
    version = CatalogCacheVersion.read
    return @app.call(env) unless version

    key = ["snapshot-response", *version, env["PATH_INFO"], env["HTTP_ACCEPT"], env["HTTP_X_REQUESTED_WITH"]]
    if (cached = Rails.cache.read(key))
      headers, contents = cached
      return [200, headers.dup, [contents]]
    end

    status, headers, body = @app.call(env)
    return [status, headers, body] unless status == 200

    begin
      contents = +""
      body.each { |part| contents << part }
    ensure
      body.close if body.respond_to?(:close)
    end
    headers = headers.merge(
      "etag" => %("#{Digest::SHA256.hexdigest(version.first + contents)}"),
      "cache-control" => "private, max-age=0, must-revalidate"
    )
    Rails.cache.write(key, [headers.except(*HEADERS_TO_REGENERATE), contents], expires_in: 5.minutes)
    [status, headers, [contents]]
  end
end
