module CatalogHelper
  def highlight_package_match(text)
    terms = @package_highlight_terms ||= package_query.to_s.sub(/\.jl\z/i, "").scan(/[\p{L}\p{N}_]+/).uniq
    return text if terms.empty?

    pattern = @package_highlight_pattern ||= /(#{Regexp.union(terms.sort_by { |term| -term.length }).source})/i
    safe_join(text.to_s.split(pattern).map.with_index { |part, index| index.odd? ? tag.mark(part) : part })
  end

  def citation_file_url(package, citation)
    fallback = citation["source"]
    return verified_citation_url(package, citation) || fallback if fallback.to_s.end_with?(".git") && !citation.key?("original_commit")
    commit = citation["original_commit"]
    return fallback unless commit&.match?(/\A[a-f0-9]{40}\z/) && citation["uuid"] == package.uuid
    return fallback unless citation["path"].to_s.match?(/\ACITATION\.(?:cff|bib|md)\z/)

    registration = package.catalog_metadata.fetch("registrations", []).find do |entry|
      entry.dig("registry", "uuid") == citation["registry"] && entry["subdir"].blank? &&
        entry.dig("versions", citation["version"], "git-tree-sha1") == citation["tree"]
    end
    repository = registration&.fetch("repository", nil).to_s.delete_suffix(".git")
    return fallback unless repository.match?(%r{\Ahttps://github\.com/[\w.-]+/[\w.-]+\z})

    url = "#{repository}/blob/#{commit}/#{citation["path"]}"
    url == citation["original_file_source"] ? url : fallback
  end

  def topic_source(package, claim)
    return shipped_topic_source(package, claim) if claim["method"] == "reviewed_shipped_purpose"

    source = claim["source"].to_s
    if claim["method"].in?(%w[reviewed_release_purpose exact_current_unregistered_readme_review])
      return claim if source.start_with?("https://", "urn:git:tree:")
    end
    return unless claim["method"] == "astra_evidence_review" && !package.unresolved_source?

    metadata = package.catalog_metadata
    readme = metadata["readme"]
    return unless readme && readme["status"] == "observed" && metadata["readme_source_conflict"].blank?
    return if metadata.dig("label_review", "readme_conflict").present?

    if (citation = current_readme_line(package, claim, readme) || publisher_topic_source(package, claim, readme))
      return citation
    end

    url, _, anchor = source.partition("#")
    return unless url == readme["source"] && claim["revision"] == readme["oid"] &&
      /\A[a-f0-9]{40}(?:[a-f0-9]{24})?\z/.match?(claim["revision"]) && /\AL[1-9]\d*\z/.match?(anchor)

    file = CatalogReadmeCache::GITHUB_SOURCE.match(url)
    return unless (file && file[2] == readme["revision"]) ||
      pinned_topic_readme?(package, claim, readme, anchor.delete_prefix("L"))

    claim.merge("line" => anchor.delete_prefix("L"))
  end

  def source_line_label(lines)
    positions = Array(lines).compact.uniq
    if positions.one?
      "line #{positions.first}"
    elsif positions.any?
      "lines #{positions.join('–')}"
    end
  end

  def archive_observation_label(method)
    case method
    when "verified_exact_tree" then "Verified release source tree"
    when /\Ahttp_(\d{3})\z/ then "Archive request returned HTTP #{Regexp.last_match(1)}"
    when "compressed_size_limit" then "Archive exceeded the compressed size limit"
    when "uncompressed_size_limit" then "Archive exceeded the expanded size limit"
    when "member_limit" then "Archive exceeded the file count limit"
    when "unsupported_member" then "Archive contains an unsupported file entry"
    else
      "Release archive check#{": #{method.to_s.humanize}" if method.present?}"
    end
  end

  private

  def verified_citation_url(package, citation)
    registry, version, tree, path, blob, project = citation.values_at("registry", "version", "tree", "path", "blob", "project_blob")
    return unless registry.present? && version.present? && citation["name"] == package.name
    return if citation.key?("uuid") && citation["uuid"] != package.uuid
    return unless [tree, blob, project].all? { |id| id.to_s.match?(/\A[a-f0-9]{40}\z/) }
    return unless path.to_s.match?(/\ACITATION\.(?:cff|bib|md)\z/)
    return if package.release_identity_conflict(registry, version, tree)

    metadata = package.catalog_metadata
    registrations = metadata.fetch("registrations", []).select { |row| row.dig("registry", "uuid") == registry }
    return unless registrations.one?

    registration = registrations.first
    release = registration.dig("versions", version)
    return unless release && !release["yanked"] && release["git-tree-sha1"] == tree
    return unless registration.values_at("uuid", "name", "repository") == [package.uuid, package.name, citation["source"]]
    return if registration["subdir"].present?

    repository = citation["source"].delete_suffix(".git")
    return unless repository.match?(%r{\Ahttps://github\.com/[\w.-]+/[\w.-]+\z})

    fields = %w[release_fields bare_release_fields].map do |key|
      rows = metadata.fetch(key, []).select { |row| row.values_at("registry", "version", "tree") == [registry, version, tree] }
      return unless rows.one? && rows.first["uuid"] == package.uuid
      return unless rows.first["project"]&.values_at("path", "blob") == ["Project.toml", project]

      rows.first
    end
    indexed, bare = fields
    return unless indexed["source"] == citation["source"] && bare["verification"] == "exact_bare_git_tree"
    return unless bare.values_at("name", "repository") == [package.name, repository] && bare["subdir"].blank?

    commit = bare["commit"]
    return unless commit.to_s.match?(/\A[a-f0-9]{40}\z/) && bare["source"] == "#{repository}/tree/#{commit}"

    url = "#{repository}/blob/#{commit}/#{path}"
    url if fields.all? do |row|
      files = Array(row["citations"]).select { |file| file["path"] == path }
      files.one? && files.first.values_at("blob", "source") == [blob, url]
    end
  end

  # Other forges, escaped subdirectories and README.rst require an exact reviewed locator.
  PINNED_TOPIC_READMES = JSON.parse(Rails.root.join("config/pinned_topic_readmes.json").binread, freeze: true)

  def pinned_topic_readme?(package, claim, readme, line)
    return if claim["evidence"]

    proof = PINNED_TOPIC_READMES[package.uuid]
    return unless proof && proof["name"] == package.name && proof["subdir"] == package.catalog_metadata["subdir"]
    return unless proof["repository"] == package.repository_url.to_s.delete_suffix(".git")
    return unless proof.values_at("source", "commit", "blob") == readme.values_at("source", "revision", "oid")

    proof.fetch("citations").include?([claim["category"], claim["subcategory"], line])
  end

  README_LINE_MOVES = JSON.parse(Rails.root.join("config/readme_line_moves.json").read, freeze: true)

  def current_readme_line(package, claim, readme)
    proof = README_LINE_MOVES[package.uuid]
    return unless proof && package.name == proof["name"] && package.catalog_metadata["subdir"].blank?
    return unless package.repository_url.to_s.delete_suffix(".git") == proof["repository"]
    return unless readme.values_at("revision", "oid", "source") == proof.values_at("commit", "blob", "source")

    fields = %w[category subcategory source revision]
    match = proof.fetch("lines").find { |row| row.values_at(*fields) == claim.values_at(*fields) }
    return unless match

    line = match.fetch("line")
    claim.merge("revision" => readme.fetch("oid"), "line" => line, "source" => "#{readme.fetch('source')}#L#{line}")
  end

  PUBLISHER_TOPICS = JSON.parse(Rails.root.join("config/publisher_topic_sources.json").read).freeze

  def publisher_topic_source(package, claim, readme)
    proof = PUBLISHER_TOPICS[package.uuid]
    return unless proof && package.name == proof["name"] && !package.registered?
    metadata = package.catalog_metadata
    return if metadata["subdir"].present? || metadata["source_authority"].present?
    repository = proof.fetch("repository")
    commit = proof.fetch("commit")
    return unless package.repository_url == repository && metadata["publisher_repository"] == repository
    return unless metadata.dig("forge", "defaultBranchRef", "target", "oid") == commit
    return unless readme.values_at("revision", "oid", "source") ==
      [commit, proof.fetch("readme_blob"), "#{repository}/blob/#{commit}/README.md"]

    keys = %w[category subcategory revision]
    digest = Digest::SHA256.hexdigest(claim["source"].to_s)
    citation = proof.fetch("citations").find do |entry|
      entry.values_at(*keys) == claim.values_at(*keys) &&
        entry.values_at("source_sha256", "relative_source_sha256").include?(digest)
    end
    return unless citation

    line = citation.fetch("line")
    claim.merge("revision" => proof.fetch("document_blob"), "line" => line,
      "source" => "#{repository}/blob/#{commit}/docs/src/index.md#L#{line}")
  end

  def shipped_topic_source(package, claim)
    runtime = package.stdlib
    evidence = package.catalog_metadata["description_evidence"]
    return unless runtime && evidence && evidence["method"] == claim["method"]
    return unless runtime.values_at("uuid", "name") == [package.uuid, package.name]
    return unless runtime.values_at("julia_version", "repo_revision", "project_sha256") ==
      claim.values_at("julia_version", "revision", "project_sha256")
    return unless claim["julia_version"].present? && /\A[0-9a-f]{64}\z/.match?(claim["project_sha256"].to_s)
    return unless %w[revision module_blob].all? { |key| /\A[0-9a-f]{40}\z/.match?(claim[key].to_s) }
    return unless %w[source path lines revision module_blob project_sha256 julia_version].all? { |key| evidence[key] == claim[key] }

    repo = runtime["repository"].to_s.delete_suffix(".git")
    return unless %r{\Ahttps://github\.com/[\w.-]+/[\w.-]+\z}.match?(repo)
    file = "src/#{package.name}.jl"
    return unless [file, "stdlib/#{package.name}/#{file}"].include?(claim["path"])
    return unless claim["source"] == "#{repo}/blob/#{claim['revision']}/#{claim['path']}"

    lines = claim["lines"]
    return unless lines.is_a?(Array) && lines.size == 2 && lines.all? { |n| n.is_a?(Integer) && n.positive? }
    first, last = lines
    return if last < first

    anchor = first == last ? "L#{first}" : "L#{first}-L#{last}"
    claim.merge("source" => "#{claim['source']}##{anchor}", "evidence" => { "lines" => lines })
  end
end
