class TaskComparison
  GUIDES = JSON.parse(Rails.root.join("config/task_comparisons.json").read).freeze
  CLAIMS = JSON.parse(Rails.root.join("docs/evidence/retrieval-eval/comparison-claims.json").read)
    .index_by { |entry| [entry.fetch("task"), entry.fetch("citation").fetch("uuid")] }.freeze

  def self.explanation(task, evidence)
    approval = CLAIMS[[task, evidence["uuid"]]]
    return unless approval

    citation = approval.fetch("citation")
    return unless evidence.slice(*citation.keys) == citation &&
      Digest::SHA256.hexdigest(evidence.fetch("excerpt")) == citation.fetch("sha256")

    # Validate current evidence before reading the cache. Evidence changes select a new key.
    fingerprint = Digest::SHA256.hexdigest([approval, evidence].to_json)
    Rails.cache.fetch(["reviewed-comparison-explanation-v1", fingerprint], expires_in: 1.day) do
      text = "In #{citation.fetch('name')} #{citation.fetch('version')}, #{approval.fetch('statement')}"
      { "text" => text, "citation" => citation }
    end
  end

  def self.evidence(package, guide)
    return unless guide && (claim = guide.fetch("packages")[package.uuid])

    if (passage = claim["passage"])
      row = if block_given?
        yield passage, package.uuid
      else
        EvidencePassage.attributable.find_by(id: passage, package_uuid: package.uuid)
      end
      if guide["current_release"]
        version = package.catalog_metadata["latest_version"]
        return unless row && row.locator["version"] == version && row.tree == package.selected_build_tree(version)
      end
      return unless row && package.catalog_metadata.fetch("registrations", []).any? { |registration|
        registration.dig("registry", "uuid") == row.locator["registry"] &&
          registration.dig("versions", row.locator["version"], "git-tree-sha1") == row.tree &&
          registration.dig("versions", row.locator["version"], "yanked") != true
      }

      proof = claim["proof_lines"]
      if proof
        return unless row.tree == claim["tree"] &&
          (!claim["blob"] || claim["blob"] == row.locator["blob"]) &&
          row.locator.values_at("path", "version", "registry") == claim.values_at("path", "version", "registry") &&
          (!claim["source"] || row.locator.values_at("source", "archive_source").include?(claim["source"])) &&
          proof.first <= row.locator["first_line"] && proof.last >= row.locator["last_line"]
      end
      proof_source = proof && row.public_source&.sub(/#L\d+(-L?)\d+\z/) do
        "#L#{proof.first}#{Regexp.last_match(1)}#{proof.last}"
      end
      result = row.evidence.merge("url" => Rails.application.routes.url_helpers.evidence_path(row.id),
                                  "proof_lines" => proof, "proof_source" => proof_source)
      if row.locator["version"] == package.catalog_metadata["latest_version"] &&
          row.tree == package.selected_build_tree(row.locator["version"])
        explanation = explanation(guide["task"], result.merge("reviewed_on" => guide["reviewed_on"]))
        result["explanation"] = explanation if explanation
      end
      if (execution = claim["execution"]) &&
          execution.fetch("release").values_at("uuid", "version", "tree") == [package.uuid, row.locator["version"], row.tree]
        result["execution"] = execution
        result["capsule"] = claim["capsule"] if claim["capsule"]
        result["capsule_recheck"] = claim["capsule_recheck"] if claim["capsule_recheck"]
      end
      result
    elsif (stdlib = package.stdlib) && stdlib["julia_version"] == claim["julia_version"]
      stdlib.slice("julia_version", "repo_revision", "source")
        .merge("kind" => "official_manual", "url" => "#{stdlib.fetch('documentation')}##{claim.fetch('anchor')}")
    end&.merge("role" => claim["role"], "reviewed_on" => guide["reviewed_on"])
  end

  def self.for_search(query, scope)
    intent = query.downcase.squish.delete_suffix("?")
    guide = case intent
    when /\A(?:(?:compare |alternatives for |julia (?:packages|tools) for ))?automatic differentiation(?: (?:over|for|of) array programs)?(?: in julia)?\z/
      "automatic-differentiation"
    when /\Acompare parquet (?:table )?writers(?: in julia)?\z/
      "parquet-writing"
    when /\Acompare (?:exact and approximate )?nearest[- ]neighbor search(?: packages)?(?: in julia)?\z/
      "nearest-neighbor-search"
    when /\A(?:fit|construct|compare tools for) (?:a )?cubic spline(?: interpolation| through unevenly spaced observations)?(?: in julia)?\z/
      "cubic-spline-interpolation"
    when /\A(?:dispatch|run) independent (?:jobs|tasks) across (?:multiple )?(?:compute |julia )?processes\z/
      "parallel-worker-dispatch"
    when /\Aiterate (?:the )?chunks of (?:a )?disk[- ]backed arrays?(?: without loading the complete dataset)?\z/
      "chunked-array-access"
    when /\Adraw (?:the )?graph edges with a force[- ]directed layout\z/
      "force-directed-graphs"
    end
    available(scope, GUIDES.slice(guide)).first if guide
  end

  def self.available(scope = Package.all, guides = GUIDES)
    packages = scope.where(uuid: guides.values.flat_map { |guide| guide.fetch("packages").keys }).index_by(&:uuid)
    passage_ids = guides.values.flat_map do |guide|
      guide.fetch("packages").filter_map { |uuid, claim| claim["passage"] if packages.key?(uuid) }
    end.uniq
    passages = EvidencePassage.attributable.where(id: passage_ids).index_by { |row| [row.id, row.package_uuid] }
    guides.filter_map do |slug, guide|
      members = guide.fetch("packages").filter_map do |uuid, claim|
        proof = evidence(packages[uuid], guide) { |id, owner| passages[[id, owner]] } if packages[uuid]
        { uuid: uuid, name: claim["name"], evidence: proof } if proof
      end
      next unless members.size >= 2 && members.size == guide.fetch("packages").size

      pairs = members.combination(2).map do |left, right|
        path = Rails.application.routes.url_helpers.compare_path(left: left[:uuid], right: right[:uuid], topic: slug, task: guide["task"])
        { names: [left[:name], right[:name]], url: path }
      end
      { id: slug, title: guide["title"], task: guide["task"], packages: members, url: pairs.first[:url],
        pairs: (pairs if pairs.many?) }.compact
    end
  end
end
