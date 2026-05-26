class TaskComparison
  GUIDES = JSON.parse(Rails.root.join("config/task_comparisons.json").read).freeze

  def self.evidence(package, guide)
    return unless guide && (claim = guide.fetch("packages")[package.uuid])

    if (passage = claim["passage"])
      row = EvidencePassage.attributable.find_by(id: passage, package_uuid: package.uuid)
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

  def self.available
    packages = Package.where(uuid: GUIDES.values.flat_map { |guide| guide.fetch("packages").keys }).index_by(&:uuid)
    GUIDES.filter_map do |slug, guide|
      members = guide.fetch("packages").filter_map do |uuid, claim|
        proof = evidence(packages[uuid], guide) if packages[uuid]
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
