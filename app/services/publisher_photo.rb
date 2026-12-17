require "net/http"
require "digest"
require "timeout"

# Cache only the public representation. Keys never contain viewer information.
class PublisherPhoto
  MAX_BYTES = 256 * 1024
  GRACE = 24 * 60 * 60
  RETRY_IN = 60
  MAX_AGE = 300
  LOCKS = Array.new(64) { Mutex.new }.freeze
  STORE = PublisherPhotoStore.new
  HIDDEN = ENV.fetch("JULIAPACKAGES_HIDDEN_PUBLISHERS", "").downcase.split(",").map(&:strip).to_set.freeze
  Unavailable = Class.new(StandardError)

  def self.fetch(login, store: STORE, now: nil, origin: self, hidden: HIDDEN, &verified)
    return unless /\A[a-zA-Z0-9_-]{1,39}\z/.match?(login)
    key = "publisher-photo-v1/#{login}"
    lookup = proc do
      if hidden.include?(login.downcase)
        store.delete(key)
        next nil
      end
      find_photo(login, key, store, now || Time.now.to_i, origin, &verified)
    end
    if store.is_a?(PublisherPhotoStore)
      store.synchronize(key, &lookup)
    else
      LOCKS[login.hash % LOCKS.size].synchronize(&lookup)
    end
  rescue SystemCallError, IOError
    nil
  end

  def self.find_photo(login, key, store, now, origin)
    old = store.read(key)
    if old && old[:until] > now
      return old.merge(state: "offline", until: now) if old[:offline]
      return old.merge(state: "hit") if old[:body]
      return nil
    end
    unless yield
      store.delete(key) if old
      return nil
    end
    begin
      result = origin.retrieve(login, old)
      if result == :gone
        store.write(key, { until: now + RETRY_IN }, expires_in: RETRY_IN)
        return nil
      end
      ttl = result.fetch(:max_age)
      result = result.merge(until: now + ttl.to_i, checked: now)
      if ttl
        store.write(key, result, expires_in: PublisherPhotoStore::RETENTION)
      else
        store.delete(key)
      end
      result.merge(state: result[:validated] ? "validated" : "miss")
    rescue Unavailable, Timeout::Error, IOError, SocketError, SystemCallError, OpenSSL::SSL::SSLError, Net::HTTPBadResponse
      stale = old && old[:body] && old[:can_use_offline] && now - old[:checked] < GRACE
      if stale
        delay = [RETRY_IN, GRACE - (now - old[:checked])].min
        store.write(key, old.merge(until: now + delay, offline: true), expires_in: GRACE - (now - old[:checked]))
        return old.merge(state: "offline", until: now)
      end
      store.write(key, { until: now + RETRY_IN }, expires_in: RETRY_IN)
      nil
    end
  end

  def self.retrieve(login, previous)
    Timeout.timeout(6) do
      profile, = request("github.com", "/#{login}.png?size=128")
      return :gone if %w[404 410].include?(profile.code)
      raise Unavailable unless %w[301 302 307 308].include?(profile.code)

      # Resolve the current account and permit a single tightly scoped hop.
      path = %r{\Ahttps://avatars\.githubusercontent\.com(/u/[0-9]{1,20}\?s=128(?:&v=[0-9]+)?)\z}.match(profile["location"].to_s)&.[](1)
      raise Unavailable unless path
      same = previous && previous[:path] == path && previous[:body]
      begin
        response, bytes = request("avatars.githubusercontent.com", path, same ? previous[:validator] : nil)
      rescue Unavailable, Timeout::Error, IOError, SocketError, SystemCallError, OpenSSL::SSL::SSLError, Net::HTTPBadResponse
        return :gone if previous && previous[:body] && !same
        raise
      end
      return :gone if previous && previous[:body] && !same && response.code != "200" && response.code != "304"
      return :gone if %w[404 410].include?(response.code)
      cc = response["cache-control"].to_s.downcase
      ttl = [cc[/\bmax-age=(\d+)/, 1].to_i, MAX_AGE].min
      ttl = [ttl - response["age"].to_i, 0].max
      ttl = nil if cc.match?(/\b(private|no-store)\b/)
      ttl = 0 if ttl && cc.include?("no-cache")
      options = { max_age: ttl, can_use_offline: !cc.match?(/\b(no-cache|must-revalidate|proxy-revalidate)\b/) }
      return previous.merge(options).merge(validated: true, offline: false) if response.code == "304" && same
      raise Unavailable unless response.code == "200" && response["content-type"].to_s.start_with?("image/")
      type = image_type(bytes)
      raise Unavailable unless type
      options.merge(path: path, validator: response["etag"], type: type, body: bytes,
                    digest: Digest::SHA256.hexdigest(bytes), validated: false)
    end
  end

  def self.image_type(bytes)
    return unless (60..MAX_BYTES).cover?(bytes.bytesize)
    if bytes.start_with?("\x89PNG\r\n\x1a\n".b) && bytes.end_with?("IEND\xaeB\x60\x82".b)
      return "image/png" if bytes.byteslice(16, 8).unpack("NN").all? { |n| (1..512).cover?(n) }
    elsif bytes.start_with?("\xff\xd8\xff".b) && bytes.end_with?("\xff\xd9".b)
      return "image/jpeg"
    elsif bytes.start_with?("RIFF") && bytes.byteslice(8, 4) == "WEBP" && bytes.unpack1("@4V") == bytes.bytesize - 8
      return "image/webp"
    end
    nil
  end

  def self.request(host, path, validator = nil)
    http = Net::HTTP.new(host, 443, nil)
    http.use_ssl = true
    http.verify_mode = OpenSSL::SSL::VERIFY_PEER
    http.open_timeout = http.read_timeout = http.write_timeout = 2
    http.max_retries = 0
    req = Net::HTTP::Get.new(path, "User-Agent" => "JuliaPackages publisher images", "Accept-Encoding" => "identity")
    req["If-None-Match"] = validator if validator
    buffer = +"".b
    response = http.start do |session|
      session.request(req) do |reply|
        reply.read_body do |chunk|
          raise Unavailable if buffer.bytesize + chunk.bytesize > MAX_BYTES
          buffer << chunk
        end
      end
    end
    [response, buffer]
  end
end
