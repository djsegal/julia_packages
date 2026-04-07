class ApplicationController < ActionController::Base
  include Pagy::Backend
  after_action :track_action
  helper_method :catalog_loaded_at
  helper_method :package_query
  helper_method :catalog_changes_available?, :package_navigation_params

  def package_navigation_params
    params.permit(:search, :s, :depender, :dependee, :min_stars, :since, :depth,
                  :registered, :registration, :topic, :build, :view, :sort, :order).to_h.compact_blank
  end

  def catalog_changes_available?
    root = ENV.fetch("JULIAPACKAGES_DATA", "${JULIAPACKAGES_DATA}")
    checksum = catalog_receipt["catalog_sha256"]
    checksum&.match?(/\A[a-f0-9]{64}\z/) && File.file?(File.join(root, "snapshots", checksum, "changes.json"))
  end

  def catalog_loaded_at
    stamp = catalog_receipt["loaded_at"]
    Time.iso8601(stamp) if stamp
  end

  def package_query
    cur_search = params[:s] || params[:search]
    cur_search.strip.first(200) if cur_search.is_a?(String)
  end

  def set_packages(package_scope)
    package_scope = filter_packages(package_scope.all)
    cur_search = package_query
    sort = params[:sort].presence_in(%w[name stars updated created])
    if sort
      order = params[:order].presence_in(%w[asc desc]) || (sort == "name" ? "asc" : "desc")
      package_scope = package_scope.reorder(sort => order)
    elsif cur_search.blank? && package_scope.order_values.empty?
      package_scope = package_scope.order(@category&.name == "Trending" ? { updated: :desc } : { stars: :desc })
    end

    if cur_search.present?
      @runtime_manual_match = RuntimeManual.lookup(cur_search)
      package_scope = if @runtime_manual_match && RuntimeManual.qualified?(cur_search)
        package_scope.none
      else
        PackageSearch.call(package_scope, cur_search, shallow: params[:depth] == "shallow", sorted: sort.present?)
      end
    end

    @pagy, @packages = pagy_countless(
      package_scope, link_extra: 'data-remote="true"'
    )
    @search_passages = EvidencePassage.for_results(@packages) if cur_search.present?
  end

  protected

  def filter_packages(package_scope)
    if params[:since].is_a?(String) && params[:since].match?(/\A(?:0[1-9]|1[0-2])-\d{4}\z/)
      since_date = Date.strptime(params[:since], "%m-%Y") - 1.day
      package_scope = package_scope.where('updated > ?', since_date)
    end

    if (min_stars = Integer(params[:min_stars], exception: false))
      package_scope = package_scope.where("stars > ?", min_stars)
    end

    if params[:registered] == "true" || params[:registration] == "registered"
      package_scope = package_scope.where(registered: true)
    elsif params[:registration] == "unregistered"
      package_scope = package_scope.where(registered: false).where.not(uuid: nil).where.not(PackageSearch::STDLIB)
    elsif params[:registration] == "stdlib"
      package_scope = package_scope.where(PackageSearch::STDLIB)
    elsif params[:registration] == "legacy"
      package_scope = package_scope.where(uuid: nil)
    end

    if params[:topic].is_a?(String) && params[:topic].present?
      topic = Category.find_by(slug: params[:topic].first(200))
      package_scope = if topic
        package_scope.where(id: topic.labels.where.not(catalog_evidence: nil).select(:package_id))
      else
        package_scope.none
      end
    end

    case params[:build]
    when "current_loaded", "current_attempted"
      package_scope = package_scope.where("packages.catalog_metadata->>'current_runtime_status' = ?", params[:build].delete_prefix("current_"))
    when "loaded"
      package_scope = package_scope.where("packages.catalog_metadata->'build'->>'load' = 'true'")
    when "failed"
      package_scope = package_scope.where("packages.catalog_metadata->'build'->>'failure_class' IS NOT NULL")
    when "pending"
      package_scope = package_scope.where("packages.catalog_metadata->>'latest_version' IS NOT NULL")
        .where("packages.catalog_metadata->>'build' IS NULL")
    end
    package_scope
  end

    def catalog_receipt
      @catalog_receipt ||= begin
        root = ENV.fetch("JULIAPACKAGES_DATA", "${JULIAPACKAGES_DATA}")
        path = File.join(root, "maintenance", "catalog-refresh.json")
        File.file?(path) ? JSON.parse(File.read(path)) : {}
      end
    end

    def revision
      receipt = catalog_receipt
      { schema_version: 1, catalog_revision: receipt["catalog_sha256"] || receipt["inputs_sha256"],
        catalog_loaded_at: receipt["loaded_at"] }
    end

    def track_action
      ahoy.track "view", request.path_parameters
    end

end
