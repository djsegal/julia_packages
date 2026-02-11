class TrendingController < ApplicationController
  # before_action :set_trending, only: [:show, :edit, :update, :destroy]

  # GET /trendings
  # GET /trendings.json
  def index
    @trendings = Trending.all
  end

  # GET /trendings/1
  # GET /trendings/1.json
  def show
    if package_query.present?
      return redirect_to packages_path(request.query_parameters.except("page"))
    end

    @category = Category.find_by(slug: "trending") || Category.new(name: "Trending")
    popular = Package.where("catalog_metadata->>'downloads' IS NOT NULL")
    if request.path != root_path && params[:view] != "requests"
      @package_header = "Trending"
      trend = "packages.catalog_metadata #> '{downloads,trend}'"
      window_end = "packages.catalog_metadata #>> '{downloads,end}'"
      date = popular.pick(Arel.sql("max(#{window_end})"))
      current = popular.where.not(uuid: nil).where("#{window_end} = ? AND #{trend} IS NOT NULL", date)
      @trend = current.pick(Arel.sql(trend))
      increase = "(#{trend}->>'increase')::bigint"
      rising = current.where("#{increase} > 0").order(Arel.sql("#{increase} DESC"), id: :asc)
      set_packages rising
    elsif popular.exists?
      @package_header = "Most requested"
      set_packages popular.order(Arel.sql("(catalog_metadata->'downloads'->>'successful_user_requests')::bigint DESC NULLS LAST"),
                                 updated: :desc, id: :asc)
    elsif @category.persisted? && @category.packages.exists?
      @package_header = "Trending"
      set_packages @category.packages
    else
      @package_header = "Recently updated"
      set_packages Package.where.not(updated: nil).order(updated: :desc)
    end
  end

  # GET /trendings/new
  def new
    @trending = Trending.new
  end

  # GET /trendings/1/edit
  def edit
  end

  # POST /trendings
  # POST /trendings.json
  def create
    @trending = Trending.new(trending_params)

    respond_to do |format|
      if @trending.save
        format.html { redirect_to @trending, notice: 'Trending was successfully created.' }
        format.json { render :show, status: :created, location: @trending }
      else
        format.html { render :new }
        format.json { render json: @trending.errors, status: :unprocessable_entity }
      end
    end
  end

  # PATCH/PUT /trendings/1
  # PATCH/PUT /trendings/1.json
  def update
    respond_to do |format|
      if @trending.update(trending_params)
        format.html { redirect_to @trending, notice: 'Trending was successfully updated.' }
        format.json { render :show, status: :ok, location: @trending }
      else
        format.html { render :edit }
        format.json { render json: @trending.errors, status: :unprocessable_entity }
      end
    end
  end

  # DELETE /trendings/1
  # DELETE /trendings/1.json
  def destroy
    @trending.destroy
    respond_to do |format|
      format.html { redirect_to trendings_url, notice: 'Trending was successfully destroyed.' }
      format.json { head :no_content }
    end
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    def set_trending
      @trending = Trending.find(params[:id])
    end

    # Only allow a list of trusted parameters through.
    def trending_params
      params.fetch(:trending, {})
    end
end
