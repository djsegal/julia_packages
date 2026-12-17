class UsersController < ApplicationController
  before_action :set_user, only: [:show, :edit, :update, :destroy]

  # GET /users
  # GET /users.json
  def index
    @namespace_query = params[:namespace].to_s.strip if params[:namespace].is_a?(String)
    user_scope = if @namespace_query.present?
      pattern = User.sanitize_sql_like(@namespace_query)
      User.where(id: Package.where.not(uuid: nil).select(:user_id))
        .or(User.where(packages_count: 2..Float::INFINITY))
        .where("users.name ILIKE :pattern OR users.slug ILIKE :pattern",
                                    pattern: "%#{pattern}%")
        .order(Arel.sql(User.sanitize_sql_array([
          "CASE WHEN lower(users.name) = lower(:query) OR lower(users.slug) = lower(:query) THEN 0 ELSE 1 END",
          { query: @namespace_query }
        ])))
    else
      User.where(packages_count: 2..Float::INFINITY)
    end
    user_scope = user_scope.where.not(name: "Unknown", slug: "unknown").order(packages_count: :desc, id: :asc)
    if @namespace_query.blank? && browse_page == 1
      @unattributed = User.find_by(name: "Unknown", slug: "unknown")
    end

    @pagy, @users = pagy(user_scope, items: 25, page: browse_page)
    ranked = Package.where(user_id: @users.map(&:id))
      .select(:id, :user_id, :name, :repository_url, :github_url,
              "count(uuid) OVER (PARTITION BY user_id) AS verified_package_count",
              "row_number() OVER (PARTITION BY user_id ORDER BY stars DESC NULLS LAST, id) AS teaser_rank")
    @teasers = Package.unscoped.from(ranked, :packages).where("teaser_rank <= 5").order(:teaser_rank).group_by(&:user_id)
  end

  # GET /users/1
  # GET /users/1.json
  def show
    # A clean import never creates publishers known only from excluded fixtures.
    if @user.packages_count.to_i.zero? && !@user.packages.exists? &&
        Package.unscoped.exists?(user_id: @user.id, fixture_excluded: true)
      return head :not_found
    end

    set_packages @user.packages
    unless @user.unattributed?
      @namespace_url = @user.namespace_url(@user.packages.where.not(repository_url: nil).order(:id).pick(:repository_url))
      @publisher_activity = @user.repository_activity if request.format.html?
      if request.format.html?
        reviews = JSON.parse(Rails.root.join("docs/evidence/vision1394c/reviewed-publisher-history.json").read)
        verified = Package.where.not(uuid: nil).where(canonical_package_id: nil)
        candidates = verified.where(user_id: @user.id)
        if @namespace_url
          previous = "#{Package.sanitize_sql_like(@namespace_url)}/%"
          candidates = candidates.or(verified.where(<<~SQL.squish, previous: previous))
            catalog_metadata ? 'source_history' AND
            EXISTS (SELECT 1 FROM jsonb_array_elements(catalog_metadata->'source_history') AS event
                    WHERE event->>'kind' = 'publisher_repository_move' AND event->>'previous_repository' ILIKE :previous)
          SQL
        end
        moves = reviews.fetch("moves").select do |move|
          move.values_at("previous_repository", "repository").any? { |repository| @user.namespace_url(repository) }
        end.group_by { |move| move.fetch("uuid") }
        # Reviewed moves can exist independently of the catalog's own history.
        candidates = candidates.where("catalog_metadata @? '$.release_fields[*].project.authors' OR catalog_metadata ? 'source_history'")
        history = candidates.or(verified.where(uuid: moves.keys)).order(:name, :uuid)
          .select(:id, :name, :uuid, :repository_url, :catalog_metadata)
        @publisher_history = history.filter_map do |package|
          package.publisher_timeline(@user, reviewed_moves: moves.fetch(package.uuid, []))
        end
        authors = reviews.fetch("authors").select do |author|
          author.fetch("namespaces").any? { |name| @user.name.casecmp?(name) }
        end
        projects = verified.where(uuid: authors.pluck("uuid")).index_by(&:uuid)
        @author_history = authors.filter_map do |author|
          package = projects[author.fetch("uuid")]
          [author, package] if package&.reviewed_author_declaration?(author)
        end.group_by { |author, _| author.fetch("account_id") }
          .select { |_, releases| releases.map { |_, package| package.uuid }.uniq.size >= 2 }
      end
    end
    @verified_package_count = @user.packages.where.not(uuid: nil).count
  end

  # GET /users/new
  def new
    @user = User.new
  end

  # GET /users/1/edit
  def edit
  end

  # POST /users
  # POST /users.json
  def create
    @user = User.new(user_params)

    respond_to do |format|
      if @user.save
        format.html { redirect_to @user, notice: 'User was successfully created.' }
        format.json { render :show, status: :created, location: @user }
      else
        format.html { render :new }
        format.json { render json: @user.errors, status: :unprocessable_entity }
      end
    end
  end

  # PATCH/PUT /users/1
  # PATCH/PUT /users/1.json
  def update
    respond_to do |format|
      if @user.update(user_params)
        format.html { redirect_to @user, notice: 'User was successfully updated.' }
        format.json { render :show, status: :ok, location: @user }
      else
        format.html { render :edit }
        format.json { render json: @user.errors, status: :unprocessable_entity }
      end
    end
  end

  # DELETE /users/1
  # DELETE /users/1.json
  def destroy
    @user.destroy
    respond_to do |format|
      format.html { redirect_to users_url, notice: 'User was successfully destroyed.' }
      format.json { head :no_content }
    end
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    def set_user
      @user = User.find_permalink(params[:id].downcase)
    end

    # Only allow a list of trusted parameters through.
    def user_params
      params.require(:user).permit(:name)
    end
end
