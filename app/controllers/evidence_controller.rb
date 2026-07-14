class EvidenceController < ApplicationController
  skip_after_action :track_action
  SCOPES = { "All evidence" => "all", "Documentation" => "documentation",
             "API definitions" => "definitions", "Downstream references" => "uses" }.freeze
  VERSION = /\A\d[\w.+-]{0,62}\z/
  helper_method :evidence_navigation_params

  def index
    @query = package_query
    return head :bad_request if params[:package] && !params[:package].is_a?(String)
    @package_scope = params[:package]&.strip&.first(200)&.presence
    @scope = explicit_parameter(:scope) || "all"
    @version = explicit_parameter(:version)
    @julia_version = explicit_parameter(:julia_version)
    unless SCOPES.value?(@scope)
      return invalid_scope("Expected scope all, documentation, definitions, or uses.")
    end
    if @version && (!@version.is_a?(String) || !VERSION.match?(@version))
      return invalid_scope("Enter a valid release version, such as 1.2.3.")
    end
    if @julia_version && !RegistryRelease.runtime?(@julia_version)
      return invalid_scope("Enter a Julia version in major.minor.patch form.")
    end
    if @julia_version && (@scope == "uses" || @version)
      return invalid_scope("Julia version filtering supports current release evidence. Clear the release version or choose a scope other than downstream references.")
    end

    candidates = filter_evidence_owners(Package.where.not(uuid: nil))
    if @package_scope
      uuids = PackageSearch.identity(candidates, @package_scope).reorder(:uuid).limit(12).pluck(:uuid)
      candidates = candidates.where(uuid: uuids)
      @scoped_package = candidates.first if uuids.one? && PackageSearch::UUID.match?(@package_scope)
    end
    @evidence_packages = candidates
    @linked_evidence = linked_evidence
    if %w[all documentation definitions].include?(@scope) && (runtime = RuntimeManual.lookup(@query, version: @julia_version || @version))
      @linked_evidence.unshift(runtime) if !@package_scope && runtime_manual_in_scope?
    end
    @passages = if @query.present? && @scope != "uses" && !RuntimeManual.operator?(@query) && !RuntimeManual.malformed_qualification?(@query) &&
                   !(runtime && !@package_scope && RuntimeManual.qualified?(@query))
      named = PackageSearch.named_evidence_packages(candidates, @query) unless @package_scope || @scope == "definitions"
      rows = evidence_passages(candidates.where(uuid: named), named) if named.present?
      rows.presence || evidence_passages(candidates, uuids)
    elsif @query.blank? && @scoped_package && @scope == "all" && !@version && !@julia_version
      @package_evidence_preview = true
      EvidencePassage.release_scope(candidates, nil)
        .where(package_uuid: @scoped_package.uuid, kind: %w[example heading paragraph])
        .order(Arel.sql("CASE evidence_passages.kind WHEN 'example' THEN 0 WHEN 'heading' THEN 1 ELSE 2 END"),
               :id).limit(6).to_a
    else
      []
    end
    @reviewed_task_ids = @query.present? && @passages.any? ? EvidencePassage.reviewed_task_ids(@query) : []
    if @query.present? && @scope == "documentation"
      @documentation_status = if @passages.any? { |passage| @reviewed_task_ids.include?(passage.id) }
        "reviewed_task_evidence"
      elsif @linked_evidence.any? || @passages.any?
        "indexed_matches"
      else
        "no_indexed_match"
      end
    end
    respond_to do |format|
      format.html
      format.json { render json: revision.merge(query: @query, scope: @scope, version: @version, package: @package_scope, package_uuids: uuids,
        package_preview: (@package_evidence_preview || false), release_scope: @scope == "uses" ? (@version ? "explicit_downstream_version" : "observed_downstream_releases") :
          (@version ? "explicit_version" : "current_release"),
        passages: @linked_evidence + @passages.map { |passage| passage.evidence(reviewed_task_ids: @reviewed_task_ids) })
        .merge(@julia_version ? { julia_version: @julia_version } : {})
        .merge(@documentation_status ? { documentation_status: @documentation_status } : {}) }
    end
  end

  def show
    @julia_version = explicit_parameter(:julia_version)
    if @julia_version && !RegistryRelease.runtime?(@julia_version)
      return invalid_scope("Enter a Julia version in major.minor.patch form.")
    end

    passages = @julia_version ? EvidencePassage.release_scope(Package.all, nil, runtime: @julia_version) : EvidencePassage.attributable
    @passage = passages.find(params[:id])
    respond_to do |format|
      format.html
      format.json { render json: revision.merge(@passage.evidence) }
    end
  end

  private

  def explicit_parameter(key)
    value = params[key]
    value unless value.is_a?(String) && value.blank?
  end

  def evidence_navigation_params
    evidence_filter_params.merge(params.permit(:scope, :version, :package).to_h.compact_blank.symbolize_keys)
      .merge(search: package_query)
  end

  def invalid_scope(message)
    @scope_error = message
    @passages = @linked_evidence = []
    respond_to do |format|
      format.html { render :index, status: :bad_request }
      format.json { render json: { error: message }, status: :bad_request }
    end
  end

  def evidence_passages(packages, uuids)
    if @scope != "definitions"
      reviewed = EvidencePassage.reviewed_task(@query, version: @version, packages: packages, runtime: @julia_version)
      return reviewed if reviewed.present?
    end
    rows = EvidencePassage.search(@query, version: @version, packages: packages, package_uuids: uuids,
      runtime: @julia_version, documentation: @scope == "documentation")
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
          (!(@julia_version || @version) || (@julia_version || @version) == library["julia_version"])

        example.except("search_text").merge("kind" => "shipped_runtime_example", "name" => package.name,
          "title" => example["name"], "uuid" => package.uuid, "julia_version" => library["julia_version"],
          "url" => pkg_path(package, anchor: "usage-example"))
      end
  end

  def publisher_manuals
    qualified = EvidencePassage::QUALIFIED_SYMBOL.match(@query)
    return [] if !qualified || @julia_version || @version

    packages = @evidence_packages
    packages = packages.where("lower(packages.name) = ?", qualified[1].downcase) unless @package_scope
    packages.limit(12).flat_map do |package|
      package.catalog_metadata.fetch("documentation_evidence", []).filter_map do |manual|
        next unless manual["publication_scope"] == "observed_publisher_inventory"

        anchor = manual.fetch("symbols").find do |entry|
          [manual.fetch("requested_symbol"), entry.fetch("binding").split("-", 2).first].any? do |symbol|
            symbol.casecmp?(@query)
          end
        end
        next unless anchor

        anchor.merge("kind" => "publisher_manual_anchor", "symbol" => anchor.fetch("binding").split("-", 2).first,
          "inventory_kind" => anchor.fetch("kind"), "name" => package.name, "uuid" => package.uuid,
          "inventory_url" => manual.fetch("inventory_url"), "inventory_version" => manual.fetch("inventory_version"),
          "inventory_sha256" => manual.fetch("inventory_sha256"), "observed_at" => manual.fetch("anchor_observed_at"),
          "declaration_release" => manual.slice("registry", "version", "tree", "project_blob", "attribution_path", "attribution_line", "revision"),
          "release_url" => package_release_path(uuid: package.uuid, registry: manual.fetch("registry"),
                                                version: manual.fetch("version"), tree: manual.fetch("tree")))
      end
    end.first(12)
  end

  def linked_evidence
    return [] if @query.blank?

    unless @scope == "uses"
      return [] if @scope == "definitions"

      RuntimeManual.operator_spellings(RuntimeManual.task_symbol(@query) || @query).each do |query|
        matches = @evidence_packages.merge(Package.with_stdlib_symbol(query)).limit(12).filter_map do |package|
          selected = @julia_version || @version
          next if selected && selected != package.stdlib["julia_version"]

          package.stdlib_symbol(query)
        end
        return matches if matches.present?
      end
      return publisher_manuals.presence || shipped_examples
    end
    qualified = @query&.match(/\A([\p{L}_][\p{L}\p{N}_]*)\.(@?[\p{L}_][\p{L}\p{N}_]*!?)\z/)
    return [] unless qualified

    namespace, symbol = qualified.captures.map(&:downcase)
    packages = Package.where("lower(packages.name) = ?", namespace).limit(12)
    entries = packages.flat_map { |package| package.catalog_metadata.fetch("downstream_references", []) }
      .select { |entry| entry["symbol"].downcase == symbol && (!@version || @version == entry["version"]) }
    return [] if entries.empty?

    owners = @evidence_packages.where(uuid: entries.pluck("uuid")).pluck(:uuid).to_set
    entries.select { |entry| owners.include?(entry["uuid"]) }.first(20).map do |entry|
      entry.merge("kind" => entry["observation"], "url" => package_release_path(
        uuid: entry["uuid"], registry: entry["registry"], version: entry["version"], tree: entry["tree"]))
    end
  end
end
