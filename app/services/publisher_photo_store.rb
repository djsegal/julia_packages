require "fileutils"
require "digest"
require "json"

# One private, disposable directory per host. Only public image data and the
# origin's validators go on disk. A request never scans the full directory.
class PublisherPhotoStore
  RETENTION = 7.days.to_i
  MAX_BUCKET = 1.megabyte
  BLOCK = 4096

  def initialize(root = Rails.root.join("tmp/publisher-photos-v1"), budget: MAX_BUCKET)
    @root = root
    @budget = budget
  end

  def synchronize(key)
    dir = File.dirname(path(key))
    FileUtils.mkdir_p(dir, mode: 0o700)
    File.open(File.join(dir, ".lock"), File::RDWR | File::CREAT, 0o600) do |f|
      f.flock(File::LOCK_EX)
      yield
    end
  end

  def read(key)
    file = path(key)
    return unless File.file?(file)
    first, body = File.binread(file, PublisherPhoto::MAX_BYTES + BLOCK + 1).split("\n", 2)
    return unless first && first.bytesize < BLOCK && body
    data = JSON.parse(first, symbolize_names: true)
    return unless data.is_a?(Hash) && data.delete(:key) == key && data[:until].is_a?(Integer)
    expires = data.delete(:expires)
    unless expires.is_a?(Integer) && expires > Time.now.to_i
      delete(key)
      return
    end
    return { until: data[:until] } if body.empty? && !data.key?(:digest)
    return unless data[:checked].is_a?(Integer) && data[:type] && data[:type] == PublisherPhoto.image_type(body)
    return unless data[:digest] == Digest::SHA256.hexdigest(body)
    data.merge(body: body)
  rescue JSON::ParserError, TypeError, ArgumentError, Errno::ENOENT
    nil
  end

  def write(key, data, expires_in:)
    file = path(key)
    dir = File.dirname(file)
    FileUtils.mkdir_p(dir, mode: 0o700)
    header = data.except(:body).merge(key: key, expires: Time.now.to_i + [expires_in, RETENTION].min)
    raw = JSON.generate(header).b << "\n"
    return delete(key) if raw.bytesize > BLOCK
    raw << data.fetch(:body, "".b)
    return delete(key) if cost(raw.bytesize) > @budget
    prune(dir, file, @budget - cost(raw.bytesize))
    File.atomic_write(file, dir) { |io| io.binmode.write(raw) }
    true
  end

  def delete(key)
    File.unlink(path(key))
  rescue Errno::ENOENT
    false
  end

  private

  def path(key)
    id = Digest::SHA256.hexdigest(key)
    File.join(@root, id[0, 2], "#{id}.photo")
  end

  def cost(bytes)
    ((bytes + BLOCK - 1) / BLOCK) * BLOCK
  end

  def prune(dir, current, remaining)
    oldest = Time.now.to_i - RETENTION
    files = Dir.glob(File.join(dir, "*.photo")).filter_map do |file|
      next if file == current
      stat = File.stat(file)
      [stat.mtime.to_i, file, cost(stat.size)]
    rescue Errno::ENOENT
      nil
    end
    files.sort.reverse_each do |mtime, file, size|
      if mtime <= oldest || size > remaining
        FileUtils.rm_f(file)
      else
        remaining -= size
      end
    end
  end
end
