require "test_helper"

class PublisherPhotoTest < ActiveSupport::TestCase
  class Origin
    attr_reader :checks
    attr_accessor :value
    def initialize
      @checks = []
      @value = "first"
    end

    def retrieve(login, previous)
      @checks << [login, previous&.dig(:body)]
      raise PublisherPhoto::Unavailable if value == :outage
      return :gone if value == :gone

      { body: value, max_age: 300, can_use_offline: true }
    end
  end

  setup do
    @store = ActiveSupport::Cache::MemoryStore.new
    @origin = Origin.new
  end

  def read(at, login = "JuliaLang")
    PublisherPhoto.fetch(login, store: @store, origin: @origin, now: at) { login != "Unknown" }
  end

  test "a second visitor reuses the first result and an update appears on demand" do
    assert_equal "miss", read(0)[:state]
    @origin.value = "replacement"
    assert_equal "first", read(299)[:body]
    assert_equal 1, @origin.checks.size
    assert_equal "replacement", read(300)[:body]
    assert_equal [["JuliaLang", nil], ["JuliaLang", "first"]], @origin.checks
    assert_equal "hit", read(301)[:state]
    assert_equal "miss", read(6.months.to_i)[:state]
  end

  test "outages back off and expire while a removal discards the old image immediately" do
    read(0)
    @origin.value = :outage
    assert_equal "first", read(305)[:body]
    assert_equal "first", read(330)[:body]
    assert_equal 2, @origin.checks.size
    assert_nil read(87000)
    @origin.value = "new"
    assert_equal "new", read(87070)[:body]
    @origin.value = :gone
    assert_nil read(87400)
    assert_nil read(87401)
    assert_equal 5, @origin.checks.size
  end

  test "simultaneous cold requests share one origin read" do
    copies = 8.times.map { Thread.new { read(20) } }.map(&:value)
    assert_equal 1, @origin.checks.size
    assert_equal ["first"], copies.map { |photo| photo[:body] }.uniq
  end

  test "missing and invalid identities never fetch anything" do
    ["Unknown", "a/b", "http://example.org", "A"*40, "%", "Δ"].each { |handle| assert_nil read(0, handle) }
    assert_empty @origin.checks
  end

  test "reject markup, truncated data and oversized responses" do
    ["", "<svg>" + "x"*100, "\x89PNG\r\n\x1a\n".b + "x"*100, "\xff\xd8\xff".b + "x"*300000 + "\xff\xd9".b].each do |data|
      assert_nil PublisherPhoto.image_type(data)
    end
  end

  test "an upstream default avatar can be 420 pixels even for a 128-pixel request" do
    head = "\x89PNG\r\n\x1a\n".b + [13].pack("N") + "IHDR"
    tail = "x"*64 + "IEND\xaeB\x60\x82".b
    assert_equal "image/png", PublisherPhoto.image_type(head + [420, 420].pack("NN") + tail)
    assert_nil PublisherPhoto.image_type(head + [5000, 5000].pack("NN") + tail)
  end

  test "conditional revalidation uses only the canonical avatar host and current account path" do
    origin = Class.new(PublisherPhoto)
    requests = []
    replies = []
    origin.define_singleton_method(:request) do |*args|
      requests << args
      replies.shift
    end
    moved = Net::HTTPFound.new("1.1", "302", "Found")
    moved["location"] = "https://avatars.githubusercontent.com/u/123?s=128&v=4"
    same = Net::HTTPNotModified.new("1.1", "304", "Not Modified")
    same["cache-control"] = "max-age=300"
    replies.push([moved, ""], [same, ""])
    old = { body: "old", path: "/u/123?s=128&v=4", validator: '"v1"' }
    assert origin.retrieve("JuliaLang", old)[:validated]
    assert_equal ["avatars.githubusercontent.com", old[:path], old[:validator]], requests.last
    moved["location"] = "https://avatars.githubusercontent.com/u/999?s=128&v=4"
    replies.push([moved, ""], [same, ""])
    assert_raises(PublisherPhoto::Unavailable) { origin.retrieve("JuliaLang", old) }
    assert_nil requests.last[2]
    moved["location"] = "https://example.org/u/123?s=128&v=4"
    replies.push([moved, ""])
    assert_raises(PublisherPhoto::Unavailable) { origin.retrieve("JuliaLang", old) }
    assert_equal 5, requests.size
  end

