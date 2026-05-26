class CategoriesController < ApplicationController
  before_action :set_category, only: [:show, :edit, :update, :destroy]

  # GET /categories
  # GET /categories.json
  def index
    load_reviewed_topics
    if params[:sub_category].is_a?(String)
      selected = @links.values.find { |category| category.slug == params[:sub_category] }
      @subjects = @subjects.slice(selected.name) if selected && @subjects.key?(selected.name)
    end
  end

  def topics
    load_reviewed_topics
    topics = @subjects.flat_map do |subject, rows|
      rows.filter_map do |row|
        topic = @links[row.fetch("topic")]
        next unless topic

        row.merge(slug: topic.slug, subject_slug: @links.fetch(subject).slug,
          url: cat_path(topic), packages_url: api_v1_packages_path(topic: topic.slug),
          search_url: api_v1_search_path(topic: topic.slug))
      end
    end
    render json: revision.merge(search_parameter: "search", topics: topics)
  end

  # GET /categories/1
  # GET /categories/1.json
  def show
    scope = @category.packages
    if @category.labels.where.not(catalog_evidence: nil).exists?
      scope = scope.merge(Label.where.not(catalog_evidence: nil))
    end
    set_packages scope
  end

  # GET /categories/new
  def new
    @category = Category.new
  end

  # GET /categories/1/edit
  def edit
  end

  # POST /categories
  # POST /categories.json
  def create
    @category = Category.new(category_params)

    respond_to do |format|
      if @category.save
        format.html { redirect_to @category, notice: 'Category was successfully created.' }
        format.json { render :show, status: :created, location: @category }
      else
        format.html { render :new }
        format.json { render json: @category.errors, status: :unprocessable_entity }
      end
    end
  end

  # PATCH/PUT /categories/1
  # PATCH/PUT /categories/1.json
  def update
    respond_to do |format|
      if @category.update(category_params)
        format.html { redirect_to @category, notice: 'Category was successfully updated.' }
        format.json { render :show, status: :ok, location: @category }
      else
        format.html { render :edit }
        format.json { render json: @category.errors, status: :unprocessable_entity }
      end
    end
  end

  # DELETE /categories/1
  # DELETE /categories/1.json
  def destroy
    @category.destroy
    respond_to do |format|
      format.html { redirect_to categories_url, notice: 'Category was successfully destroyed.' }
      format.json { head :no_content }
    end
  end

  private

  def load_reviewed_topics
    claims = Label.connection.select_all(<<~SQL).to_a
      SELECT categories.name AS subject, claim->>'subcategory' AS topic,
        COUNT(DISTINCT labels.package_id) AS package_count
      FROM labels JOIN categories ON categories.id = labels.category_id
      CROSS JOIN LATERAL jsonb_array_elements(
        CASE jsonb_typeof(labels.catalog_evidence)
          WHEN 'object' THEN jsonb_build_array(labels.catalog_evidence)
          WHEN 'array' THEN labels.catalog_evidence
          ELSE '[]'::jsonb
        END
      ) AS claim
      WHERE claim->>'category' = categories.name AND claim->>'subcategory' IS NOT NULL
      GROUP BY subject, topic
      ORDER BY subject, package_count DESC, topic
    SQL
    @subjects = claims.group_by { |row| row.fetch("subject") }
    @links = Category.where(name: (@subjects.keys + claims.pluck("topic")).uniq).index_by(&:name)
  end
    # Use callbacks to share common setup or constraints between actions.
    def set_category
      @category = Category.friendly.find(params[:id].downcase)
    end

    # Only allow a list of trusted parameters through.
    def category_params
      params.require(:category).permit(:name)
    end
end
