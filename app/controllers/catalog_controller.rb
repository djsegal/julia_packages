class CatalogController < ApplicationController
  # These git-tree-sha1 entries identify commits. Preserve the registry value for URL and receipt matching.
  COMMIT_ROOTS = {
    "1ab4d49be27132e469f36cdbaecd2f7b7439db20" => "919f6035c5269aaedb97ded10a5b59fad73b14cf",
    "3064b9660627539a6ae0609099ede7099e044d3a" => "e9fd97ec8b0cf1ffa41a3ab9c27296dbb8797125",
    "7b5ca51c6cfe1a13109af8efdbb542be40d3203a" => "fab0d06159fd7dc11281c73266efe1403a371df3",
    "84473fdad0c4b7f70f167862b4444758b7cf4d84" => "47465719e1adb8ebe666aaa01a29b8ceabbbe7d6",
    "cbb66ba9122a32533804278ccafec928bfd8ca79" => "86df5c4993d9ec8c1761a6697268e5cd4677c125",
    "f14b22b7f8ecb026275e7df50bc275e9a8d4d0a6" => "83a5594675af3b9e1315130b82c7fb125e6d979f"
  }.freeze

  OBSERVATION_KINDS = {
    "release" => "Release archive checks",
    "registry_addition" => "Registry additions",
    "registry_yank" => "Registry yanks",
    "mirror" => "Local mirror observations",
    "runtime_observation" => "Runtime observations",
    "runtime_regression" => "Measured runtime regressions"
  }.freeze
  # Per-batch label quality, built from committed JuliaPackages.jl receipts by build_label_batches.py.
  LABEL_BATCHES = Rails.root.join("docs/evidence/coverage1419/label-batches.json")

  skip_after_action :track_action
  skip_before_action :track_ahoy_visit, only: %i[search_preview opensearch]

  def index
    scope = filter_packages(Package.where.not(uuid: nil)).order(:uuid)
    if (cursor = params[:after]).present?
      valid = cursor.is_a?(String) && PackageSearch::UUID.match?(cursor)
      return head :bad_request unless valid

      scope = scope.where("uuid > ?", cursor.downcase)
    end
    packages = scope.limit(101).to_a
    next_cursor = packages.length == 101 ? packages[99].uuid : nil
    render json: revision.merge(packages: package_search_summaries(packages.first(100)), next_cursor: next_cursor)
  end

  def example_file
    package = Package.find_by!(uuid: params[:uuid])
    filename = params[:filename]
    example = package.documented_examples(include_history: true).find { |entry| entry["tree"] == params[:tree] }
    return head :not_found unless example

    contents = example.dig("files", filename)
    return head :not_found unless contents.is_a?(String)

    send_data contents, filename: filename, type: "text/plain", disposition: "attachment"
  end

  def show
    key = params[:uuid].downcase
    package = if PackageSearch::UUID.match?(key)
      record = catalog_record(key)
      return head :not_found unless record
      if record.fixture_excluded?
        return render json: revision.merge(uuid: key, status: record.excluded_project_status,
          historical_registrations: record.catalog_metadata["historical_registrations"],
          historical_source_locations: record.catalog_metadata["fixture_exclusion"]), status: :gone
      end
      record
    else
      Package.where.not(uuid: nil).find(Package.find_permalink(key)&.id)
    end
    claims = package.labels.catalog_claims
    build = package.catalog_build
    render json: summary(package).merge(revision).merge(
      downloads: package.catalog_metadata["downloads"],
      build: build, build_source_scope: package.build_source_scope(build),
      release_version_notes: package.release_version_notes.presence,
      campaign_outcome: package_census(package),
      runtime_observations: package.runtime_observations,
      cross_runtime_test: package.catalog_metadata["cross_runtime_test"],
      publisher_source_tests: package.catalog_metadata["publisher_source_tests"],
      description_review_status: package.catalog_metadata["description_review_status"],
      license_evidence: package.license_evidence,
      verified_install: package.verified_install_command(build),
      pkgeval: package.catalog_metadata["pkgeval"],
      historical_pkgeval: package.catalog_metadata["historical_pkgeval"],
      documented_example: package.documented_examples.first,
      registrations: package.catalog_metadata["registrations"],
      historical_registrations: package.catalog_metadata["historical_registrations"],
      historical_registry_observation: package.catalog_metadata["historical_registry_observation"],
      release_fields: package.catalog_metadata["release_fields"],
      bare_release_fields: package.catalog_metadata["bare_release_fields"],
      subdir: package.catalog_metadata["subdir"],
      forge: package.catalog_metadata["forge"],
      registry_origin: package.catalog_metadata["registry_origin"],
      discovery_copies: package.catalog_metadata["discovery_copies"],
      current_source_identity: package.catalog_metadata["current_source_identity"],
      publisher_observations: package.catalog_metadata["publisher_observations"],
      publisher_discovery: package.catalog_metadata["publisher_discovery"],
      manifest_dependency: package.catalog_metadata["manifest_dependency"],
      current_project_version: (package.catalog_metadata.dig("project", "version") if package.catalog_metadata["manifest_dependency"]),
      registry_source_observation: package.catalog_metadata["registry_source_observation"],
      registry_origin_redirects: package.catalog_metadata["registry_origin_redirects"],
      source_history: package.catalog_metadata["source_history"],
      archived_origins: package.catalog_metadata["archived_origins"],
      project_declarations: package.catalog_metadata["project_declarations"],
      citation_metadata: package.catalog_metadata["citation_metadata"],
      advisories: package.latest_advisory_status,
      official_advisories: package.latest_official_advisory_status,
      release_observations: package.catalog_metadata["release_observations"],
      registered_release_tag: package.registered_release_tag,
      repository_activity: package.repository_activity,
      historical_repository_activity: package.historical_repository_activity,
      publications: package.catalog_metadata["publications"],
      community_links: package.catalog_metadata["community_links"],
      downstream_references: package.catalog_metadata["downstream_references"],
      downstream_assertions: package.catalog_metadata["downstream_assertions"],
      label_review: package.catalog_metadata["label_review"],
      labels: claims,
      topic_sources: claims.filter_map { |claim| helpers.topic_source(package, claim) }
    )
  end

  SEARCH_LIMIT = 20

  def search
    query = package_query
    return head :bad_request if query.blank?

    runtime = RuntimeManual.lookup(query)
    unfiltered = Package.where.not(uuid: nil)
    scope = filter_packages(unfiltered)
    comparison = TaskComparison.for_search(query, scope) unless params[:depth] == "shallow"
    packages = if runtime && (RuntimeManual.qualified?(query) || runtime["finding"])
      []
    else
      search_packages(scope, unfiltered, query, sorted: false, result_limit: SEARCH_LIMIT).limit(SEARCH_LIMIT).to_a
    end
    passages = EvidencePassage.for_results(packages)
    reviewed_ids = passages.empty? ? [] : EvidencePassage.reviewed_task_ids(query)
    summaries = package_search_summaries(packages)
    render json: revision.merge(query: query, runtime_evidence: (runtime if runtime_manual_in_scope?), packages: packages.zip(summaries).map { |package, fields|
      result = fields.merge(match_reason: package.search_reason,
        match_evidence: package.stdlib_match || passages[package.try(:search_passage_id)]&.evidence(reviewed_task_ids: reviewed_ids))
      if (claim = package.matched_source_claim(query))
        result[:matched_source_claim] = claim.merge("url" => pkg_path(package, source_claim: claim["name"], anchor: "source-claims"))
      end
      result
    }).merge(comparison ? { comparison_guide: comparison } : {})
      .merge(@excluded_identities ? { excluded_identities: @excluded_identities, julia_version: @package_julia_version } : {})
  end

  def search_preview
    query = package_query
    return render json: { packages: [] } if query.blank?

    scope = filter_packages(package_dependency_scope)
    matches = if query.downcase.start_with?("app:")
      PackageSearch.call(scope, query, shallow: true, sorted: false)
    else
      PackageDiscovery.search(scope, query, fields: PackageDiscovery::PREVIEW_COLUMNS)
    end
    packages = matches.limit(8).to_a
    categories = PackageDiscovery.categories(packages)
    render json: { packages: packages.map { |package|
      { name: package.name, description: package.description.to_s.squish.truncate(180).presence,
        category: categories[package.id], url: pkg_path(package) }
    } }
  end

  def opensearch
    url = "#{packages_url}?search={searchTerms}"
    render xml: <<~XML, content_type: "application/opensearchdescription+xml"
      <?xml version="1.0" encoding="UTF-8"?>
      <OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
        <ShortName>Julia Packages</ShortName>
        <Description>Search the Julia package catalog</Description>
        <Url type="text/html" template="#{ERB::Util.html_escape(url)}"/>
      </OpenSearchDescription>
    XML
  end

  def jump
    query = package_query.to_s
    token = query.downcase.delete_suffix(".jl")
    explicit = PackageSearch.explicit_identity?(query)
    return render json: { scoped: [], other: [] } unless explicit || token.match?(/\A[\p{L}\p{N}_-]{2,63}\z/)

    scope = filter_packages(Package.where.not(uuid: nil))
    candidates = PackageSearch.identity(scope, query)
    exact_outside_scope = @package_julia_version && PackageSearch.identity(Package.where.not(uuid: nil), query).exists?
    unless explicit || candidates.exists? || exact_outside_scope
      pattern = Package.sanitize_sql_like(token) + "%"
      candidates = scope.where("lower(packages.name) LIKE ?", pattern)
        .order(Arel.sql("#{PackageSearch::STDLIB} DESC"), registered: :desc, name: :asc, id: :asc)
    end
    scope_slug = params[:category].first(200) if params[:category].is_a?(String)
    category = Category.find_by(slug: scope_slug) if scope_slug.present?
    scoped = category ? candidates.where(id: category.packages.reorder(nil).select(:id)).limit(6).to_a : []
    other = candidates.where.not(id: scoped.map(&:id)).limit(8 - scoped.size)
    row = ->(p) { { name: p.name, uuid: p.uuid, url: pkg_path(p), registered: p.registered } }
    render json: { scoped: scoped.map(&row), other: other.map(&row) }
  end

  def compare
    return head :bad_request unless read_julia_version

    @requested = %i[left right].map { |key| params[key].is_a?(String) ? params[key].strip.first(200) : "" }
    @requested.map!.with_index do |value, index|
      original = params[index.zero? ? :left_uuid : :right_uuid]
      if original.is_a?(String) && PackageSearch::UUID.match?(original) &&
          Package.find_by(uuid: original)&.name == value
        original
      else
        value
      end
    end
    @task = params[:task].strip.first(200).presence if params[:task].is_a?(String)
    @comparison_guides = TaskComparison.available if @requested.all?(&:blank?)
    @comparison_choices = {}
    selected = @requested.map.with_index do |value, index|
      next if value.blank?
      next PackageSearch.identity(Package.all, value).first if PackageSearch.explicit_identity?(value.downcase)

      # A shared name can have many matches. Load full metadata only for a unique winner.
      fields = %i[id name uuid repository_url slug]
      candidates = PackageSearch.identity(Package.all, value, fields: fields).to_a
      best = candidates.first
      next unless best

      tied = candidates.take_while { |entry| entry.identity_priority == best.identity_priority }
      if tied.size > 1
        @comparison_choices[index] = tied.map { |entry| entry.slice(:name, :uuid, :repository_url, :slug) }
        next
      end
      Package.find_by(id: best.id)
    end

    if params[:topic].is_a?(String) && (guide = TaskComparison::GUIDES[params[:topic]]) &&
        guide["task"] == @task && selected.all? { |package| package && guide.fetch("packages").key?(package.uuid) }
      @comparison_topic = Category.find_by(slug: params[:topic])
      @comparison_guide = params[:topic]
      if guide.fetch("packages").size > 2
        @guide_pairs = TaskComparison.available.find { |entry| entry[:id] == @comparison_guide }&.fetch(:pairs, nil)
      end
    end
    @comparison = selected.map do |package|
      next unless package

      task_evidence = TaskComparison.evidence(package, guide) if @comparison_guide
      if @task && !task_evidence && !@comparison_guide
        task_passage = EvidencePassage.search(@task, packages: Package.where(id: package.id)).first
        task_evidence = task_passage&.evidence(reviewed_task_ids: EvidencePassage.reviewed_task_ids(@task))
      end
      build = package.catalog_build
      license = package.license_evidence
      summary(package).merge(
        build: build, build_source_scope: package.build_source_scope(build),
        runtime_observations: package.runtime_observations.select { |row| !@julia_version || row["julia"] == @julia_version }.first(3),
        license: license.dig(:declaration, "declared_identifier"),
        license_evidence: license,
        julia_compatibility: (selected_julia_compatibility(package) if @julia_version),
        registry_names: package.catalog_metadata.fetch("registrations", []).filter_map { |row| row.dig("registry", "name") }.uniq,
        example: package.documented_examples.first,
        subdir: package.catalog_metadata["subdir"], direct_dependents: package.dependents.count,
        task_evidence: task_evidence
      )
    end
    respond_to do |format|
      format.html
      format.json { render json: revision.merge(task: @task, julia_version: @julia_version, packages: @comparison, choices: @comparison_choices,
                                               guides: @comparison_guides) }
    end
  end

  def release_dependents
    return head :not_found unless PackageSearch::UUID.match?(params[:uuid]) && PackageSearch::UUID.match?(params[:registry])

    @symbol = params[:symbol].presence
    after = params[:after].presence
    return head :bad_request if @symbol && (!@symbol.is_a?(String) || @symbol.size > 200 ||
      !@symbol.match?(/\A[\p{L}_][\p{L}\p{N}_]*\.@?[\p{L}_][\p{L}\p{N}_]*!?\z/))
    return head :bad_request if after && (!after.is_a?(String) || after.bytesize > 1024)
    if params[:snapshot].present? && params[:snapshot] != revision[:catalog_revision]
      return render plain: "The catalog refreshed. Reopen the release to start a new result page.", status: :conflict
    end

    @package = Package.find_by!(uuid: params[:uuid].downcase, registered: true)
    @registry = params[:registry].downcase
    @version = params[:version]
    @registration = @package.catalog_metadata.fetch("registrations", []).find { |entry| entry.dig("registry", "uuid") == @registry }
    @tree = @registration&.dig("versions", @version, "git-tree-sha1")
    return head :not_found unless @tree&.match?(/\A[a-f0-9]{40}\z/) && (params[:tree].nil? || params[:tree] == @tree)

    @commit_root = COMMIT_ROOTS[@tree]
    @release_params = { uuid: @package.uuid, registry: @registry, version: @version, tree: @tree }
    cursor_scope = [*@release_params.values, @symbol, revision[:catalog_revision]]
    verifier = Rails.application.message_verifier(:release_dependents)
    if after
      position, scope = verifier.verified(after)
      return head :bad_request unless scope == cursor_scope && PackageSearch::UUID.match?(position)
    end
    @page = ReleaseDependents.new(@package, @registry, @version).page(after: position, symbol: @symbol, tree: @tree)
    if @page[:next_cursor]
      @page[:next_cursor] = verifier.generate([@page[:next_cursor], cursor_scope])
      @next_params = @release_params.merge(symbol: @symbol, after: @page[:next_cursor], snapshot: revision[:catalog_revision])
    end
    respond_to do |format|
      format.html
      format.json do
        executed = if @page[:rows].any? { |row| row[:selected_assertions].present? }
          "selected_assertion_observed"
        elsif @page[:rows].any? { |row| Array(row[:publisher_regression_tests]).any? { |check| check.dig("phases", "test", "output_sha256").present? } }
          "publisher_test_observed"
        else
          "unmeasured"
        end
        render json: revision.merge(@page, commit_root_tree: @commit_root, dependency: @release_params, registry: @registration["registry"],
          symbol: @symbol, executed_tests: executed, next_url: (api_release_dependents_path(@next_params) if @next_params))
      end
    end
  end

  def release
    return stored_comparison if params.key?(:comparison_snapshot)

    return head :bad_request unless read_julia_version

    @package = catalog_record(params[:uuid].downcase)
    return head :not_found unless @package
    @registration = @package.catalog_metadata.fetch("registrations", []).find do |entry|
      entry.dig("registry", "uuid") == params[:registry]
    end
    @historical_registry = @registration.nil?
    @registration ||= @package.catalog_metadata.fetch("historical_registrations", []).find do |entry|
      entry.dig("registry", "uuid") == params[:registry]
    end
    @version = params[:version]
    @release = @registration&.dig("versions", @version)
    return head :not_found unless @release

    @tree = @release["git-tree-sha1"]
    @commit_root = COMMIT_ROOTS[@tree]
    return head :not_found if params[:tree] && params[:tree] != @tree
    metadata = @package.catalog_metadata
    @release_identity_conflict = @package.release_identity_conflict(params[:registry], @version, @tree)
    @release_version_note = @package.release_version_notes.find do |note|
      note.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end
    @registered_release_tag = @package.registered_release_tag(registry: params[:registry], version: @version, tree: @tree)
    @archive_declared_package = @package.catalog_package_declared_by_archive(@release_identity_conflict)
    @reviewed_topics = @package.labels.catalog_claims.select do |claim|
      evidence = claim["evidence"]
      claim["method"] == "reviewed_release_purpose" && evidence &&
        evidence.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end unless @release_identity_conflict
    @reviewed_readme_locator = Array(metadata["reviewed_readme_locators"]).find do |claim|
      claim.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end unless @release_identity_conflict
    @release_source_review = Array(metadata["release_source_reviews"]).find do |claim|
      claim.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end unless @release_identity_conflict
    @compare_version = params[:compare_version].presence
    @platform = params[:platform].presence
    return head :bad_request if @compare_version && !@compare_version.is_a?(String)
    return head :bad_request if @platform && (!@platform.is_a?(String) || @platform.bytesize > 160 || !ReleaseSelection::PLATFORM.match?(@platform))
    if @compare_version
      @compare_tree = @registration.dig("versions", @compare_version, "git-tree-sha1")
      return head :not_found unless @compare_tree && (params[:compare_tree].nil? || params[:compare_tree] == @compare_tree)
    elsif params[:compare_tree]
      return head :bad_request
    end
    @documented_example = @package.documented_examples(include_history: true, runtime: @julia_version, platform: @platform).find do |entry|
      entry.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end
    observation_path = snapshot_file(revision[:catalog_revision], "observations.json")
    @registry_events = observation_path ? JSON.parse(File.read(observation_path)).select do |event|
      event["registry_after"] && event.values_at("uuid", "registry", "version", "tree") == [@package.uuid, params[:registry], @version, @tree]
    end : []
    passages = EvidencePassage.attributable.where(package_uuid: @package.uuid, tree: @tree)
      .where("locator->>'registry' = ? AND locator->>'version' = ?", params[:registry], @version)
    @examples = passages.where(kind: "example")
      .order(Arel.sql("locator->>'path', (locator->>'first_line')::integer, id")).limit(3)
    @publisher_file = passages.where("locator->>'source_scope' = 'exact_release_locator'")
      .where("locator->>'commit' ~ '^[0-9a-f]{40}$'")
      .order(Arel.sql("(locator->>'path' = 'README.md') DESC, locator->>'path', id")).limit(8)
      .find { |passage| passage.public_source }&.evidence&.slice(
        "source", "commit", "path", "blob", "first_line", "last_line", "source_scope", "url")
    @advisories = @package.advisory_status(params[:registry], @version, @tree)
    @official_advisories = @package.official_advisory_status(params[:registry], @version, @tree) unless @historical_registry
    @declarations = RegistryRelease.declarations(@registration, @version)
    @julia_compatibility = julia_compatibility(@package, @registration, @version)
    @pkgeval = [@package.catalog_metadata["pkgeval"], *@package.catalog_metadata.fetch("historical_pkgeval", [])]
      .compact.find { |entry| entry.values_at("registry", "version", "tree") == [params[:registry], @version, @tree] }
    @publisher_test = Array(metadata["publisher_test_observations"]).find do |entry|
      entry.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end unless @release_identity_conflict
    cross_runtime = metadata["cross_runtime_test"]
    if !@release_identity_conflict && cross_runtime&.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
      @cross_runtime_test = cross_runtime
    end
    @upstream_ci = @package.catalog_metadata.fetch("upstream_ci", []).find do |entry|
      entry.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end
    @release_fields = @package.catalog_metadata.fetch("release_fields", []).find do |entry|
      entry.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end
    @bare_release_fields = @package.catalog_metadata.fetch("bare_release_fields", []).find do |entry|
      entry.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end
    @pkg_apps = @package.release_apps(@release_fields, @registration) unless @historical_registry
    @citations = @package.catalog_metadata.fetch("citation_metadata", []).select do |entry|
      entry.values_at("version", "tree") == [@version, @tree] && @release_fields &&
        (entry["registry"].nil? || entry["registry"] == params[:registry])
    end
    @release_observations = @package.catalog_metadata.fetch("release_observations", []).select do |entry|
      entry.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end
    build = @package.catalog_build(@version) unless @historical_registry
    @build_source_scope = @package.build_source_scope(build, tree: @tree)
    @local_build = build&.merge("source_scope" => @build_source_scope)
    @runtime_observations = @package.runtime_observations(@version, registry: params[:registry], tree: @tree) unless @historical_registry
    if @compare_version || @platform
      selection = ReleaseSelection.new(@package, @registration, runtime: @julia_version, platform: @platform)
      @selection = [selection.evidence(@version, compatibility: @julia_compatibility, build: build)]
      if @compare_version && @compare_version != @version
        other_build = @package.catalog_build(@compare_version) unless @historical_registry
        @selection << selection.evidence(@compare_version,
          compatibility: julia_compatibility(@package, @registration, @compare_version), build: other_build)
      end
    end
    dependency_uuids = @declarations.values_at("dependencies", "weak_dependencies").flat_map do |declarations|
      declarations[:entries].values.flatten.map { |claim| claim[:value] }
    end.grep(PackageSearch::UUID)
    @dependency_paths = Package.where(uuid: dependency_uuids).pluck(:uuid, :slug)
      .to_h { |uuid, slug| [uuid, pkg_path(slug)] }
    if !@commit_root && @tree&.match?(/\A[a-f0-9]{40}\z/)
      archive = "https://storage.julialang.net/package/#{@package.uuid}/#{@tree}"
      public_proof = @release_observations.find do |entry|
        entry["status"] == "verified_exact_tree" && entry["acquisition"] == "verified_public_archive" &&
          [archive, "#{archive}.tar.zst"].include?(entry["source"])
      end
      unavailable = @release_observations.any? do |entry|
        entry.values_at("status", "package_server_outcome").intersect?(%w[http_403 http_404 http_429 compressed_size_limit uncompressed_size_limit member_limit unsupported_member]) ||
          entry["acquisition"] == "verified_alternate_bare_mirror" ||
          (entry["acquisition"] == "verified_bare_mirror" && entry["publisher_scope"].present?)
      end
      @archive = public_proof&.fetch("source") || (archive unless unavailable)
    end
    respond_to do |format|
      format.html
      format.json { render json: revision.merge(uuid: @package.uuid, version: @version, source_tree: @tree, commit_root_tree: @commit_root,
        yanked: @release["yanked"] == true, archive: @archive, registry: @registration["registry"],
        registry_authority: @historical_registry ? "historical_fixture" : "production",
        deprecation: @registration["deprecation"],
        julia_compatibility: @julia_compatibility, release_selection: @selection,
        pkgeval: @pkgeval, upstream_ci: @upstream_ci, publisher_test: @publisher_test, cross_runtime_test: @cross_runtime_test,
        subdir: @registration["subdir"], compatibility_ranges: @registration["compat"],
        dependency_ranges: @registration["dependencies"], weak_dependency_ranges: @registration["weak_dependencies"],
        weak_compatibility_ranges: @registration["weak_compat"], declarations: @declarations,
        release_version_note: @release_version_note,
        release_fields: @release_fields, bare_release_fields: @bare_release_fields, release_identity_conflict: @release_identity_conflict,
        pkg_apps: @pkg_apps, citation_metadata: @citations, advisories: @advisories, official_advisories: @official_advisories, local_build: @local_build,
        build_source_scope: @build_source_scope, runtime_observations: @runtime_observations || [],
        source_observations: @release_observations, publisher_file: @publisher_file, registry_events: @registry_events, dependency_paths: @dependency_paths,
        registered_release_tag: @registered_release_tag,
        reviewed_topics: @reviewed_topics.presence, reviewed_readme_locator: @reviewed_readme_locator,
        source_review: @release_source_review,
        examples: @examples.map { |example| example.evidence.merge("url" => evidence_path(example.id)) })
        .merge(@archive_declared_package ? { declared_package: { uuid: @archive_declared_package.uuid,
          name: @archive_declared_package.name, url: pkg_path(@archive_declared_package) } } : {})
        .merge(@documented_example ? { documented_example: @documented_example } : {}) }
    end
  end

  def bulk
    if (path = current_archive)
      return send_snapshot_archive(revision[:catalog_revision], path)
    end

    path = File.join(catalog_data, "catalog.jsonl.gz")
    return head :not_found unless File.file?(path)

    send_file path, type: "application/gzip", disposition: "attachment"
  end

  def checksum
    id = revision[:catalog_revision]
    if (stage = ENV["JULIAPACKAGES_STAGE_ID"]).present?
      no_store
      response.set_header("X-Preview-Stage", stage)
      release = Rails.root.basename.to_s
      response.set_header("X-Preview-Revision", release) if release.match?(/\A[a-f0-9]{40}\z/)
      response.set_header("X-Preview-Database", Package.connection_pool.internal_metadata[CatalogImport::SNAPSHOT_KEY])
      response.set_header("X-Preview-Task-Ranking", ENV["JULIAPACKAGES_TASK_RANKING"] == "1" ? "1" : "0")
    end
    if snapshot_file(id, "catalog.jsonl.gz")
      return render plain: "#{id}  catalog.jsonl.gz\n"
    end

    path = File.join(catalog_data, "catalog.sha256")
    return head :not_found unless File.file?(path)

    render plain: File.read(path)
  end

  def snapshot
    path = snapshot_file(params[:id], "manifest.json")
    return head :not_found unless path

    if params[:view] == "compact"
      compact = snapshot_file(params[:id], "manifest-compact.json")
      return render json: File.read(compact) if compact

      manifest = JSON.parse(File.read(path))
      return render json: manifest.except("package_feeds").merge(package_feed_shards: manifest.fetch("package_feeds", {}).size)
    end

    render json: File.read(path)
  end

  def snapshot_bulk
    path = snapshot_file(params[:id], "catalog.jsonl.gz")
    return head :not_found unless path

    send_snapshot_archive(params[:id], path)
  end

  def snapshot_delta
    path = snapshot_file(params[:id], "delta.jsonl.gz")
    return head :not_found unless path

    send_file path, type: "application/gzip", disposition: "attachment"
  end

  def snapshot_observations
    data = PackageFeeds.new(params[:id]).bytes("observations.json")
    return head :not_found unless data

    send_data data, filename: "observations.json", type: "application/json", disposition: "inline"
  end

  def coverage
    active_revision = revision[:catalog_revision]
    path = snapshot_file(active_revision, "coverage.json") || File.join(catalog_data, "catalog-summary.json")
    return head :service_unavailable unless File.file?(path)

    @coverage = JSON.parse(File.read(path))
    @coverage["active_catalog_revision"] = active_revision
    @coverage["legacy_web_rows"] = Package.where(uuid: nil).count
    @coverage["build"]&.delete("live_census")
    if @coverage["catalog_revision"] == active_revision && (generation = @coverage.dig("registry_refresh", "active_generation"))
      live_census = ReleaseSelection.campaign_coverage(catalog_data, generation: generation, include_throughput: true)
      if live_census
        # The worker can pause or resume without publishing new counts.
        live_census = live_census.except("storage_pause_observed_at")
        if !PackageCensus.throughput_summary(live_census) && !request.format.html?
          live_census = live_census.except("started_at", "observed_at", "attempted", "roots_per_hour")
        end
        if live_census["pending"].positive? && (observed = census_storage_pause)
          live_census["storage_pause_observed_at"] = observed
        end
        (@coverage["build"] ||= {})["live_census"] = live_census
      elsif (snapshot_census = @coverage.dig("build", "census")).is_a?(Hash) &&
            snapshot_census["registry_generation"] == generation &&
            !PackageCensus.throughput_summary(snapshot_census)
        measured = ReleaseSelection.campaign_throughput(catalog_data, generation: generation)
        if PackageCensus.throughput_summary(measured)
          snapshot_census.merge!(
            "started_at" => measured["started_at"].utc.iso8601,
            "observed_at" => measured["observed_at"].utc.iso8601,
            "attempted" => measured["attempted"],
            "roots_per_hour" => measured["roots_per_hour"]
          )
        end
      end
    end
    active_census = @coverage.dig("build", "live_census") || @coverage.dig("build", "census")
    if active_census.is_a?(Hash) && (breakdown = PackageCensus.outcome_breakdown(active_census["tier_outcomes"]))
      (@coverage["build"] ||= {})["census_outcome_breakdown"] = breakdown
    end
    corpus = Rails.root.join("docs/evidence/1377s/corpus.json")
    if @coverage.dig("passage_corpus", "catalog_revision") != @coverage["active_catalog_revision"]
      @coverage["historical_passage_corpus"] = @coverage.delete("passage_corpus")
    end
    unless @coverage["passage_corpus"]
      @coverage["historical_passage_corpus"] ||= previous_passage_corpus(active_revision)
    end
    if !@coverage["passage_corpus"] && corpus.file?
      fallback = JSON.parse(corpus.read)
      field = fallback["catalog_revision"] == @coverage["active_catalog_revision"] ? "passage_corpus" : "historical_passage_corpus"
      @coverage[field] ||= fallback
    end
    @label_batches = JSON.parse(LABEL_BATCHES.read) if request.format.html? && LABEL_BATCHES.file?
    respond_to do |format|
      format.html
      format.json do
        if params[:summary] == "compact"
          @coverage.dig("mirror", "unregistered_latest_by_host")&.each_value { |host| host.delete("trees") }
        end
        # A fallback summary may describe a different snapshot than the active catalog.
        pin = @coverage["catalog_revision"]
        @coverage["schema_version"] ||= pin == active_revision ? revision[:schema_version] : snapshot_manifest(pin)&.[]("schema_version") || 1
        render json: @coverage
      end
    end
  end

  def label_batches
    return head :service_unavailable unless LABEL_BATCHES.file?

    render json: JSON.parse(LABEL_BATCHES.read)
  end

  def changes
    return unless select_feed_snapshot

    if params.key?(:uuid)
      @events = package_feed("releases")
      return if performed?
    else
      @events = PackageFeeds.new(@revision[:catalog_revision]).rows("changes.json")
      return head :service_unavailable unless @events
    end
    @package_paths = Package.unscoped.where(canonical_package_id: nil, uuid: @events.pluck("uuid")).pluck(:uuid, :slug)
      .to_h { |uuid, slug| [uuid, pkg_path(slug)] }
    respond_to do |format|
      format.html
      format.json { render json: @revision.merge(releases: @events) }
      format.atom
    end
  end

  def observations
    return unless select_feed_snapshot
    @observation_kinds = OBSERVATION_KINDS.merge("first_registration" => "First observed registrations")
    if params.key?(:kind) && params[:kind] != ""
      return head :bad_request unless @observation_kinds.key?(params[:kind])

      @feed_filter[:kind] = params[:kind]
    end

    if params.key?(:uuid)
      @observations = package_feed("observations")
      return if performed?
    else
      @observations = PackageFeeds.new(@revision[:catalog_revision]).rows("observations.json") || []
    end
    if (kind = @feed_filter[:kind])
      @observations = @observations.select do |event|
        if kind == "first_registration"
          event["kind"] == "registry_addition" && event["first_observed_registration"] == true
        else
          event["kind"] == kind
        end
      end
    end
    @observations.sort_by! { |event| Time.iso8601(event.fetch("observed_at")) }.reverse!
    respond_to do |format|
      format.html
      format.json do
        render json: @revision.merge(observations: @observations,
          self_url: observations_url(format: :json, **@feed_filter))
      end
      format.atom
    end
  end

  def sitemap
    origin = Rails.configuration.x.catalog_origin
    body = +"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
    body << '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'
    prefix = CGI.escapeHTML("#{origin}#{pkgs_path}/")
    Package.order(:id).pluck(:id, :slug).each do |id, slug|
      param = ActionDispatch::Journey::Router::Utils.escape_segment((slug.presence || id).to_s)
      body << "<url><loc>#{prefix}#{CGI.escapeHTML(param)}</loc></url>"
    end
    render body: body << "</urlset>", content_type: "application/xml"
  end

  def llms
    origin = Rails.configuration.x.catalog_origin
    snapshot_id = revision[:catalog_revision]
    snapshot_links = []
    if (path = snapshot_file(snapshot_id, "manifest.json"))
      manifest = JSON.parse(File.read(path))
      snapshot_links << "- [Current snapshot manifest](#{origin}/api/v1/snapshots/#{snapshot_id})"
      if snapshot_file(snapshot_id, "observations.json")
        snapshot_links << "- [Snapshot observations](#{origin}/api/v1/snapshots/#{snapshot_id}/observations.json)"
      end
      prior = manifest.dig("delta", "from")
      if snapshot_file(prior, "manifest.json")
        snapshot_links << "- [Previous snapshot manifest](#{origin}/api/v1/snapshots/#{prior})"
      end
    end
    bulk_links = []
    if current_archive || File.file?(File.join(catalog_data, "catalog.jsonl.gz"))
      bulk_links << "- [Bulk catalog](#{origin}/api/v1/catalog.jsonl.gz)"
    end
    if current_archive || File.file?(File.join(catalog_data, "catalog.sha256"))
      bulk_links << "- [Bulk catalog checksum](#{origin}/api/v1/catalog.sha256)"
    end
    render plain: <<~TEXT
      # JuliaPackages

      > Discover packages for the Julia language and inspect registry, install, and repository information.

      - [Package index](#{origin}#{packages_path})
      - [Categories](#{origin}#{categories_path})
      - [Package sitemap](#{origin}/sitemap.xml)
      - [Catalog API](#{origin}/api/v1/packages)
      - [Reviewed topic directory](#{origin}/api/v1/topics)
      - [Package search API](#{origin}/api/v1/search?search=Example)
      - [Declared Pkg app executable search](#{origin}/api/v1/search?search=app%3Agit-runic)
      - [Compare packages](#{origin}/compare)
      - [Comparison API](#{origin}/api/v1/compare?left=Example&right=LinearAlgebra)
      - [Verified comparison guides API](#{origin}/api/v1/compare)
      - [Owning package definitions for DSP.conv](#{origin}/api/v1/evidence?search=DSP.conv&package=DSP&scope=definitions)
      - [Owning registry release for DSP.conv](#{origin}/api/v1/releases/717857b8-e6f2-59f4-9121-6e50c889abd2/23338594-aafe-5451-b93e-139f81909106/0.8.7?tree=dd73b345b24e52d7b57550b69113261ef2d79c92)
      - [Official Julia runtime documentation for SparseArrays.sparse](#{origin}/api/v1/evidence?search=SparseArrays.sparse&package=SparseArrays&scope=documentation)
      - [Indexed definitions including downstream methods for SparseArrays.sparse](#{origin}/api/v1/evidence?search=SparseArrays.sparse&scope=definitions)
      - [Catalog coverage](#{origin}/coverage)
      - [Dated coverage API](#{origin}/api/v1/coverage)
      - [Observed registry changes](#{origin}/observations.json)
      - [Upstream release feed](#{origin}/changes.atom)
      #{(bulk_links + snapshot_links).join("\n")}

      #{'Local read-only MCP uses stdio. From the Rails checkout, run ruby bin/catalog_mcp.rb.' if Rails.env.development?}
    TEXT
  end

  def robots
    render plain: "Sitemap: #{Rails.configuration.x.catalog_origin}/sitemap.xml\n"
  end

  private

  def stored_comparison
    @snapshot = params[:comparison_snapshot]
    @uuid, @registry = params.values_at(:uuid, :registry)
    @version, @tree = params.values_at(:version, :tree)
    @compare_version, @compare_tree = params.values_at(:compare_version, :compare_tree)
    return head :bad_request unless @snapshot.is_a?(String) && ReleaseSelection::SNAPSHOT.match?(@snapshot) &&
      [@uuid, @registry].all? { |id| PackageSearch::UUID.match?(id) } &&
      [@tree, @compare_tree].all? { |tree| tree.is_a?(String) && tree.match?(/\A[a-f0-9]{40}\z/) } &&
      @compare_version.is_a?(String) && @compare_version.present?

    @difference = ReleaseSelection.snapshot_difference(catalog_data, @snapshot, @uuid, @registry,
      before: [@compare_version, @compare_tree], after: [@version, @tree])
    return head :not_found unless @difference

    respond_to do |format|
      format.html { render :stored_comparison }
      format.json do
        render json: @difference.merge(uuid: @uuid, registry: @registry, catalog_revision: @snapshot,
          schema_version: snapshot_manifest(@snapshot)&.[]("schema_version") || 1)
      end
    end
  end

  def census_storage_pause
    path = Pathname.new(catalog_data).join("build-census/laptop-pause.json")
    return unless path.file? && !path.symlink?

    state = JSON.parse(path.read(4096).to_s)
    return unless state.is_a?(Hash) && state["paused"] == true

    observed = state["observed_at"]
    now = Time.current.to_f
    Time.at(observed).utc.iso8601 if observed.is_a?(Numeric) && observed.between?(now - 60, now)
  rescue SystemCallError, JSON::ParserError
    nil
  end

  def previous_passage_corpus(active_revision)
    previous = snapshot_manifest(active_revision)&.dig("delta", "from")
    path = snapshot_file(previous, "coverage.json")
    return unless path

    coverage = JSON.parse(File.read(path))
    return unless coverage["catalog_revision"] == previous

    corpus = coverage["passage_corpus"]
    corpus if corpus && corpus["catalog_revision"] == previous
  rescue JSON::ParserError, Errno::ENOENT
    nil
  end

  def send_snapshot_archive(id, path)
    if (manifest = snapshot_manifest(id))
      response.set_header("X-Catalog-Revision", id)
      response.set_header("X-Catalog-Schema-Version", (manifest["schema_version"] || 1).to_s)
    end
    send_file path, type: "application/gzip", disposition: "attachment"
  end

  def package_search_summaries(packages)
    compact = params[:summary] == "compact"
    return packages.map { |package| summary(package, compact: compact) } unless @package_julia_version

    coordinates = CurrentEvidenceRelease.declared_compatible(@package_julia_version)
      .where(package_id: packages.map(&:id)).order(:registry, :version, :tree)
      .pluck(:package_id, :registry, :version, :tree).group_by(&:first)
    packages.map do |package|
      matches = coordinates.fetch(package.id, []).map do |_, registry, version, tree|
        { registry: registry, version: version, tree: tree,
          url: package_release_path(uuid: package.uuid, registry: registry, version: version,
                                    tree: tree, julia_version: @package_julia_version) }
      end
      summary(package, compact: compact).merge(declared_julia_compatibility: { julia_version: @package_julia_version, releases: matches })
    end
  end

  def select_feed_snapshot
    @revision = revision
    @feed_filter = {}
    return true unless params.key?(:snapshot)

    manifest = snapshot_manifest(params[:snapshot])
    unless manifest
      head :not_found
      return false
    end

    @feed_filter[:snapshot] = manifest.fetch("snapshot")
    @revision = { schema_version: manifest["schema_version"] || 1, catalog_revision: manifest.fetch("snapshot"),
                  catalog_loaded_at: manifest.fetch("observed_at") }
    true
  end

  def package_feed(kind)
    uuid = params[:uuid]
    return head :bad_request unless uuid.is_a?(String) && PackageSearch::UUID.match?(uuid)

    uuid = uuid.downcase
    scope = @feed_filter[:snapshot] ? Package.unscoped.where(canonical_package_id: nil) : Package.all
    @feed_package = scope.find_by!(uuid: uuid)
    @feed_filter[:uuid] = uuid
    history = PackageFeeds.read(@revision[:catalog_revision], uuid)
    return head :service_unavailable unless history

    @revision[:uuid] = uuid
    history.fetch(kind, [])
  end

  def current_archive
    snapshot_file(revision[:catalog_revision], "catalog.jsonl.gz")
  end

  def summary(package, compact: false)
    scope = package.verification_scope
    stdlib = package.stdlib
    stdlib = stdlib.except("symbols") if compact && stdlib
    {
      uuid: package.uuid, name: package.name, description: package.description,
      description_evidence: package.catalog_metadata["description_evidence"],
      readme: package.catalog_metadata["readme"],
      readme_source_conflict: package.catalog_metadata["readme_source_conflict"],
      release_identity_conflicts: package.catalog_metadata["release_identity_conflicts"],
      publisher_alias: package.catalog_metadata["publisher_alias"],
      registered: package.registered, stdlib: stdlib, repository: package.repository_url,
      registry_deprecations: package.registry_deprecations,
      homepage: (package.website unless stdlib), documentation: package.documentation_url,
      documentation_evidence: package.catalog_metadata["documentation_evidence"],
      source_authority: package.catalog_metadata["source_authority"], stars: package.stars, pushed_at: package.updated,
      verification: { "observed_uuid" => "unresolved", "legacy" => "legacy" }.fetch(scope, "verified"),
      verification_scope: scope,
      support_scope: package.support_scope,
      installation_url: (Package::JULIA_INSTALL_URL if package.julia_runtime?),
      downloads: package.catalog_metadata["downloads"]&.except("daily_counts"),
      latest_version: package.catalog_metadata["latest_version"],
      pkg_apps: package.current_apps,
      build: package.catalog_metadata["build"],
      build_source_scope: package.build_source_scope(package.catalog_metadata["build"]),
      upstream_ci: package.catalog_metadata["upstream_ci"],
      install: package.install_command, source_install_recipe: package.source_install_recipe,
      source_entry_issue: package.source_entry_issue, url: pkg_path(package)
    }
  end

  def read_julia_version
    return true if params[:julia_version].nil? || params[:julia_version] == ""
    return false unless RegistryRelease.runtime?(params[:julia_version])

    @julia_version = params[:julia_version]
  end

  def julia_compatibility(package, registration, version)
    registry = registration.fetch("registry")
    tree = registration.dig("versions", version, "git-tree-sha1")
    RegistryRelease.julia_compatibility(registration, version, @julia_version).merge(
      uuid: package.uuid, registry: registry, release: version, tree: tree, julia_version: @julia_version,
      url: package_release_path(uuid: package.uuid, registry: registry.fetch("uuid"), version: version, tree: tree,
                                julia_version: @julia_version))
  end

  def selected_julia_compatibility(package)
    version = package.catalog_metadata["latest_version"]
    package.build_registrations(version).map { |entry| julia_compatibility(package, entry, version) }
  end
end
