class ApplicationController < ActionController::Base
  class InvalidBrowsePage < StandardError; end
  class InvalidJuliaVersion < StandardError; end

  include Pagy::Backend
  rescue_from Pagy::OverflowError, InvalidBrowsePage, with: :browse_page_missing
  rescue_from InvalidJuliaVersion, with: -> { head :bad_request }
  rescue_from ActiveRecord::StatementInvalid, with: :interrupted_catalog_read
  rescue_from "PackageFeeds::Invalid", "CatalogCacheVersion::InvalidReceipt", with: -> { head :service_unavailable }
  skip_before_action :track_ahoy_visit, if: :read_only_preview?
  after_action :track_action, unless: :read_only_preview?
  helper_method :read_only_preview?
  helper_method :catalog_loaded_at
  helper_method :package_query
  helper_method :catalog_changes_available?, :package_navigation_params, :evidence_filter_params

  def evidence_filter_params
    params.permit(:registered, :registration, :topic, :julia_version).to_h.compact_blank.symbolize_keys
  end

  def package_navigation_params
    params.permit(:search, :s, :depender, :dependee, :min_stars, :since, :depth,
                  :registered, :registration, :topic, :build, :julia_version, :view, :sort, :order).to_h.compact_blank
  end

  def catalog_changes_available?
    root = CatalogCacheVersion.data_root.to_s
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

  def set_packages(package_scope, discovery: false)
    unfiltered = package_scope.all
    package_scope = filter_packages(unfiltered)
    cur_search = package_query
    sort = params[:sort].presence_in(PackageDiscovery::SORTS.keys - ["relevance"])
    browse_sort = sort
    if browse_sort.nil? && cur_search.blank? && package_scope.order_values.empty?
      browse_sort = @category&.name == "Trending" ? "updated" : "stars"
    end
    if browse_sort
      @package_browse_sort = browse_sort
      order = params[:order].presence_in(%w[asc desc]) || (browse_sort == "name" ? "asc" : "desc")
      package_scope = order_packages(package_scope, browse_sort, order)
    end

    return if cur_search.present? && show_name_results(package_scope, cur_search, sort, order)

    page_size = 20 if discovery
    if cur_search.present?
      runtime = RuntimeManual.lookup(cur_search)
      @runtime_manual_match = runtime if runtime && runtime_manual_in_scope?
      @search_comparison = TaskComparison.for_search(cur_search, package_scope) unless params[:depth] == "shallow"
      package_scope = if runtime && (RuntimeManual.qualified?(cur_search) || runtime["finding"])
        package_scope.none
      else
        if discovery
          window = page_size + 1 if !sort && browse_page == 1
          matches = search_packages(package_scope, unfiltered, cur_search, sorted: false, discovery: true, result_limit: window)
          sort ? order_packages(matches, sort, order, exact_query: cur_search) : matches
        else
          search_packages(package_scope, unfiltered, cur_search, sorted: sort.present?)
        end
      end
    end

    pagination = { page: browse_page, link_extra: 'data-remote="true"' }
    pagination[:items] = page_size if discovery
    @pagy, @packages = pagy_countless(package_scope, **pagination)
    if cur_search.present?
      @search_passages = EvidencePassage.for_results(@packages)
      @reviewed_search_passage_ids = EvidencePassage.reviewed_task_ids(cur_search) if @search_passages.present?
      if controller_name == "packages" && request.format.html? && @excluded_identities.blank? && !@runtime_manual_match
        if @packages.empty?
          scope = filter_packages(unfiltered)
          if params[:depth] != "shallow" && @pagy.page == 1
            @shorter_searches = EvidencePassage.shorter_topics(cur_search, scope)
          end
          if @shorter_searches.blank?
            @nearest_names = PackageDiscovery.nearest(scope, cur_search)
            @top_search_categories = Rails.cache.fetch(["search-top-categories", revision[:catalog_revision]], expires_in: 5.minutes) do
              PackageDiscovery.top_categories
            end
          end
        elsif @packages.first.try(:search_reason) == "Similar name"
          @spelling_suggestion = @packages.first&.name if PackageDiscovery.spelling_candidate?(cur_search)
        end
      end
    end
  end

  protected

  def read_only_preview?
    ENV["JULIAPACKAGES_READ_ONLY"] == "1"
  end

  def package_dependency_scope
    if params[:depender].present?
      Package.find_permalink!(params[:depender]).depending
    elsif params[:dependee].present?
      Package.find_permalink!(params[:dependee]).dependents
    else
      Package.all
    end
  end

  def order_packages(scope, sort, order, exact_query: nil)
    column = case sort
    when "downloads" then Arel.sql(PackageDiscovery::DOWNLOADS)
    when "release" then Arel.sql(PackageDiscovery::RELEASE_DATE)
    else Package.arel_table[sort]
    end
    exact_first = if exact_query && PackageSearch::NAME_OR_SLUG.match?(exact_query.downcase.delete_suffix(".jl"))
      quoted = Package.connection.quote(exact_query.downcase.delete_suffix(".jl"))
      Arel.sql("CASE WHEN lower(packages.name) = #{quoted} THEN 0 ELSE 1 END")
    end
    scope.reorder(*[exact_first, column.public_send(order).nulls_last, Package.arel_table[:id].asc].compact)
  end

  def browse_page
    page = params[:page]
    return 1 if page.nil? || (page.is_a?(String) && page.blank?)
    return page.to_i if page.is_a?(String) && page.match?(/\A0*[1-9][0-9]{0,4}\z/)

    raise InvalidBrowsePage
  end

  def interrupted_catalog_read(error)
    browse = { "packages" => %w[index], "categories" => %w[index topics show],
               "catalog" => %w[search], "evidence" => %w[index] }
    cause = error.cause
    result = cause.result if cause.is_a?(PG::Error)
    unless request.get? && !performed? && browse.fetch(controller_path, []).include?(action_name) &&
           result&.error_field(PG::Result::PG_DIAG_SQLSTATE) == "58030" &&
           result.error_field(PG::Result::PG_DIAG_MESSAGE_PRIMARY)&.end_with?(": Interrupted system call")
      raise error
    end

    Rails.logger.warn("Interrupted PostgreSQL catalog read on #{controller_path}##{action_name} request=#{request.request_id}")
    response.set_header("Retry-After", "1")
    response.set_header("Cache-Control", "no-store")
    message = "Catalog storage interrupted the read. Try again."
    if request.format.json?
      render json: { error: message }, status: :service_unavailable
    else
      render plain: message, status: :service_unavailable
    end
  end

  def browse_page_missing
    return render json: { error: "Page not found" }, status: :not_found if request.format.json?

    render "layouts/browse_page_missing", formats: [:html], status: :not_found
  end

  # The same public fields and ranking drive web results and offline browsing.
  # Leave qualified symbols, explicit IDs, legacy searches and exclusions to Rails.
  def show_name_results(scope, query, sort, order)
    return unless controller_name == "packages" && action_name == "index" && (request.format.html? || request.format == Mime::ALL)
    return if params[:depth].present? || @package_julia_version || params[:registration] == "legacy"
    return if PackageSearch.explicit_identity?(query) || RuntimeManual.qualified?(query)

    store = Rails.configuration.x.package_browser
    snapshot = CatalogCacheVersion.receipt["catalog_sha256"]
    result = if defined?(BrowserRows) && store.is_a?(BrowserRows) && snapshot &&
                Package.connection_pool.internal_metadata[CatalogImport::SNAPSHOT_KEY] == snapshot &&
                store.name_index?(snapshot)
      store.matches(snapshot, query)
    elsif snapshot
      catalog_name_matches(scope, query)
    end
    return unless result

    exact, ids = result
    exact_ids = ids.first(exact)
    if sort || package_navigation_params.except("search", "s", "sort", "order", "view").any?
      allowed = scope.where(packages: { uuid: ids })
      if sort
        ids = order_packages(allowed, sort, order, exact_query: query).pluck("packages.uuid")
      else
        eligible = allowed.reorder(nil).pluck("packages.uuid").to_set
        ids = ids.select { |id| eligible.include?(id) }
      end
      exact = (exact_ids & ids).length
    end
    return if ids.empty?

    # Both short result sets and larger searches work without JavaScript.
    pager = Pagy::Countless.new(page: browse_page, items: 72)
    window = ids.slice(pager.offset, pager.items + 1) || []
    visible = window.first(pager.items)
    selected = scope.where(packages: { uuid: visible }).reorder(nil).preload(:user).index_by(&:uuid)
    return unless selected.size == visible.size

    pager.finalize(window.size)
    @pagy = pager
    @packages = selected.values_at(*visible)
    @name_matches = { exact: exact, broader: ids.size - exact, total: ids.size }
    true
  end

  # Keep ordinary HTML search useful even when there is no prepared website index.
  # Use only the current database, with exact names first and literal wildcard characters.
  def catalog_name_matches(scope, query)
    name = query.downcase.delete_suffix(".jl")
    return unless PackageSearch::NAME_OR_SLUG.match?(name)

    active = scope.where.not(packages: { uuid: nil }).reorder(stars: :desc, id: :asc)
    exact = active.where("lower(packages.name) = ?", name).pluck("packages.uuid")
    return if exact.empty?

    pattern = "%#{Package.sanitize_sql_like(name)}%"
    broader = active.joins(:user).where.not(packages: { uuid: exact })
                    .where("packages.name ILIKE :q OR packages.description ILIKE :q OR users.name ILIKE :q", q: pattern)
                    .pluck("packages.uuid")
    [exact.size, exact + broader] if broader.any?
  end

  def search_packages(scope, unfiltered, query, sorted:, discovery: false, result_limit: nil)
    if @package_julia_version
      exact = PackageSearch.identity(unfiltered, query).where.not(uuid: nil)
      if exact.exists? && !PackageSearch.identity(scope, query).exists?
        @excluded_identities = exact.limit(5).map do |package|
          releases = CurrentEvidenceRelease.where(package_id: package.id).order(:registry, :tree)
          older = package.catalog_metadata.fetch("registrations", []).filter_map do |registration|
            version = RegistryRelease.older_julia_match(registration, package.catalog_metadata["latest_version"],
                                                        @package_julia_version)
            if version
              release_link(package, registration.dig("registry", "uuid"), version,
                           registration.dig("versions", version, "git-tree-sha1"))
            end
          end
          { name: package.name, uuid: package.uuid, url: pkg_path(package),
            older_compatible_releases: older,
            releases: releases.map { |release| release_link(package, release.registry, release.version, release.tree) } }
        end
        return scope.none
      end
    end

    return PackageDiscovery.search(scope, query, include_evidence: true, result_limit: result_limit) if discovery

    filtered = params.values_at(:registered, :registration, :topic, :build, :julia_version,
                                :depender, :dependee, :min_stars, :since).any?(&:present?)
    PackageSearch.call(scope, query, shallow: params[:depth] == "shallow", sorted: sorted,
                       runtime: @package_julia_version, filtered: filtered, result_limit: result_limit)
  end

  def release_link(package, registry, version, tree)
    { registry: registry, version: version, tree: tree,
      url: package_release_path(uuid: package.uuid, registry: registry, version: version, tree: tree,
                                julia_version: @package_julia_version) }
  end

  def filter_packages(package_scope)
    if params.key?(:julia_version) && params[:julia_version] != ""
      @package_julia_version = params[:julia_version]
      unless RegistryRelease.runtime?(@package_julia_version)
        raise InvalidJuliaVersion
      end

      compatible = CurrentEvidenceRelease.declared_compatible(@package_julia_version)
      package_scope = package_scope.where(id: compatible.select(:package_id))
    end
    if params[:since].is_a?(String) && params[:since].match?(/\A(?:0[1-9]|1[0-2])-\d{4}\z/)
      since_date = Date.strptime(params[:since], "%m-%Y") - 1.day
      package_scope = package_scope.where('updated > ?', since_date)
    end

    if (min_stars = Integer(params[:min_stars], exception: false))
      package_scope = package_scope.where("stars > ?", min_stars)
    end

    package_scope = filter_evidence_owners(package_scope)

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

  def registration_filter
    params[:registered] == "true" ? "registered" : params[:registration].presence_in(%w[registered unregistered stdlib legacy])
  end

  def reviewed_topic_filter
    topic = params[:topic]
    topic.first(200) if topic.is_a?(String) && topic.present?
  end

  def filter_evidence_owners(packages)
    packages = case registration_filter
    when "registered" then packages.where(registered: true)
    when "unregistered" then packages.where(registered: false).where.not(uuid: nil).where.not(PackageSearch::STDLIB)
    when "stdlib" then packages.where(PackageSearch::STDLIB)
    when "legacy" then packages.where(uuid: nil)
    else packages
    end
    if (topic = reviewed_topic_filter)
      labels = Label.where(category_id: Category.where(slug: topic).select(:id)).where.not(catalog_evidence: nil)
      packages = packages.where(id: labels.select(:package_id))
    end
    packages
  end

  def runtime_manual_in_scope?
    !@package_julia_version && reviewed_topic_filter.nil? && registration_filter.in?([nil, "stdlib"])
  end

  def catalog_record(uuid)
    return unless PackageSearch::UUID.match?(uuid)

    record = Package.unscoped.find_by(uuid: uuid, canonical_package_id: nil)
    return record if record

    # A clean installation has no previous package row for a retired UUID.
    pin = catalog_receipt["catalog_sha256"]
    path = snapshot_file(pin, "fixture-history.json")
    return unless path && Package.connection_pool.internal_metadata[CatalogImport::SNAPSHOT_KEY] == pin

    bytes = File.binread(path)
    return unless Digest::SHA256.hexdigest(bytes) == snapshot_manifest(pin)&.[]("fixture_history_sha256")

    history = JSON.parse(bytes)
    rows = history[uuid] if history.is_a?(Hash)
    return unless rows.is_a?(Array) && rows.any?

    valid = rows.all? do |row|
      row.is_a?(Hash) && row["uuid"] == uuid && row["name"].is_a?(String) && row["name"].present? &&
        (row.key?("registry") ? row["registry"].is_a?(Hash) && row["versions"].is_a?(Hash) : row["disposition"].present?)
    end

    return unless valid

    Package.new(uuid: uuid, name: rows.first["name"], fixture_excluded: true, registered: false,
      catalog_metadata: { "fixture_exclusion" => rows, "historical_registrations" => rows.select { |row| row.key?("registry") } }).tap(&:readonly!)
  rescue JSON::ParserError, Errno::ENOENT
    nil
  end

    def catalog_receipt
      @catalog_receipt ||= CatalogCacheVersion.receipt
    end

    def revision
      @catalog_revision ||= begin
        receipt = catalog_receipt
        pin = receipt["catalog_sha256"] || receipt["inputs_sha256"]
        { schema_version: snapshot_manifest(pin)&.[]("schema_version") || 1, catalog_revision: pin,
          catalog_loaded_at: receipt["loaded_at"] }
      end
    end

    def snapshot_manifest(id)
      path = snapshot_file(id, "manifest-compact.json") || snapshot_file(id, "manifest.json")
      return unless path

      manifest = JSON.parse(File.read(path))
      manifest if manifest.is_a?(Hash) && manifest["snapshot"] == id
    rescue JSON::ParserError, Errno::ENOENT
      nil
    end

    def package_census(package)
      return unless package.catalog_metadata["latest_version"].present?

      generation = ReleaseSelection.campaign_generation(catalog_data, revision[:catalog_revision])
      PackageCensus.read(catalog_data, package, generation) if generation
    end

    def catalog_data
      CatalogCacheVersion.data_root.to_s
    end

    def snapshot_file(id, name)
      return unless id.is_a?(String) && id.match?(/\A[a-f0-9]{64}\z/)

      path = File.join(catalog_data, "snapshots", id, name)
      path if File.file?(path)
    end

    def track_action
      ahoy.track "view", request.path_parameters
    end

end
