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
    downloads = "packages.catalog_metadata -> 'downloads'"
    window_start = "(#{downloads}->>'start')"
    window_end = "(#{downloads}->>'end')"
    popular = Package.where.not(uuid: nil).where("#{window_start} IS NOT NULL AND #{window_end} IS NOT NULL")
    if request.path != root_path && params[:view] != "requests"
      @package_header = "Trending"
      trend = "packages.catalog_metadata #> '{downloads,trend}'"
      date = popular.pick(Arel.sql("max(#{window_end})"))
      current = popular.where("#{window_end} = ? AND #{trend} IS NOT NULL", date)
      @trend = current.pick(Arel.sql(trend))
      increase = "(#{trend}->>'increase')::bigint"
      rising = current.where("#{increase} > 0").order(Arel.sql("#{increase} DESC"), id: :asc)
      set_packages rising
    else
      @package_header = "Most requested"
      count = "(#{downloads}->>'successful_user_requests')::bigint"
      measured = popular.where("#{count} IS NOT NULL")
      @request_window = measured.reorder(Arel.sql("#{window_end} DESC NULLS LAST, #{window_start} DESC NULLS LAST"))
        .pick(Arel.sql(window_start), Arel.sql(window_end))
      ranked = if @request_window
        measured.where("#{window_start} = ? AND #{window_end} = ?", *@request_window)
          .order(Arel.sql("#{count} DESC NULLS LAST"), updated: :desc, id: :asc)
      else
        measured.none
      end
      set_packages ranked.select(*PackageDiscovery::LIST_COLUMNS)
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
