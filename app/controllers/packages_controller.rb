class PackagesController < ApplicationController
  LEGACY_ARCHIVES = JSON.parse(Rails.root.join("db/legacy_source_archives.json").read).freeze

  before_action :set_package, only: [:show, :edit, :update, :destroy]

  # GET /packages
  # GET /packages.json
  def index
    if params[:depender].present?
      package_scope = Package.find_permalink!(params[:depender]).depending
    elsif params[:dependee].present?
      package_scope = Package.find_permalink!(params[:dependee]).dependents
    else
      package_scope = Package
      if package_query.blank? && package_navigation_params.except("sort", "order", "view").empty?
        package_scope = package_scope.where.not(uuid: Package::JULIA_RUNTIME_UUID).or(Package.where(uuid: nil))
      end
    end

    set_packages package_scope

    is_single_search = !request.format.json?
    is_single_search &&= @packages.length == 1
    is_single_search &&= ["UUID match", "Exact name", "Package permalink"].include?(@packages.first.try(:search_reason))

    redirect_to @packages.first if is_single_search
  end

  # GET /packages/1
  # GET /packages/1.json
  def show
    if @alias_requested
      redirect_to pkg_path(@package, format: params[:format], params: request.query_parameters),
                  status: :moved_permanently
    elsif request.format.html?
      @package_feeds = PackageFeeds.read(catalog_receipt["catalog_sha256"], @package.uuid)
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
      if (status = record&.excluded_project_status)
        message = case status
        when "historical_application_environment" then "This historical listing referred to a repository benchmark environment."
        when "historical_generated_sample" then "This historical listing referred to a generated repository sample."
        else "This historical listing referred to a Julia test fixture."
        end
        return render plain: message, status: :gone
      end

      @alias_requested = record&.canonical_package_id.present?
      @package = record&.canonical_package || record || Package.friendly.find(params[:id].downcase.delete_suffix(".jl"))
    if @package.uuid.nil? && (archive = LEGACY_ARCHIVES[@package.slug])
      normalize = ->(url) { url.to_s.downcase.delete_suffix("/").delete_suffix(".git") }
      origin = @package.repository_url.presence || @package.github_url
      @legacy_archive = archive if normalize.call(archive["repository"]) == normalize.call(origin)
    end
    end

    # Only allow a list of trusted parameters through.
    def package_params
      params.require(:package).permit(:name, :description, :readme, :stars)
    end
end
