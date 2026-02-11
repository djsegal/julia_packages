class TaskComparison
  GUIDES = JSON.parse(Rails.root.join("config/task_comparisons.json").read).freeze

  def self.evidence(package, guide)
    return unless guide && (claim = guide.fetch("packages")[package.uuid])

    if (passage = claim["passage"])
      row = EvidencePassage.find_by(id: passage, package_uuid: package.uuid)
      return unless row && package.catalog_metadata.fetch("registrations", []).any? { |registration|
        registration.dig("registry", "uuid") == row.locator["registry"] &&
          registration.dig("versions", row.locator["version"], "git-tree-sha1") == row.tree &&
          registration.dig("versions", row.locator["version"], "yanked") != true
      }

      proof = claim["proof_lines"]
      if proof
        return unless row.tree == claim["tree"] &&
          row.locator.values_at("path", "version", "registry", "source") == claim.values_at("path", "version", "registry", "source") &&
          proof.first <= row.locator["first_line"] && proof.last >= row.locator["last_line"]
      end
      proof_source = proof && row.locator["source"].sub(/#L\d+-L\d+\z/, "#L#{proof.first}-L#{proof.last}")
      row.evidence.merge("url" => Rails.application.routes.url_helpers.evidence_path(row.id),
                         "proof_lines" => proof, "proof_source" => proof_source)
    elsif (stdlib = package.stdlib) && stdlib["julia_version"] == claim["julia_version"]
      stdlib.slice("julia_version", "repo_revision", "source")
        .merge("kind" => "official_manual", "url" => "#{stdlib.fetch('documentation')}##{claim.fetch('anchor')}")
    end&.merge("role" => claim["role"], "reviewed_on" => guide["reviewed_on"])
  end
end
