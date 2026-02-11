class UsersController < ApplicationController
  before_action :set_user, only: [:show, :edit, :update, :destroy]

  # GET /users
  # GET /users.json
  def index
    user_scope = User.order(packages_count: :desc, id: :asc).where(packages_count: 2..Float::INFINITY).limit(500)

    @pagy, @users = pagy(user_scope, items: 25)
    ranked = Package.where(user_id: @users.map(&:id))
      .select(:id, :user_id, :name, :repository_url, :github_url,
              "count(uuid) OVER (PARTITION BY user_id) AS verified_package_count",
              "row_number() OVER (PARTITION BY user_id ORDER BY stars DESC, id) AS teaser_rank")
    @teasers = Package.unscoped.from(ranked, :packages).where("teaser_rank <= 5").order(:teaser_rank).group_by(&:user_id)
  end

  # GET /users/1
  # GET /users/1.json
  def show
    set_packages @user.packages
    @namespace_url = @user.namespace_url(@user.packages.where.not(repository_url: nil).order(:id).pick(:repository_url))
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
      @user = User.friendly.find(params[:id].downcase)
    end

    # Only allow a list of trusted parameters through.
    def user_params
      params.require(:user).permit(:name)
    end
end
