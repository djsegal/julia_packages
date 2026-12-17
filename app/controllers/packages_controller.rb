class PackagesController < ApplicationController
  LEGACY_ARCHIVES = JSON.parse(Rails.root.join("db/legacy_source_archives.json").read).freeze

  before_action :set_package, only: [:show, :edit, :update, :destroy]

  # GET /packages
  # GET /packages.json
  def index
    package_scope = package_dependency_scope
    if params[:depender].blank? && params[:dependee].blank? && package_query.blank? &&
       package_navigation_params.except("sort", "order", "view").empty?
      package_scope = package_scope.where.not(uuid: Package::JULIA_RUNTIME_UUID).or(Package.where(uuid: nil))
    end

    query = package_query
    @discovery_search = query.present? && (request.format.html? || request.format.js?) &&
      !params[:depth].in?(%w[shallow deep]) && params[:topic].blank? && params[:julia_version].blank? &&
      !PackageDiscovery.evidence_query?(query)
    set_packages package_scope, discovery: @discovery_search

    history_filters = package_navigation_params.except("search", "s", "depth", "view", "sort", "order", "registration")
    if request.format.html? && history_filters.empty? && registration_filter.in?([nil, "legacy"]) && browse_page == 1
      @legacy_matches = LegacyRegistry.lookup(package_query).reject { |entry| entry["native_slug"] }
    end

  end

  # GET /packages/1
  # GET /packages/1.json
  def show
    if @alias_requested
      redirect_to pkg_path(@package, format: params[:format], params: request.query_parameters),
                  status: :moved_permanently
    elsif !request.format.json?
      @dependency_page = browse_page if DependencyGraph::DIRECTIONS.key?(params[:indirect] || params[:direct])
      @package_census = package_census(@package) if request.format.html?
      @package_feeds = PackageFeeds.read(catalog_receipt["catalog_sha256"], @package.uuid) if request.format.html?
      if @package.uuid && !@package.registered? && @package.catalog_metadata.dig("readme", "revision")
        @publisher_readme_browsable, @publisher_readme_searchable =
          EvidencePassage.publisher_readmes(Package.where(id: @package.id))
            .where(evidence_passages: { package_uuid: @package.uuid })
            .pick(Arel.sql("COUNT(*) > 0"), Arel.sql("BOOL_OR(#{EvidencePassage::PUBLISHER_README_SEARCHABLE})"))
      end
      migrations = @package.catalog_metadata.fetch("source_history", []).select { |entry| entry["kind"] == "publisher_package_migration" }
      @related_packages = Package.where(uuid: migrations.pluck("related_uuid")).index_by(&:uuid) if migrations.any?
      @archive_declared_package = @package.catalog_package_declared_by_archive(@package.selected_release_identity_conflict)
    end
  end

  def history
    if params[:name]
      @legacy_entries = LegacyRegistry.lookup(params[:name]).presence
      return head :not_found unless @legacy_entries
    else
      @history_query = params[:q].to_s.strip.first(100)
      @history_matches = LegacyRegistry.browse(@history_query)
    end
  end

  def xml_workspace
    @workspace = JSON.parse(Rails.root.join("db/repository_workspaces.json").read).fetch("xmlstructtools")
    @members = Package.where(uuid: @workspace.fetch("members").pluck("uuid")).index_by(&:uuid)
    render :workspace
  end

  # GET /packages/new
  def new
    @package = Package.new
  end

  # GET /packages/1/edit
  def edit
  end

  # POST /packages
  # POST /packages.json
  def create
    @package = Package.new(package_params)

    respond_to do |format|
      if @package.save
        format.html { redirect_to @package, notice: 'Package was successfully created.' }
        format.json { render :show, status: :created, location: @package }
      else
        format.html { render :new }
        format.json { render json: @package.errors, status: :unprocessable_entity }
      end
    end
  end

  # PATCH/PUT /packages/1
  # PATCH/PUT /packages/1.json
  def update
    respond_to do |format|
      if @package.update(package_params)
        format.html { redirect_to @package, notice: 'Package was successfully updated.' }
        format.json { render :show, status: :ok, location: @package }
      else
        format.html { render :edit }
        format.json { render json: @package.errors, status: :unprocessable_entity }
      end
    end
  end

  # DELETE /packages/1
  # DELETE /packages/1.json
  def destroy
    @package.destroy
    respond_to do |format|
      format.html { redirect_to packages_url, notice: 'Package was successfully destroyed.' }
      format.json { head :no_content }
    end
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    def set_package
      record = Package.permalink_record(params[:id])
      if !record && (uuid = Package::RETIRED_SLUGS[params[:id].downcase.delete_suffix(".jl")])
        historical = catalog_record(uuid)
        record = historical if historical&.fixture_excluded?
      end
      if (status = record&.excluded_project_status)
        message = case status
        when "historical_application_environment" then "This historical listing referred to a repository benchmark environment."
        when "historical_generated_sample" then "This historical listing referred to a generated repository sample."
        when "historical_tutorial" then "This historical listing referred to a continuous integration tutorial."
        when "historical_exercise_solution" then "This historical listing referred to an exercise solution."
        when "historical_placeholder" then "This historical listing referred to a placeholder module."
        when "historical_documentation_environment" then "This historical listing referred to a documentation environment."
        when "historical_reproduction_environment" then "This historical listing referred to a reproduction environment."
        when "historical_example_scaffold" then "This historical listing referred to an example project template."
        else "This historical listing referred to a Julia test fixture."
        end
        return render plain: message, status: :gone
      end

      if record.nil? && (request.format.html? || params[:format].to_s.downcase == "jl")
        @legacy_entries = LegacyRegistry.lookup(params[:id]).select { |entry| entry["module"] && !entry["native_slug"] }.presence
        return render :history, formats: [:html] if @legacy_entries
      end

      @alias_requested = record&.canonical_package_id.present?
      @package = record&.canonical_package || record || Package.friendly.find(params[:id].downcase.delete_suffix(".jl"))
      if @package.uuid.nil?
        origin = @package.repository_url.presence || @package.github_url
        archive = LEGACY_ARCHIVES[@package.slug]
        @legacy_archive = archive if archive && LegacyRegistry.same_origin?(archive["repository"], origin)
        @legacy_registration = LegacyRegistry.lookup(@package.name).find do |entry|
          if entry["native_slug"]
            LegacyRegistry.native_record?(entry, @package)
          else
            entry["module"] && LegacyRegistry.same_origin?(entry.fetch("repository"), origin)
          end
        end
      end
    end

    # Only allow a list of trusted parameters through.
    def package_params
      params.require(:package).permit(:name, :description, :readme, :stars)
    end
end
