class EvidenceController < ApplicationController
  skip_after_action :track_action
  SCOPES = { "All evidence" => "all", "Documentation" => "documentation",
             "API definitions" => "definitions", "Downstream references" => "uses" }.freeze

  def index
    @query = package_query
    @scope = params[:scope].presence_in(SCOPES.values) || "all"
    @version = params[:version] if params[:version].is_a?(String) && params[:version].match?(/\A\d[\w.+-]{0,62}\z/)
    @linked_evidence = linked_evidence
    @passages = if @query.present? && @scope != "uses"
      rows = EvidencePassage.search(@query, version: @version)
      rows = rows.where(kind: %w[example heading paragraph]) if @scope == "documentation"
      rows = rows.where(kind: "declaration") if @scope == "definitions"
      rows.limit(20 - @linked_evidence.size).to_a
    else
      []
    end
    respond_to do |format|
      format.html
      format.json { render json: { query: @query, scope: @scope, version: @version,
        passages: @linked_evidence + @passages.map { |passage| passage.evidence.merge("url" => evidence_path(passage.id)) } } }
    end
  end

  def show
    @passage = EvidencePassage.find(params[:id])
    respond_to do |format|
      format.html
      format.json { render json: @passage.evidence }
    end
  end

  private

  def linked_evidence
    qualified = @query&.match(/\A([\p{L}_][\p{L}\p{N}_]*)\.(@?[\p{L}_][\p{L}\p{N}_]*!?)\z/)
    return [] unless qualified

    namespace, symbol = qualified.captures.map(&:downcase)
    packages = Package.where("lower(packages.name) = ?", namespace).limit(12)
    if @scope == "uses"
      return packages.flat_map do |package|
        package.catalog_metadata.fetch("downstream_references", []).filter_map do |entry|
          next unless entry["symbol"].downcase == symbol && (!@version || @version == entry["version"])

          entry.merge("kind" => entry["observation"], "url" => package_release_path(
            uuid: entry["uuid"], registry: entry["registry"], version: entry["version"]))
        end
      end.first(20)
    end
    packages.filter_map do |package|
      stdlib = package.stdlib
      next unless stdlib && (!@version || @version == stdlib["julia_version"])

      manual = stdlib.dig("symbols", @query.downcase)
      manual&.merge("uuid" => package.uuid, "name" => package.name, "url" => manual["source"])
    end
  end
end
