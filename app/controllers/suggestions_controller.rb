class SuggestionsController < ApplicationController
  RATE_LIMIT_STORE = ActiveSupport::Cache::MemoryStore.new

  prepend_before_action only: :create do
    head :forbidden if read_only_preview?
  end

  rate_limit to: 5, within: 1.minute, only: :create, name: "suggestions-minute", store: RATE_LIMIT_STORE,
             with: -> { redirect_back fallback_location: suggestions_path, alert: "Too many suggestions. Please try again in a minute." }
  rate_limit to: 30, within: 1.day, only: :create, name: "suggestions-day", store: RATE_LIMIT_STORE,
             with: -> { redirect_back fallback_location: suggestions_path, alert: "Daily suggestion limit reached. Please try again tomorrow." }

  invisible_captcha only: :create, honeypot: :sub_package_slug, on_spam: :spam_redirect

  SORTS = %w[date package category sub_category].freeze

  def index
    @sort = params[:sort].presence_in(SORTS) || "date"
    @order = params[:order].presence_in(%w[asc desc]) || (@sort == "date" ? "desc" : "asc")
    rows = Suggestion.list_rows.each_with_index.sort_by do |row, index|
      [row[@sort].to_s.downcase, index]
    end.map(&:first)
    rows.reverse! if @order == "desc"

    respond_to do |format|
      format.html do
        @pagy = Pagy.new(count: rows.size, page: browse_page)
        @suggestions = rows.slice(@pagy.offset, @pagy.items)
      end
      format.csv do
        send_data Suggestion.to_csv(rows, provenance: params[:provenance] == "true"),
                  filename: "suggestions-#{Date.current}.csv", type: "text/csv"
      end
    end
  end

  def new
    @package = Package.find_permalink!(params[:package_slug])
    raise ActiveRecord::RecordNotFound unless @package.uuid

    @suggestion = Suggestion.new(package_slug: @package.slug)
    load_categories
  end

  def create
    fields = params.expect(suggestion: [:package_slug, :package_uuid, :category_slug, :sub_category_slug, :source_url])
    @package = Package.find_permalink(fields[:package_slug].to_s)
    return head :unprocessable_entity unless @package&.uuid

    @suggestion = Suggestion.new(package_slug: @package.slug, category_slug: fields[:category_slug].presence,
                                 sub_category_slug: fields[:sub_category_slug].presence)
    @source_url = fields[:source_url].to_s.strip
    load_categories
    category = @categories.find { |item| item.slug == @suggestion.category_slug }
    sub_category = @categories.find { |item| item.slug == @suggestion.sub_category_slug }
    unless category && $category_map.key?(category.name)
      @suggestion.errors.add(:category_slug, "must be a current category")
    end
    if @suggestion.sub_category_slug && !(category && sub_category && $category_map.fetch(category.name, []).include?(sub_category.name))
      @suggestion.errors.add(:sub_category_slug, "must belong to the selected category")
    end
    if fields[:package_uuid].present? && fields[:package_uuid] != @package.uuid
      @suggestion.errors.add(:base, "The package changed. Review the package before submitting again.")
    end
    if @source_url.present? && !source_url_valid?
      @suggestion.errors.add(:base, "Enter a public HTTP or HTTPS source link.")
    end
    return invalid_submission if @suggestion.errors.any?

    @suggestion.correction_evidence = {
      uuid: @package.uuid, category: category.name, sub_category: sub_category&.name,
      source_url: @source_url.presence, repository: @package.repository_url,
      subdir: @package.catalog_metadata["subdir"], project: @package.catalog_metadata["project"],
      catalog_sha256: catalog_receipt["catalog_sha256"]
    }
    @suggestion.save!
    respond_to do |format|
      format.html { redirect_to pkg_path(@package), status: :see_other, notice: "[success] Correction submitted for review." }
      format.json do
        render json: @suggestion.as_json(only: [:id, :category_slug, :sub_category_slug, :package_slug, :created_at, :updated_at]),
               status: :created
      end
    end
  rescue ActiveRecord::RecordNotUnique
    @suggestion.errors.add(:base, "This correction is already queued for review.")
    invalid_submission
  end

  private

  def load_categories
    @categories = Category.where(name: $category_map.keys | $sub_category_map.keys).order(:name)
    @category_options = @categories.select { |item| $category_map.key?(item.name) }
    @subcategory_options = @category_options.to_h do |category|
      [category.name, @categories.filter_map { |item| [item.name, item.slug] if $category_map.fetch(category.name).include?(item.name) }]
    end.reject { |_, options| options.empty? }
  end

  def source_url_valid?
    return false if @source_url.bytesize > 2048

    uri = URI.parse(@source_url)
    uri.is_a?(URI::HTTP) && uri.hostname.present? && uri.userinfo.nil?
  rescue URI::InvalidURIError
    false
  end

  def invalid_submission
    respond_to do |format|
      format.html { render :new, status: :unprocessable_entity }
      format.json { render json: @suggestion.errors, status: :unprocessable_entity }
    end
  end

  def spam_redirect
    redirect_back fallback_location: root_path, notice: "[warning] You were flagged for suspicious activity."
  end
end