def stored_image
    data = Rails.root.join("public/julia.png").binread
    { body: data, type: "image/png", digest: Digest::SHA256.hexdigest(data),
      max_age: 300, can_use_offline: true, checked: Time.now.to_i, until: Time.now.to_i + 300 }
  end

  test "independent workers coalesce a cold image and reuse disk after restart" do
    Dir.mktmpdir do |dir|
      image = stored_image
      requests = Queue.new
      source = Object.new
      source.define_singleton_method(:retrieve) { |login, _old| requests << login; image }
      open_image = lambda do
        PublisherPhoto.fetch("JuliaLang", store: PublisherPhotoStore.new(dir), origin: source) { true }
      end
      copies = Array.new(8) { Thread.new { open_image.call } }.map(&:value)
      assert_equal 1, requests.length
      assert_equal 7, copies.count { |record| record[:state] == "hit" }
      assert_equal image[:body], open_image.call[:body]
      assert_equal 1, requests.length
      file = Dir.glob(File.join(dir, "*/*.photo")).sole
      File.binwrite(file, File.binread(file).chop)
      assert_equal "miss", open_image.call[:state]
      assert_equal 2, requests.length
      File.binwrite(file, "bad record\nnot a photo")
      assert_equal "miss", open_image.call[:state]
      assert_equal 3, requests.length
      assert_nil PublisherPhoto.fetch("JuliaLang", store: PublisherPhotoStore.new(dir), origin: source, hidden: Set["julialang"]) { true }
      assert_empty Dir.glob(File.join(dir, "*/*.photo"))
      assert_equal 3, requests.length
    end
  end

  test "a full bucket evicts only its oldest entries and honors disk expiration" do
    Dir.mktmpdir do |dir|
      data = stored_image
      budget = ((data[:body].bytesize + 500 + 4095) / 4096) * 4096
      store = PublisherPhotoStore.new(dir, budget: budget)
      a, b = (1..1000).map(&:to_s).group_by { |key| Digest::SHA256.hexdigest(key)[0,2] }.values.find { |keys| keys.size > 1 }
      store.write(a, data, expires_in: 60)
      assert_equal data[:body], store.read(a)[:body]
      store.write(b, data, expires_in: 60)
      assert_nil store.read(a)
      assert_equal data[:body], store.read(b)[:body]
      assert_equal 1, Dir.glob(File.join(dir,"*/*.photo")).size
      travel 61.seconds do
        assert_nil store.read(b)
        assert_empty Dir.glob(File.join(dir,"*/*.photo"))
      end
    end
  end

  test "a no-store response never lands on disk and a removed account loses its old bytes" do
    Dir.mktmpdir do |dir|
      store = PublisherPhotoStore.new(dir)
      image = stored_image
      source = Object.new
      reply = image
      source.define_singleton_method(:retrieve) { |*| reply }
      load = ->(time) { PublisherPhoto.fetch("JuliaLang", store: store, origin: source, now: time) { true } }
      assert_equal "miss", load.call(0)[:state]
      reply = image.merge(max_age: nil)
      assert_equal 300, load.call(300)[:until]
      assert_empty Dir.glob(File.join(dir,"*/*.photo"))
      reply = image
      assert_equal "miss", load.call(301)[:state]
      reply = :gone
      assert_nil load.call(601)
      assert_nil load.call(602)
      assert_nil store.read("publisher-photo-v1/JuliaLang")[:body]
    end
  end

  test "a switched account never receives the previous portrait during a failure" do
    origin = Class.new(PublisherPhoto)
    moved = Net::HTTPFound.new("1.1", "302", "Found")
    moved["location"] = "https://avatars.githubusercontent.com/u/999?s=128&v=4"
    origin.define_singleton_method(:request) do |host, *|
      raise Timeout::Error if host == "avatars.githubusercontent.com"
      [moved, ""]
    end
    image = stored_image.merge(until: 0, path: "/u/123?s=128&v=4")
    @store.write("publisher-photo-v1/JuliaLang", image)
    assert_nil PublisherPhoto.fetch("JuliaLang", store: @store, origin: origin) { true }
    assert_nil @store.read("publisher-photo-v1/JuliaLang")[:body]
  end
end
