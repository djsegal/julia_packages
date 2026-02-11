class CatalogController < ApplicationController
  skip_after_action :track_action

  def index
    scope = filter_packages(Package.where.not(uuid: nil)).order(:uuid)
    if (cursor = params[:after]).present?
      valid = cursor.is_a?(String) && PackageSearch::UUID.match?(cursor)
      return head :bad_request unless valid

      scope = scope.where("uuid > ?", cursor.downcase)
    end
    packages = scope.limit(101).to_a
    next_cursor = packages.length == 101 ? packages[99].uuid : nil
    render json: revision.merge(packages: packages.first(100).map { |package| summary(package) }, next_cursor: next_cursor)
  end

  def show
    key = params[:uuid].downcase
    package = if PackageSearch::UUID.match?(key)
      Package.find_by!(uuid: key)
    else
      Package.where.not(uuid: nil).find(Package.find_permalink(key)&.id)
    end
    build = package.catalog_build
    render json: summary(package).merge(revision).merge(
      build: build, build_source_scope: package.build_source_scope(build),
      verified_install: package.verified_install_command(build),
      pkgeval: package.catalog_metadata["pkgeval"],
      documented_example: package.catalog_metadata["documented_example"],
      registrations: package.catalog_metadata["registrations"],
      release_fields: package.catalog_metadata["release_fields"],
      subdir: package.catalog_metadata["subdir"],
      forge: package.catalog_metadata["forge"],
      readme: package.catalog_metadata["readme"],
      registry_origin: package.catalog_metadata["registry_origin"],
      discovery_copies: package.catalog_metadata["discovery_copies"],
      current_source_identity: package.catalog_metadata["current_source_identity"],
      project_declarations: package.catalog_metadata["project_declarations"],
      citation_metadata: package.catalog_metadata["citation_metadata"],
      advisories: package.latest_advisory_status,
      release_observations: package.catalog_metadata["release_observations"],
      repository_activity: package.repository_activity,
      publications: package.catalog_metadata["publications"],
      community_links: package.catalog_metadata["community_links"],
      downstream_references: package.catalog_metadata["downstream_references"],
      label_review: package.catalog_metadata["label_review"],
      labels: package.labels.where.not(catalog_evidence: nil).pluck(:catalog_evidence).flatten(1).uniq
    )
  end

  def search
    query = package_query
    return head :bad_request if query.blank?

    scope = filter_packages(Package.where.not(uuid: nil))
    packages = PackageSearch.call(scope, query, shallow: params[:depth] == "shallow", sorted: false).limit(20).to_a
    passages = EvidencePassage.for_results(packages)
    render json: revision.merge(query: query, packages: packages.map { |package| summary(package).merge(
      match_reason: package.search_reason, match_evidence: package.stdlib_match || passages[package.try(:search_passage_id)]&.evidence) })
  end

  def jump
    query = package_query.to_s
    token = query.downcase.delete_suffix(".jl")
    explicit = PackageSearch.explicit_identity?(query)
    return render json: { scoped: [], other: [] } unless explicit || token.match?(/\A[\p{L}\p{N}_-]{2,63}\z/)

    scope = filter_packages(Package.where.not(uuid: nil))
    candidates = PackageSearch.identity(scope, query)
    unless explicit || candidates.exists?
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
    @requested = %i[left right].map { |key| params[key].is_a?(String) ? params[key].strip.first(200) : "" }
    @task = params[:task].strip.first(200).presence if params[:task].is_a?(String)
    if params[:topic].is_a?(String) && (guide = TaskComparison::GUIDES[params[:topic]]) && guide["task"] == @task
      @comparison_topic = Category.find_by(slug: params[:topic])
    end
    @comparison_choices = {}
    @comparison = @requested.map.with_index do |value, index|
      candidates = value.present? ? PackageSearch.identity(Package.all, value).limit(12).to_a : []
      package = candidates.first
      next unless package

      if candidates.size > 1
        equally_ranked = candidates.take_while { |entry| entry.identity_priority == package.identity_priority }
        if equally_ranked.size > 1
          @comparison_choices[index] = equally_ranked.map { |entry| entry.slice(:name, :uuid, :repository_url, :slug) }
          next
        end
      end

      task_evidence = TaskComparison.evidence(package, guide) if @comparison_topic
      if @task && !task_evidence && !@comparison_topic
        task_passage = EvidencePassage.search(@task).where(package_uuid: package.uuid).first
        task_evidence = task_passage&.evidence&.merge("url" => evidence_path(task_passage.id))
      end
      build = package.catalog_build
      summary(package).merge(
        build: build, build_source_scope: package.build_source_scope(build),
        license: package.catalog_metadata.dig("forge", "licenseInfo", "spdxId"),
        registry_names: package.catalog_metadata.fetch("registrations", []).filter_map { |row| row.dig("registry", "name") }.uniq,
        example: package.catalog_metadata["documented_example"],
        subdir: package.catalog_metadata["subdir"], direct_dependents: package.dependents.count,
        task_evidence: task_evidence
      )
    end
    respond_to do |format|
      format.html
      format.json { render json: revision.merge(task: @task, packages: @comparison, choices: @comparison_choices) }
    end
  end

  def release
    @package = Package.find_by!(uuid: params[:uuid])
    @registration = @package.catalog_metadata.fetch("registrations", []).find do |entry|
      entry.dig("registry", "uuid") == params[:registry]
    end
    @version = params[:version]
    @release = @registration&.dig("versions", @version)
    return head :not_found unless @release

    @tree = @release["git-tree-sha1"]
    observation_path = snapshot_file(revision[:catalog_revision], "observations.json")
    @registry_events = observation_path ? JSON.parse(File.read(observation_path)).select do |event|
      event["registry_after"] && event.values_at("uuid", "registry", "version", "tree") == [@package.uuid, params[:registry], @version, @tree]
    end : []
    @examples = EvidencePassage.where(package_uuid: @package.uuid, tree: @tree, kind: "example")
      .where("locator->>'registry' = ? AND locator->>'version' = ?", params[:registry], @version)
      .order(Arel.sql("locator->>'path', (locator->>'first_line')::integer, id")).limit(3)
    @advisories = @package.advisory_status(params[:registry], @version, @tree)
    @declarations = RegistryRelease.declarations(@registration, @version)
    observation = @package.catalog_metadata["pkgeval"]
    @pkgeval = observation if observation && observation.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    @upstream_ci = @package.catalog_metadata.fetch("upstream_ci", []).find do |entry|
      entry.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end
    @release_fields = @package.catalog_metadata.fetch("release_fields", []).find do |entry|
      entry.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end
    @citations = @package.catalog_metadata.fetch("citation_metadata", []).select do |entry|
      entry.values_at("version", "tree") == [@version, @tree] && @release_fields
    end
    @release_observations = @package.catalog_metadata.fetch("release_observations", []).select do |entry|
      entry.values_at("registry", "version", "tree") == [params[:registry], @version, @tree]
    end
    build = @package.catalog_build(@version)
    @build_source_scope = @package.build_source_scope(build, tree: @tree)
    @local_build = build&.merge("source_scope" => @build_source_scope)
    dependency_uuids = @declarations.values_at("dependencies", "weak_dependencies").flat_map do |declarations|
      declarations[:entries].values.flatten.map { |claim| claim[:value] }
    end.grep(PackageSearch::UUID)
    @dependency_paths = Package.where(uuid: dependency_uuids).pluck(:uuid, :slug)
      .to_h { |uuid, slug| [uuid, pkg_path(slug)] }
    @archive = "https://storage.julialang.net/package/#{@package.uuid}/#{@tree}" if @tree&.match?(/\A[a-f0-9]{40}\z/)
    respond_to do |format|
      format.html
      format.json { render json: revision.merge(uuid: @package.uuid, version: @version, source_tree: @tree,
        yanked: @release["yanked"] == true, archive: @archive, registry: @registration["registry"],
        pkgeval: @pkgeval, upstream_ci: @upstream_ci,
        subdir: @registration["subdir"], compatibility_ranges: @registration["compat"],
        dependency_ranges: @registration["dependencies"], weak_dependency_ranges: @registration["weak_dependencies"],
        weak_compatibility_ranges: @registration["weak_compat"], declarations: @declarations,
        release_fields: @release_fields, citation_metadata: @citations, advisories: @advisories, local_build: @local_build,
        build_source_scope: @build_source_scope,
        source_observations: @release_observations, registry_events: @registry_events, dependency_paths: @dependency_paths,
        examples: @examples.map { |example| example.evidence.merge("url" => evidence_path(example.id)) }) }
    end
  end

  def bulk
    path = current_archive || File.join(catalog_data, "catalog.jsonl.gz")
    return head :not_found unless File.file?(path)

    send_file path, type: "application/gzip", disposition: "attachment"
  end

  def checksum
    id = revision[:catalog_revision]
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

    render json: File.read(path)
  end

  def snapshot_bulk
    path = snapshot_file(params[:id], "catalog.jsonl.gz")
    return head :not_found unless path

    send_file path, type: "application/gzip", disposition: "attachment"
  end

  def snapshot_delta
    path = snapshot_file(params[:id], "delta.jsonl.gz")
    return head :not_found unless path

    send_file path, type: "application/gzip", disposition: "attachment"
  end

  def snapshot_observations
    path = snapshot_file(params[:id], "observations.json")
    return head :not_found unless path

    send_file path, type: "application/json", disposition: "inline"
  end

  def coverage
    path = File.join(catalog_data, "catalog-summary.json")
    return head :service_unavailable unless File.file?(path)

    @coverage = JSON.parse(File.read(path))
    @coverage["legacy_web_rows"] = Package.where(uuid: nil).count
    respond_to do |format|
      format.html
      format.json { render json: @coverage }
    end
  end

  def changes
    @revision = revision
    path = snapshot_file(@revision[:catalog_revision], "changes.json")
    return head :service_unavailable unless path

    @events = JSON.parse(File.read(path))
    @package_paths = Package.where(uuid: @events.pluck("uuid")).pluck(:uuid, :slug)
      .to_h { |uuid, slug| [uuid, pkg_path(slug)] }
    respond_to do |format|
      format.html
      format.json { render json: @revision.merge(releases: @events) }
      format.atom
    end
  end

  def observations
    @revision = revision
    path = snapshot_file(@revision[:catalog_revision], "observations.json")
    @observations = path ? JSON.parse(File.read(path)) : []
    @observations.sort_by! { |event| event.fetch("observed_at") }.reverse!
    respond_to do |format|
      format.html
      format.json { render json: @revision.merge(observations: @observations) }
      format.atom
    end
  end

  def sitemap
    origin = Rails.configuration.x.catalog_origin
    body = +"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
    body << '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'
    Package.select(:id, :slug).find_each do |package|
      body << "<url><loc>#{CGI.escapeHTML("#{origin}#{pkg_path(package)}")}</loc></url>"
    end
    render body: body << "</urlset>", content_type: "application/xml"
  end

  def llms
    origin = Rails.configuration.x.catalog_origin
    snapshot_link = "- [Current snapshot manifest](#{origin}/api/v1/snapshots/#{revision[:catalog_revision]})" if current_archive
    render plain: <<~TEXT
      # JuliaPackages

      > Discover packages for the Julia language and inspect registry, install, and repository information.

      - [Package index](#{origin}#{packages_path})
      - [Categories](#{origin}#{categories_path})
      - [Package sitemap](#{origin}/sitemap.xml)
      - [Catalog API](#{origin}/api/v1/packages)
      - [Package search API](#{origin}/api/v1/search?search=Example)
      - [Compare packages](#{origin}/compare)
      - [Catalog coverage](#{origin}/coverage)
      - [Bulk catalog](#{origin}/api/v1/catalog.jsonl.gz)
      - [Bulk catalog checksum](#{origin}/api/v1/catalog.sha256)
      #{snapshot_link}
    TEXT
  end

  private

  def catalog_data
    ENV.fetch("JULIAPACKAGES_DATA", "${JULIAPACKAGES_DATA}")
  end

  def current_archive
    snapshot_file(revision[:catalog_revision], "catalog.jsonl.gz")
  end

  def snapshot_file(id, name)
    return unless id.is_a?(String) && id.match?(/\A[a-f0-9]{64}\z/)

    path = File.join(catalog_data, "snapshots", id, name)
    path if File.file?(path)
  end

  def revision
    receipt = catalog_receipt
    { schema_version: 1, catalog_revision: receipt["catalog_sha256"] || receipt["inputs_sha256"],
      catalog_loaded_at: receipt["loaded_at"] }
  end

  def summary(package)
    {
      uuid: package.uuid, name: package.name, description: package.description,
      description_evidence: package.catalog_metadata["description_evidence"],
      registered: package.registered, stdlib: package.stdlib, repository: package.repository_url,
      homepage: (package.website unless package.stdlib), documentation: package.documentation_url,
      documentation_evidence: package.catalog_metadata["documentation_evidence"],
      source_authority: package.catalog_metadata["source_authority"], stars: package.stars, pushed_at: package.updated,
      verification: package.uuid ? "verified" : "legacy",
      downloads: package.catalog_metadata["downloads"],
      latest_version: package.catalog_metadata["latest_version"],
      build: package.catalog_metadata["build"],
      build_source_scope: package.build_source_scope(package.catalog_metadata["build"]),
      upstream_ci: package.catalog_metadata["upstream_ci"],
      install: package.install_command, source_install_recipe: package.source_install_recipe, url: pkg_path(package)
    }
  end
end
