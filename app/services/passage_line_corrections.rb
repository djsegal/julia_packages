# Older extractors counted form feeds and record separators as line breaks.
# A corrected range can occupy another excerpt's old URL. Use versioned IDs
# for both fresh imports and upgrades, and keep the original URLs reserved.
module PassageLineCorrections
  FILES = {}
  ALIASES = {}
  COORDINATES = Set.new
  Rule = Data.define(:previous_id, :previous_versioned_id, :original_sha, :id, :locator, :replacement) do
    # Compare against the publisher in the reviewed file URL, never the incoming URL.
    def publisher_mirror?(url)
      repository = locator.fetch("source")[%r{\A(https://github\.com/[\w.-]+/[\w.-]+)/blob/}, 1]
      repository && url == "#{repository}.git"
    end

    def original_mirror?(row)
      row["source_scope"] == "exact_local_archive" && row["commit"].nil? &&
        row["archive_source"].nil? && publisher_mirror?(row["source"])
    end

    def accepts_source?(row, versioned_id)
      return true if versioned_id == previous_versioned_id && original_mirror?(row)
      if publisher_mirror?(row["archive_source"])
        return locator.except("archive_source").all? { |key, value| row[key] == value }
      end

      [nil, locator["archive_source"], locator["source"]].include?(row["source"]) &&
        [nil, locator["commit"]].include?(row["commit"]) &&
        [nil, locator["archive_source"]].include?(row["archive_source"])
    end
  end

  Rails.root.join("config/passage_lines.jsonl").each_line do |line|
    file = JSON.parse(line)
    ranges = file.delete("lines")
    rules = (FILES[file.fetch("blob")] ||= {})
    ranges.each do |kind, first, last, original_sha, start, finish, replacement|
      prefix = file.values_at("uuid", "registry", "tree", "blob") + [kind, file.fetch("path")]
      old = [*prefix, first, last]
      legacy = Digest::SHA256.hexdigest(old.to_json)
      previous = Digest::SHA256.hexdigest([*old, file.fetch("version")].to_json)
      id = Digest::SHA256.hexdigest([*prefix, start, finish, file.fetch("version")].to_json)
      sha = replacement ? Digest::SHA256.hexdigest(replacement) : original_sha
      locator = file.slice("commit", "archive_source").merge(
        "first_line" => start, "last_line" => finish, "sha256" => sha,
        "source" => "#{file.fetch('source')}#L#{start}-L#{finish}", "source_scope" => "exact_release_locator")
      rule = Rule.new(legacy, previous, original_sha, id, locator.freeze, replacement)
      raise "Duplicate passage correction" if ALIASES.key?(legacy) || rules.key?([previous, original_sha]) || rules.key?([id, sha])

      COORDINATES.merge([previous, id])
      ALIASES[legacy] = id
      rules[[previous, original_sha]] = rules[[id, sha]] = rule
    end
  end
  raise "Conflicting passage aliases" if ALIASES.values.uniq.size != ALIASES.size || ALIASES.keys.intersect?(ALIASES.values)

  FILES.each_value(&:freeze)
  FILES.freeze
  ALIASES.freeze
  COORDINATES.freeze

  def self.upgrade(connection, eligibility, corrections)
    return 0 if corrections.empty?

    eligible = connection.select_values("#{eligibility} SELECT id FROM eligible").to_set
    changed = 0
    EvidencePassage.where(id: corrections.keys).lock.each do |old|
      rule = corrections.fetch(old.id)
      next unless eligible.include?(rule.id)

      identity = [old.package_uuid, old.locator["registry"], old.tree, old.locator["blob"], old.kind,
                  *old.locator.values_at("path", "first_line", "last_line", "version")]
      next unless Digest::SHA256.hexdigest(identity.to_json) == rule.previous_versioned_id

      unless old.locator["sha256"] == rule.original_sha && Digest::SHA256.hexdigest(old.excerpt) == rule.original_sha &&
             ((old.locator["source"] == rule.locator["archive_source"] && old.locator["commit"].nil?) ||
              rule.original_mirror?(old.locator))
        raise "Conflicting original passage #{old.id}"
      end
      saved = old.update_columns(id: rule.id, locator: old.locator.merge(rule.locator), excerpt: rule.replacement || old.excerpt)
      raise "Passage moved during import" unless saved

      changed += 1
    end
    changed
  end
end
