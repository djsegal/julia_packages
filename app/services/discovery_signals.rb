class DiscoverySignals
  PROJECTION_KEY = "juliapackages_explore_sha256".freeze
  WEEK = 7
  MIN_REQUESTS = 100
  EARLY_REQUESTS = 10
  MIN_MEMBERS = 5
  LIST_SIZE = 6
  REQUEST_START = "catalog_metadata->'downloads'->>'start'".freeze
  REQUEST_END = "catalog_metadata->'downloads'->>'end'".freeze
  REQUEST_COUNT = "((catalog_metadata->'downloads'->>'successful_user_requests')::bigint)".freeze
  MANIFEST_INDEX = Rails.root.join("docs/evidence/explore1400/manifests.json")

  def initialize(revision = {})
    @revision = revision
  end

  def landing(page)
    cached_projection(page) do |result|
      if result
        result[:ending] = Date.iso8601(result.fetch(:ending))
        restore_rising_dates(result)
        next result
      end
      landing_data(page)
    end
  end

  def topic_page(slug)
    topics = cached_projection(:topics) do |rows|
      rows&.to_h&.transform_values do |page|
        restore_rising_dates(page.fetch(:topic))
        page
      end
    end
    if topics
      return unless (page = topics[slug])

      coordinates = page.fetch(:examples)
      packages = Package.where(id: coordinates.pluck(:package_id)).index_by(&:id)
      passages = EvidencePassage.attributable.where(id: coordinates.pluck(:passage_id)).index_by(&:id)
      rows = coordinates.filter_map do |row|
        package = packages[row.fetch(:package_id)]
        passage = passages[row.fetch(:passage_id)]
        row.merge(package: package, passage: passage) if package && passage
      end
      [page.fetch(:topic), rows]
    elsif (result = topic(slug))
      [result, examples(result.fetch(:ids))]
    end
  end

  def ecosystem_page(owner, ids)
    featured = cached_projection(:featured_ecosystems) do |rows|
      rows&.to_h&.transform_values do |result|
        result.fetch(:activity).each do |row|
          row[:activity] = row[:activity]&.stringify_keys
        end
        result
      end
    end
    featured&.fetch(owner, nil) || ecosystem(ids)
  end

  # Run after the staged database and its snapshot files are complete.
  def precompute_landing!
    Package.transaction do
      Package.lock_slugs
      Package.connection.execute("SELECT pg_advisory_xact_lock(hashtext('catalog:passages'))")
      write_projection!
    end
  end

  def write_projection!
    path = snapshot_path("explore-v1.json")
    unless path && @revision[:catalog_loaded_at].present? &&
        Package.connection_pool.internal_metadata[CatalogImport::SNAPSHOT_KEY] == @revision[:catalog_revision]
      raise ArgumentError, "Explore requires a staged receipt matching the catalog database"
    end

    @owners = owner_groups
    data = { snapshot: @revision[:catalog_revision], loaded_at: @revision[:catalog_loaded_at],
             index: landing_data(:index), weekly: landing_data(:weekly), owners: @owners.to_a }
    data[:topics] = subjects.map do |subject|
      slug = subject.fetch(:slug)
      result = topic(slug)
      coordinates = examples(result.fetch(:ids)).map do |row|
        row.slice(:permalink, :tutorials).merge(package_id: row.fetch(:package).id, passage_id: row.fetch(:passage).id)
      end
      [slug, { topic: result, examples: coordinates }]
    end
    data[:featured_ecosystems] = @owners.first(LIST_SIZE).map do |owner, group|
      [owner, ecosystem(group.fetch(:ids))]
    end
    (data.values_at(:index, :weekly) + data[:topics].map { |_, page| page.fetch(:topic) }).each do |result|
      result.fetch(:rising).each { |row| row[:growth] = row.fetch(:growth).to_f }
    end
    Category.precompute_taxonomy_package_counts!(@revision.fetch(:catalog_revision))
    bytes = JSON.generate(data)
    File.atomic_write(path, File.dirname(path)) { |file| file.write(bytes) }
    Package.connection_pool.internal_metadata[PROJECTION_KEY] = Digest::SHA256.hexdigest(bytes)
  end
  private :write_projection!

  def self.growth(downloads)
    return unless downloads.is_a?(Hash)

    days = downloads["daily_counts"]
    start, finish = downloads.values_at("start", "end")
    return unless days.is_a?(Array) && start.is_a?(String) && finish.is_a?(String)

    ending = Date.iso8601(finish)
    return unless days.size >= 2 * WEEK && days.size == (ending - Date.iso8601(start)).to_i + 1

    sample = days.last(2 * WEEK)
    return unless sample.all? { |count| count.is_a?(Integer) && count >= 0 }

    previous, current = sample.each_slice(WEEK).map(&:sum)
    return unless previous >= MIN_REQUESTS && current > previous

    { previous: previous, current: current, growth: Rational(current - previous, previous), ending: ending }
  rescue Date::Error
    nil
  end

  def rising(scope = packages)
    window = request_window
    return [] unless window

    measured(scope).where("#{REQUEST_START} = ? AND #{REQUEST_END} = ?", *window.map(&:iso8601))
      .pluck(:id, Arel.sql("catalog_metadata->'downloads'")).filter_map do |id, downloads|
        signal = self.class.growth(downloads)
        signal.merge(id: id) if signal
      end.sort_by { |row| [-row[:growth], -row[:current], row[:id]] }.first(LIST_SIZE)
  end

  def request_ending
    request_window&.last
  end

  def usage(scope)
    return {} unless (window = request_window)

    start, ending = window.map(&:iso8601)
    measured(scope).where("#{REQUEST_START} = ? AND #{REQUEST_END} = ?", start, ending)
      .pluck(:id, Arel.sql(REQUEST_COUNT)).to_h do |id, count|
        [id, { count: count, start: start, ending: ending }]
      end
  end

  def notable(ending, days:)
    events = snapshot_rows("observations.json").select do |event|
      event["kind"] == "registry_addition" && event["first_observed_registration"] == true &&
        in_window?(event["observed_at"], ending, days)
    end.sort_by { |event| event.fetch("observed_at") }.uniq { |event| event["uuid"] }
    candidates = packages.where(registered: true, uuid: events.pluck("uuid"))
    ids = candidates.pluck(:uuid, :id).to_h
    requests = usage(candidates)
    events.filter_map do |event|
      id = ids[event["uuid"]]
      count = requests.dig(id, :count)
      next unless count && count >= EARLY_REQUESTS

      { id: id, date: event["observed_at"], requests: requests[id],
        registration_source: (event["source"] if https_url?(event["source"])) }
    end.sort_by { |row| [-row[:requests][:count], row[:id]] }.first(LIST_SIZE)
  end

  def favorites(ending)
    candidates = packages.where(updated: (ending - 29).beginning_of_day...(ending + 1).beginning_of_day)
    requests = usage(candidates)
    candidates.order(updated: :desc, id: :asc).pluck(:id, :updated).filter_map do |id, updated|
      { id: id, date: updated.iso8601, requests: requests[id] } if requests.dig(id, :count).to_i >= MIN_REQUESTS
    end.first(LIST_SIZE)
  end

  def owners
    @owners ||= cached_projection(:owners) { |groups| groups ? groups.to_h : owner_groups }
  end

  def subject_claims(scope = Label.where(package_id: packages.select(:id)))
    scope.joins(:category).where.not(catalog_evidence: nil).pluck(:package_id, "categories.slug", "categories.name", :catalog_evidence)
      .flat_map do |id, slug, name, evidence|
        Array.wrap(evidence).filter_map do |claim|
          [id, slug, name, claim["subcategory"]] if claim.is_a?(Hash) && claim["category"] == name && claim["subcategory"].present?
        end
      end.uniq
  end

  def subjects
    (@subject_claims ||= subject_claims).group_by { |_, slug, _, _| slug }.map do |slug, rows|
      { slug: slug, name: rows.first[2], count: rows.map(&:first).uniq.size }
    end.sort_by { |row| [-row[:count], row[:name]] }
  end

  def topic(slug)
    claims = (@subject_claims ||= subject_claims)
    rows = claims.select { |_, subject_slug, _, _| subject_slug == slug }
    return if rows.empty?

    ids = rows.map(&:first).uniq
    subcategories = Category.where(name: rows.map(&:last)).pluck(:name, :slug).to_h
    related = claims.group_by { |_, subject_slug, _, _| subject_slug }.filter_map do |subject_slug, claims|
      count = (claims.map(&:first) & ids).size
      { slug: subject_slug, name: claims.first[2], count: count } if subject_slug != slug && count.positive?
    end
    {
      name: rows.first[2], ids: ids, rankings: rankings(ids), rising: rising(packages.where(id: ids)),
      subcategories: rows.group_by(&:last).map { |name, claims| { name: name, slug: subcategories[name], count: claims.map(&:first).uniq.size } }
        .sort_by { |row| [-row[:count], row[:name]] },
      related: related.sort_by { |row| [-row[:count], row[:name]] }.first(LIST_SIZE)
    }
  end

  def rankings(ids)
    requests = usage(packages.where(id: ids))
    inbound = edge_counts(edges.where(depender_id: ids, dependee_id: ids), :dependee_id, :depender_id)
    used = requests.select { |_, entry| entry[:count].positive? }.keys.sort_by { |id| [-requests.fetch(id)[:count], id] }.first(LIST_SIZE)
    depended = inbound.keys.sort_by { |id| [-inbound.fetch(id), id] }.first(LIST_SIZE)
    [used, depended].map do |list|
      list.map { |id| { id: id, requests: requests[id], dependents: inbound.fetch(id, 0) } }
    end
  end

  def ecosystem(ids)
    counts = edge_counts(edges.where(depender_id: ids), :dependee_id, :depender_id)
    clusters = counts.sort_by { |id, count| [-count, id] }.filter_map do |id, count|
      { id: id, count: count, core: count * 2 > ids.size } if count >= 2
    end
    {
      rankings: rankings(ids), clusters: clusters.first(20),
      activity: packages.where(id: ids).order(updated: :desc, id: :asc).where.not(updated: nil).limit(LIST_SIZE)
        .map { |package| { id: package.id, date: package.updated.iso8601, activity: package.repository_activity } }
    }
  end

  def related(package)
    downloads = package.catalog_metadata["downloads"]
    @request_window = date_window(downloads&.values_at("start", "end"))
    outgoing = edges.where(depender_id: package.id)
    incoming = edges.where(dependee_id: package.id)
    own_claims = Label.where(package_id: package.id).where.not(catalog_evidence: nil)
    own_labels = subject_claims(own_claims).map { |_, slug, _, subcategory| [slug, subcategory] }.uniq
    own_count = usage(packages.where(id: package.id)).dig(package.id, :count).to_i
    shared = {}
    if own_count.positive? && own_labels.any?
      candidates = Label.where(category_id: own_claims.select(:category_id)).where.not(package_id: package.id)
      # Reject unrelated subcategories before loading their evidence. Keep the
      # full slug and category checks below, including legacy non-string claims.
      names = own_labels.map(&:last).uniq
      if names.all?(String)
        candidates = candidates.where(
          "jsonb_exists_any(jsonb_path_query_array(catalog_evidence, '$[*].subcategory'), ARRAY[?]::text[])", names
        )
      end
      subject_claims(candidates).each do |id, slug, _, subcategory|
        pair = [slug, subcategory]
        (shared[id] ||= Set.new) << pair if own_labels.include?(pair)
      end
    end
    comparable = shared.empty? ? {} : usage(packages.where(id: shared.keys))
    neighbors = outgoing.pluck(:dependee_id) | incoming.pluck(:depender_id)
    alternatives = comparable.filter_map do |id, requests|
      count = shared.fetch(id).size
      next unless count.positive? && !neighbors.include?(id) && requests[:count].between?(own_count.fdiv(4), own_count * 4)

      { id: id, count: count, requests: requests }
    end.sort_by { |row| [-row[:count], (row[:requests][:count] - own_count).abs, row[:id]] }
    {
      together: co_installed(package),
      alternatives: alternatives.first(LIST_SIZE),
      builds_on: dependency_highlights(outgoing, :dependee_id),
      used_by: dependency_highlights(incoming, :depender_id)
    }
  end

  def examples(ids)
    candidates = packages.where(id: ids)
    sample_size = 150
    documented = []
    # Follow the same UUID order in batches so large subjects can stop after filling the sample.
    candidates.order(:uuid).ids.each_slice(100) do |batch|
      current = EvidencePassage.release_scope(packages.where(id: batch), nil)
      documented.concat(current.where(kind: "example")
        .where("evidence_passages.tree = current_evidence_releases.tree")
        .where("locator->>'path' ~* ?", "(^|/)(docs/|README([.]|$))")
        .where("locator->>'commit' IS NOT NULL AND locator->>'source' IS NOT NULL")
        .order(:package_uuid, :id).limit(sample_size - documented.size).to_a)
      break if documented.size == sample_size
    end
    by_uuid = candidates.where(uuid: documented.map(&:package_uuid)).index_by(&:uuid)
    documented.filter_map do |passage|
      permalink = passage.public_source
      next unless permalink&.match?(/#L\d+/) && passage.evidence_kind == "example"

      next unless (package = by_uuid[passage.package_uuid])

      tutorials = package.catalog_metadata.fetch("documentation_evidence", [])
        .select { |entry| entry["role"] == "tutorial" && https_url?(entry["url"]) }.pluck("url").uniq
      { package: package, passage: passage, permalink: permalink, tutorials: tutorials }
    end.uniq { |row| row[:package].id }.first(3)
  end

  def major_releases(ending)
    events = snapshot_rows("changes.json").select do |event|
      event["tag"].to_s.match?(/\Av?[1-9]\d*\.0\.0\z/) &&
        in_window?(event["published_at"], ending, WEEK) && https_url?(event["source"])
    end
    ids = packages.where(uuid: events.pluck("uuid")).pluck(:uuid, :id).to_h
    events.filter_map do |event|
      id = ids[event["uuid"]]
      { id: id, tag: event["tag"], date: event["published_at"], source: event["source"] } if id
    end.sort_by { |row| row[:date] }.reverse.first(LIST_SIZE)
  end

  def snapshot_ending
    timestamp(@revision[:catalog_loaded_at])&.utc&.to_date || request_ending || Date.current
  end

  private

  def restore_rising_dates(result)
    result.fetch(:rising).each { |row| row[:ending] = Date.iso8601(row.fetch(:ending)) }
  end

  def cached_projection(key)
    path = snapshot_path("explore-v1.json")
    return yield unless path

    # Row IDs differ between a rebuild and an incremental import of the same snapshot.
    digest = Package.connection_pool.internal_metadata[PROJECTION_KEY]
    return yield if digest.blank?

    Rails.cache.fetch(["explore-v1", path, digest, @revision[:catalog_loaded_at], key], expires_in: 5.minutes) do
      bytes = File.binread(path) if File.file?(path)
      data = JSON.parse(bytes, symbolize_names: true) if bytes && Digest::SHA256.hexdigest(bytes) == digest
      entry = data[key] if data&.values_at(:snapshot, :loaded_at) == @revision.values_at(:catalog_revision, :catalog_loaded_at)
      yield entry
    end
  end

  def owner_groups
    packages.where.not(repository_url: [nil, ""])
      .where.not(id: Package.where(registered: false)
        .where("catalog_metadata #>> '{source_authority,status}' = 'unresolved'").select(:id))
      .pluck(:id, :repository_url).group_by { |_, url| repository_owner(url) }
      .reject { |owner, rows| owner.nil? || rows.size < MIN_MEMBERS }
      .transform_values do |rows|
        path = URI.parse(rows.first.last).path
        { name: path.split("/").reject(&:empty?)[0...-1].join("/"), ids: rows.map(&:first) }
      end.sort_by { |owner, group| [-group[:ids].size, owner] }.to_h
  end

  def landing_data(page)
    ending = snapshot_ending
    result = { ending: ending, rising: (@landing_rising ||= rising) }
    if page == :index
      result.merge(notable: notable(ending, days: 60), favorites: favorites(ending),
                   subjects: subjects, owners: owners.first(LIST_SIZE))
    else
      result.merge(notable: notable(ending, days: WEEK), releases: major_releases(ending))
    end
  end

  def request_window
    return @request_window if defined?(@request_window)

    start = Arel.sql(REQUEST_START)
    finish = Arel.sql(REQUEST_END)
    window = measured(packages).reorder(finish.desc.nulls_last, start.desc.nulls_last).pick(start, finish)
    @request_window = date_window(window)
  end

  def measured(scope)
    scope.where("#{REQUEST_START} IS NOT NULL AND #{REQUEST_END} IS NOT NULL AND #{REQUEST_COUNT} IS NOT NULL")
  end

  def date_window(window)
    window.map { |date| Date.iso8601(date) } if window&.all? { |date| date.is_a?(String) }
  rescue Date::Error
    nil
  end

  def co_installed(package)
    return [] unless MANIFEST_INDEX.size?

    index = Rails.cache.fetch("explore-manifests:#{MANIFEST_INDEX.mtime.to_i}") { JSON.parse(MANIFEST_INDEX.read) }
    matches = Hash.new { |hash, uuid| hash[uuid] = {} }
    index.fetch("manifests").each do |manifest|
      next unless manifest.fetch("packages").include?(package.uuid)

      (manifest.fetch("packages") - [package.uuid]).each do |uuid|
        matches[uuid][manifest.fetch("project")] ||= manifest.fetch("source")
      end
    end
    ids = packages.where(uuid: matches.keys).pluck(:uuid, :id).to_h
    matches.filter_map do |uuid, projects|
      id = ids[uuid]
      { id: id, count: projects.size, manifests: projects.values } if id
    end.sort_by { |row| [-row[:count], row[:id]] }.first(LIST_SIZE)
  end

  def packages
    Package.where.not(uuid: nil)
  end

  def edges
    Dependency.where(shallow: true, depender_id: packages.select(:id), dependee_id: packages.select(:id))
  end

  def edge_counts(scope, group, counted)
    scope.where("depender_id <> dependee_id").group(group).distinct.count(counted)
  end

  def dependency_highlights(scope, column)
    ids = scope.distinct.pluck(column)
    requests = usage(packages.where(id: ids))
    ids.sort_by { |id| [-requests.dig(id, :count).to_i, id] }.first(LIST_SIZE).map do |id|
      { id: id, requests: requests[id] }
    end
  end

  def repository_owner(url)
    uri = URI.parse(url)
    parts = uri.path.to_s.split("/").reject(&:empty?)
    return unless %w[http https].include?(uri.scheme) && uri.host && parts.size >= 2

    ([uri.host.downcase] + parts[0...-1].map(&:downcase)).join("/")
  rescue URI::InvalidURIError
    nil
  end

  def snapshot_rows(name)
    PackageFeeds.new(@revision[:catalog_revision]).rows(name) || []
  end

  def snapshot_path(name)
    snapshot = @revision[:catalog_revision]
    return unless snapshot.to_s.match?(/\A[a-f0-9]{64}\z/)

    File.join(ENV.fetch("JULIAPACKAGES_DATA") { Rails.root.join("data").to_s }, "snapshots", snapshot, name)
  end

  def in_window?(value, ending, days)
    date = timestamp(value)&.utc&.to_date
    date && date.between?(ending - days + 1, ending)
  end

  def timestamp(value)
    Time.iso8601(value) if value.is_a?(String)
  rescue ArgumentError
    nil
  end

  def https_url?(url)
    uri = URI.parse(url.to_s)
    uri.scheme == "https" && uri.host.present? && uri.userinfo.nil?
  rescue URI::InvalidURIError
    false
  end
end
