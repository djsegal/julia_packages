require "digest"
require "tempfile"

class CatalogReadmeCache
  DIRECTORIES = %w[github-readmes github-projects github-code-projects reviewed-publisher-readmes reviewed-release-readmes release-readmes].freeze
  GITHUB_SOURCE = %r{\Ahttps://github\.com/([\w.-]+/[\w.-]+)/blob/([a-f0-9]{40}(?:[a-f0-9]{24})?)/((?:[\w.-]+/)*)(?i:README\.md)\z}
  SHA1_OID = /\A[a-f0-9]{40}\z/
  SHA256_OID = /\A[a-f0-9]{64}\z/
  UUID = /\A[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}\z/

  def initialize(root)
    @raw = File.join(root, "raw")
  end

  def keys(uuid, evidence)
    oid, source, revision = evidence.values_at("oid", "source", "revision")
    return [] unless SHA1_OID.match?(oid) || (evidence["source_kind"] != "release_tree" && SHA256_OID.match?(oid))

    paths = [File.join(@raw, "reviewed-publisher-readmes", "#{oid}.json")]
    if evidence["source_kind"] == "release_tree"
      registry = evidence["registry"]
      if UUID.match?(uuid) && UUID.match?(registry) && SHA1_OID.match?(revision)
        %w[reviewed-release-readmes release-readmes].each do |directory|
          paths << File.join(@raw, directory, "#{uuid}-#{registry}-#{revision}.json")
        end
      end
    elsif (match = GITHUB_SOURCE.match(source)) && revision == match[2] && revision.length == oid.length
      repo, commit, prefix = match.captures
      paths << hashed_path("github-readmes", "#{repo}@#{commit}") if prefix.empty?
      location = [repo.downcase, prefix.delete_suffix("/").presence].compact.join("/")
      paths << hashed_path("github-projects", location) << hashed_path("github-code-projects", location)
    end
    paths
  end

  def each_fallback(targets)
    paths = Dir.glob(DIRECTORIES.map { |directory| File.join(@raw, directory, "*.json") })
    return if paths.empty?

    signature = inventory_signature(paths)
    previous = read_misses
    missing = signature == previous["inventory"] ? previous.fetch("missing", []) : []
    pending = (targets.keys - missing).to_set
    return if pending.empty?

    paths.each do |path|
      break if pending.empty?

      blob = read(path, pending)
      next unless blob

      yield(*blob)
      pending.delete(blob.first)
    end
    Tempfile.create(["readme-misses", ".json"], @raw) do |file|
      file.write(JSON.generate(inventory: signature, missing: (missing + pending.to_a).uniq))
      file.close
      File.rename(file.path, misses_path)
    end
  end

  def read(path, targets, expected: nil)
    record = JSON.parse(File.read(path))
    return unless record.is_a?(Hash)

    forge = record["forge"]
    blob = (forge["readme"] if forge.is_a?(Hash)) || (record if record["status"] == "observed")
    return unless blob.is_a?(Hash)

    oid, raw = blob.values_at("oid", "text")
    return unless (!expected || expected == oid) && targets.include?(oid) && raw.is_a?(String)
    return unless self.class.verified_blob?(oid, raw)

    [oid, raw]
  rescue Errno::ENOENT, JSON::ParserError
    nil
  end

  def self.verified_blob?(oid, raw)
    return false unless raw.is_a?(String)

    digest = case oid
    when SHA1_OID then Digest::SHA1
    when SHA256_OID then Digest::SHA256
    end
    digest && digest.hexdigest("blob #{raw.bytesize}\0".b + raw.b) == oid
  end

  private

  def misses_path
    File.join(@raw, "catalog-readme-misses.json")
  end

  def read_misses
    record = JSON.parse(File.read(misses_path))
    record.is_a?(Hash) && record["missing"].is_a?(Array) ? record : {}
  rescue Errno::ENOENT, JSON::ParserError
    {}
  end

  def inventory_signature(paths)
    digest = Digest::SHA256.new
    paths.each do |path|
      stat = File.stat(path)
      digest.update([path, stat.ino, stat.size, stat.mtime.to_i, stat.mtime.nsec,
                     stat.ctime.to_i, stat.ctime.nsec].join("\0") + "\n")
    rescue Errno::ENOENT
      digest.update(path + "\0missing\n")
    end
    digest.hexdigest
  end

  def hashed_path(directory, key)
    File.join(@raw, directory, "#{Digest::SHA256.hexdigest(key)}.json")
  end
end
