class EvidenceController < ApplicationController
  skip_after_action :track_action
  SCOPES = { "All evidence" => "all", "Documentation" => "documentation",
             "API definitions" => "definitions", "Downstream references" => "uses" }.freeze

  def index
    @query = package_query
    @scope = params[:scope].presence_in(SCOPES.values) || "all"
    @version = params[:version] if params[:version].is_a?(String) && params[:version].match?(/\A\d[\w.+-]{0,62}\z/)
    return head :bad_request if params[:package] && !params[:package].is_a?(String)

    @package_scope = params[:package]&.strip&.first(200)&.presence
    candidates = Package.where.not(uuid: nil)
    if @package_scope
      uuids = PackageSearch.identity(candidates, @package_scope).reorder(:uuid).limit(12).pluck(:uuid)
      candidates = candidates.where(uuid: uuids)
    end
    @evidence_packages = candidates
    @linked_evidence = linked_evidence
    if %w[all documentation definitions].include?(@scope) && (runtime = RuntimeManual.lookup(@query, version: @version))
      @linked_evidence.unshift(runtime) if !@package_scope || uuids.include?(runtime["uuid"])
    end
    @passages = if @query.present? && @scope != "uses" && !RuntimeManual.operator?(@query) && !RuntimeManual.malformed_qualification?(@query) &&
                   !(runtime && !@package_scope && RuntimeManual.qualified?(@query))
      named = PackageSearch.named_evidence_packages(candidates, @query) unless @package_scope || @scope == "definitions"
      rows = evidence_passages(candidates.where(uuid: named), named) if named.present?
      rows.presence || evidence_passages(candidates, uuids)
    else
      []
    end
    respond_to do |format|
      format.html
      format.json { render json: revision.merge(query: @query, scope: @scope, version: @version, package: @package_scope, package_uuids: uuids,
        release_scope: @scope == "uses" ? (@version ? "explicit_downstream_version" : "observed_downstream_releases") :
          (@version ? "explicit_version" : "current_release"),
        passages: @linked_evidence + @passages.map(&:evidence)) }
    end
  end

  def show
    @passage = EvidencePassage.find(params[:id])
    respond_to do |format|
      format.html
      format.json { render json: revision.merge(@passage.evidence) }
    end
  end

  private

  def evidence_passages(packages, uuids)
    rows = EvidencePassage.search(@query, version: @version, packages: packages, package_uuids: uuids)
    corrections = EvidencePassage::DOCUMENTATION_CORRECTIONS.keys
    rows = rows.where("evidence_passages.kind IN (?) OR evidence_passages.id IN (?)",
                      %w[example heading paragraph], corrections) if @scope == "documentation"
    rows = rows.where(kind: "declaration").where.not(id: corrections) if @scope == "definitions"
    rows.limit(20 - @linked_evidence.size).to_a
  end

  def shipped_examples
    return [] if @query.split.size < 2 || RuntimeManual.malformed_qualification?(@query)

    query = @query.gsub(/\btar\.gz\b/i, "tar gzip").gsub(/\bround[ -]trip\b/i, "round trip")
    @evidence_packages.where(uuid: RuntimeManual.shipped_uuids)
      .where("catalog_metadata->'documented_example'->>'scope' = 'shipped_runtime'")
      .where("to_tsvector('english', catalog_metadata->'documented_example'->>'search_text') @@ plainto_tsquery('english', ?)", query)
      .limit(5).filter_map do |package|
        library = package.stdlib
        example = package.catalog_metadata["documented_example"]
        observation = example["observation"]
        next unless library && observation["status"] == "verified" &&
          (!@version || @version == library["julia_version"])

        example.except("search_text").merge("kind" => "shipped_runtime_example", "name" => package.name,
          "title" => example["name"], "uuid" => package.uuid, "julia_version" => library["julia_version"],
          "url" => pkg_path(package, anchor: "usage-example"))
      end
  end

  def linked_evidence
    return [] if @query.blank?

    unless @scope == "uses"
      return [] if @scope == "definitions"

      RuntimeManual.operator_spellings(@query).each do |query|
        matches = @evidence_packages.merge(Package.with_stdlib_symbol(query)).limit(12).filter_map do |package|
          next if @version && @version != package.stdlib["julia_version"]

          package.stdlib_symbol(query)
        end
        return matches if matches.present?
      end
      return shipped_examples
    end
    qualified = @query&.match(/\A([\p{L}_][\p{L}\p{N}_]*)\.(@?[\p{L}_][\p{L}\p{N}_]*!?)\z/)
    return [] unless qualified

    namespace, symbol = qualified.captures.map(&:downcase)
    packages = @evidence_packages.where("lower(packages.name) = ?", namespace).limit(12)
    packages.flat_map do |package|
      package.catalog_metadata.fetch("downstream_references", []).filter_map do |entry|
        next unless entry["symbol"].downcase == symbol && (!@version || @version == entry["version"])

        entry.merge("kind" => entry["observation"], "url" => package_release_path(
          uuid: entry["uuid"], registry: entry["registry"], version: entry["version"], tree: entry["tree"]))
      end
    end.first(20)
  end
end
