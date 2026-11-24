# == Schema Information
#
# Table name: packages
#
#  id          :bigint           not null, primary key
#  created     :datetime
#  description :string
#  github_url  :string
#  name        :string
#  registered  :boolean
#  search      :text
#  slug        :string
#  stars       :integer
#  updated     :datetime
#  website     :string
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  user_id     :bigint           not null
#
# Indexes
#
#  index_packages_on_slug     (slug) UNIQUE
#  index_packages_on_user_id  (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (user_id => users.id)
#
class Package < ApplicationRecord
  JULIA_RUNTIME_UUID = "1222c4b2-2114-5bfd-aeef-88e4692bbb3e"
  JULIA_INSTALL_URL = "https://julialang.org/downloads/"

  def julia_runtime?
    uuid == JULIA_RUNTIME_UUID
  end
  # Retired rows retain their historical slug and source metadata.
  default_scope { where(canonical_package_id: nil, fixture_excluded: false) }

  belongs_to :canonical_package, class_name: "Package", optional: true

  belongs_to :user, counter_cache: true

  extend FriendlyId
  # Package member routes expose show. The workspace has a dedicated route.
  friendly_id :slug do |config|
    config.reserved_words = []
  end

  SLUG_LOCK_ID = 301377
  SLUG_HISTORY_SCOPE = "package_permalink"
  attr_accessor :defer_slug_assignment
  around_create :assign_initial_slug, unless: -> { defer_slug_assignment || slug.present? }

  def self.lock_slugs
    connection.execute("SELECT pg_advisory_xact_lock(#{SLUG_LOCK_ID})")
  end

  def self.slug_history
    FriendlyId::Slug.where(sluggable_type: name, scope: SLUG_HISTORY_SCOPE)
  end

  def self.reserved_package_slug?(slug)
    slug == "xmlstructtools"
  end

  def self.suffixed_slug(base, uuid, id)
    hex = uuid ? uuid.delete("-") : Digest::SHA256.hexdigest(id.to_s)
    (8..hex.size).each do |length|
      candidate = "#{base}-#{hex[0, length]}"
      return candidate unless yield(candidate)
    end
    raise "No available slug for package #{id}"
  end

  def assign_initial_slug
    self.class.lock_slugs
    yield
    base = name.to_s.parameterize.presence || "package"
    taken = ->(candidate) do
      Package.reserved_package_slug?(candidate) || Package.unscoped.exists?(slug: candidate) ||
        Package.slug_history.exists?(slug: candidate) ||
        (candidate.match?(/\A\d+\z/) && Package.where.not(id: id).exists?(id: candidate))
    end
    assigned = taken.call(base) ? Package.suffixed_slug(base, uuid, id, &taken) : base
    update_columns(slug: assigned)
  end
  private :assign_initial_slug

  class SlugAssignment
    Row = Struct.new(:id, :name, :slug, :uuid, :canonical_id, :excluded, :registered, :stars, :created, :registration, :requests) do
      def base
        name.to_s.parameterize
      end

      def active?
        canonical_id.nil? && !excluded
      end

      def rank
        [registration, -requests.to_i, -stars.to_i, created ? created.to_r : Float::INFINITY, uuid || "~", id]
      end
    end

    REGISTRATION = <<~SQL.squish.freeze
      CASE WHEN catalog_metadata @> '#{PackageSearch::GENERAL}'::jsonb
             OR catalog_metadata @> '{"registrations":[{"registry":{"name":"General"}}]}'::jsonb THEN 0
           WHEN registered THEN 1 ELSE 2 END
    SQL

    attr_reader :moves, :registered_cases, :registered_resolved

    def initialize
      rows = Package.unscoped.pluck(:id, :name, :slug, :uuid, :canonical_package_id, :fixture_excluded, :registered, :stars, :created)
        .map { |values| Row.new(*values) }
      current = rows.filter_map { |row| [row.slug, row] if row.slug.present? }.to_h
      history = Package.slug_history.pluck(:slug, :sluggable_id).to_h
      by_id = rows.index_by(&:id)
      historical_owners = history.transform_values { |id| by_id[id]&.canonical_id || id }
      @history = history
      active = rows.select(&:active?)
      numeric = active.index_by { |row| row.id.to_s }
      groups = active.group_by(&:base)
      groups.delete("")
      groups.reject! { |base, group| group.one? && group.first.slug == base }
      ranked = groups.values.flatten.index_by(&:id)
      Package.unscoped.where(id: ranked.keys).pluck(:id, Arel.sql(REGISTRATION), Arel.sql(DiscoverySignals::REQUEST_COUNT))
        .each do |id, registration, requests|
          ranked.fetch(id).registration = registration
          ranked.fetch(id).requests = requests
        end
      @moves = []
      @registered_cases = @registered_resolved = 0
      assigned = {}
      losers = []

      groups.sort.each do |base, group|
        winner = group.min_by(&:rank)
        incumbent = current[base]
        historical_owner = historical_owners[base]
        reserved = Package.reserved_package_slug?(base)
        promote_alias = !reserved && incumbent&.canonical_id == winner.id &&
          (!historical_owner || historical_owner == winner.id)
        # A reviewed alias, an unrelated historical URL, or a numeric URL can already own this path.
        eligible = if incumbent
          incumbent.id == winner.id || promote_alias ||
            (!reserved && !historical_owner && incumbent.active? && incumbent.name.to_s.casecmp?(winner.name))
        else
          !reserved && [historical_owner, numeric[base]&.id].compact.all? { |id| id == winner.id }
        end
        registered_cases = if !incumbent&.active? || !incumbent.registered
          group.count { |row| row.registration < 2 && row.slug.present? && row.slug != base }
        else
          0
        end
        @registered_cases += registered_cases

        plain_owner = eligible ? winner : group.find { |row| row == incumbent }
        if eligible
          assigned[base] = winner.id
          record_move(winner, base)
          record_move(incumbent, nil) if promote_alias
          @registered_resolved += registered_cases if winner.registration < 2
        end
        losers.concat(group.reject { |row| row == plain_owner })
      end

      losers.sort_by(&:rank).each do |row|
        destination = Package.suffixed_slug(row.base, row.uuid, row.id) do |candidate|
          [current[candidate]&.id, historical_owners[candidate], assigned[candidate]].compact.any? { |id| id != row.id }
        end
        assigned[destination] = row.id
        record_move(row, destination)
      end
      @moves.sort_by! { |row, _| row.id }
    end

    def apply
      return if moves.empty?

      destinations = moves.filter_map(&:last).to_set
      history = moves.filter_map do |row, _|
        next if row.slug.blank? || @history.key?(row.slug)
        # A promoted alias keeps its reviewed owner if that package later changes slugs.
        next if destinations.include?(row.slug) && row.canonical_id.nil?

        { slug: row.slug, sluggable_id: row.id }
      end
      Package.slug_history.insert_all!(history) if history.any?
      Package.unscoped.where(id: moves.map { |row, _| row.id }).update_all(slug: nil)
      connection = Package.connection
      values = moves.filter_map do |row, destination|
        "(#{row.id}, #{connection.quote(destination)})" if destination
      end
      connection.execute(<<~SQL) if values.any?
        UPDATE packages SET slug = assignments.slug
        FROM (VALUES #{values.join(", ")}) AS assignments(id, slug)
        WHERE packages.id = assignments.id
      SQL
    end

    private

    def record_move(row, destination)
      @moves << [row, destination] if row.slug != destination
    end
  end

  def self.reassign_slugs(dry_run: false)
    transaction do
      lock_slugs
      assignment = SlugAssignment.new
      assignment.apply unless dry_run
      assignment
    end
  end

  include PgSearch::Model

  pg_search_scope :shallow_search,
    order_within_rank: "packages.updated DESC",
    against: { name: 'A', description: 'B' },
    using: { tsearch: { prefix: true } }

  has_one :readme, dependent: :destroy

  has_many :labels, dependent: :destroy
  has_many :categories, through: :labels

  has_many :depender_dependencies, class_name: "Dependency", foreign_key: "depender_id", dependent: :destroy
  has_many :dependee_dependencies, class_name: "Dependency", foreign_key: "dependee_id", dependent: :destroy

  has_many :depending, through: :depender_dependencies, source: :dependee
  has_many :dependents, through: :dependee_dependencies, source: :depender

  has_many :suggestions

  after_save :sync_current_evidence_releases, if: -> { saved_change_to_catalog_metadata? || saved_change_to_uuid? }

  def sync_current_evidence_releases
    previous_metadata = saved_change_to_catalog_metadata&.first || catalog_metadata
    previous_uuid = saved_change_to_uuid? ? uuid_before_last_save : uuid
    previous = CurrentEvidenceRelease.coordinates(previous_uuid, previous_metadata)
    current = CurrentEvidenceRelease.coordinates(uuid, catalog_metadata)
    return if previous == current

    CurrentEvidenceRelease.where(package_id: id).delete_all
    CurrentEvidenceRelease.insert_all!(current.map { |row| row.merge(package_id: id) }) if current.any?
  end
  private :sync_current_evidence_releases

  def self.aliases
    unscoped.where.not(canonical_package_id: nil)
  end

  def self.permalink_record(value)
    slug = value.downcase
    [slug, slug.delete_suffix(".jl")].uniq.each do |candidate|
      current = unscoped.find_by(slug: candidate)
      return current if current

      historical_id = slug_history.where(slug: candidate).pick(:sluggable_id)
      target = unscoped.find_by(id: historical_id) if historical_id
      if target
        return new(slug: candidate, canonical_package: target.canonical_package || target,
                   catalog_metadata: target.catalog_metadata.slice("fixture_exclusion"))
      end
    end
    nil
  end

  def self.find_permalink(value)
    record = permalink_record(value)
    return if record&.catalog_metadata&.key?("fixture_exclusion")

    record&.canonical_package || record
  end

  def excluded_project_status
    exclusions = catalog_metadata["fixture_exclusion"]
    return if exclusions.blank?

    case exclusions.map { |record| record["disposition"] }.uniq
    when ["repository_benchmark_environment"] then "historical_application_environment"
    when ["repository_generated_sample"] then "historical_generated_sample"
    else "historical_fixture"
    end
  end

  def self.find_permalink!(value)
    find_permalink(value) || friendly.find(value.downcase.delete_suffix(".jl"))
  end

  def repository_activity
    sources = activity_sources
    self.class.repository_activity_at(*sources) if sources
  end

  def activity_sources
    return if stdlib || unresolved_source? || publisher_identity_differs?

    source = activity_repository(catalog_metadata.fetch("publisher_repository", repository_url))
    alternate = activity_repository(catalog_metadata.dig("forge", "url"))
    [source, alternate].compact.uniq.select { |url| source&.casecmp?(url) }.presence
  end

  def historical_repository_activity
    return [] if stdlib

    current = activity_repository(catalog_metadata.fetch("publisher_repository", repository_url))
    registrations = catalog_metadata.values_at("registrations", "historical_registrations").compact.flatten
    registrations.filter_map do |registration|
      source = activity_repository(registration["repository"])
      next if !source || source.casecmp?(current.to_s)

      self.class.repository_activity_at(source)&.merge("registry" => registration.fetch("registry"))
    end.uniq
  end

  def verified_history_release?(record)
    registry, version, tree = record.values_at("registry", "version", "tree")
    return false unless record["uuid"] == uuid && tree.to_s.match?(/\A[a-f0-9]{40}\z/) &&
      !release_identity_conflict(registry, version, tree)

    catalog_metadata.values_at("registrations", "historical_registrations").compact.flatten.any? do |entry|
      entry.dig("registry", "uuid") == registry && entry.dig("versions", version, "git-tree-sha1") == tree
    end
  end

  def reviewed_author_declaration?(record)
    return false unless verified_history_release?(record)

    fields = Array(catalog_metadata["release_fields"]).select do |entry|
      entry.values_at("registry", "version", "tree") == record.values_at("registry", "version", "tree")
    end
    fields.empty? || fields.any? do |entry|
      entry.dig("project", "blob") == record["blob"] && entry.dig("project", "path") == record["path"]
    end
  end

  def publisher_timeline(namespace, reviewed_moves: [])
    current = activity_repository(catalog_metadata.fetch("publisher_repository", repository_url))
    moves = Array(catalog_metadata["source_history"]).select do |event|
      event["kind"] == "publisher_repository_move" &&
        (!event["uuid"] || event["uuid"] == uuid) && event.dig("destination_project", "uuid") == uuid &&
        activity_repository(event["repository"])&.casecmp?(current.to_s) &&
        event["declaration_blob"].to_s.match?(/\A[a-f0-9]{40}\z/) &&
        activity_repository(event["previous_repository"]) &&
        URI.parse(event["source"].to_s).is_a?(URI::HTTPS)
    rescue URI::InvalidURIError
      false
    end
    moves.concat(reviewed_moves.select do |move|
      verified_history_release?(move) && move.values_at("previous_repository", "repository").any? do |repository|
        namespace.namespace_url(repository)
      end
    end)
    involved = namespace.namespace_url(current) || moves.any? do |move|
      move.values_at("previous_repository", "repository").any? { |repository| namespace.namespace_url(repository) }
    end
    return unless involved

    releases = Array(catalog_metadata["release_fields"]).filter_map do |fields|
      registry, version, tree = fields.values_at("registry", "version", "tree")
      project = fields["project"]
      next unless project&.fetch("authors", nil).present? && project["blob"].to_s.match?(/\A[a-f0-9]{40}\z/) &&
        !release_identity_conflict(registry, version, tree) &&
        build_registrations(version).any? { |entry|
          entry.dig("registry", "uuid") == registry && entry.dig("versions", version, "git-tree-sha1") == tree
        }

      fields.slice("registry", "version", "tree", "observed_at").merge(project.slice("authors", "path", "blob"))
    end
    return if releases.empty? && moves.empty?

    { package: self, moves: moves.sort_by { |row| row["observed_at"].to_s }, releases: releases }
  end

  def self.activity_repository(value)
    url = value.to_s.sub(%r{/+\z}, "").delete_suffix(".git")
    uri = URI.parse(url)
    url if uri.is_a?(URI::HTTPS) && uri.host.present? && uri.path.count("/") >= 2 &&
      [uri.userinfo, uri.query, uri.fragment].all?(&:nil?)
  rescue URI::InvalidURIError
    nil
  end

  delegate :activity_repository, to: :class

  def publisher_identity_differs?
    catalog_metadata["readme_source_conflict"].present? ||
      catalog_metadata.dig("registry_source_observation", "status") == "current_project_differs"
  end

  def self.repository_activity_at(source, alternate = nil)
    return unless source

    root = ENV.fetch("JULIAPACKAGES_DATA", "${JULIAPACKAGES_DATA}")
    [source, activity_repository(alternate)].compact.uniq.each do |url|
      next unless source.casecmp?(url)

      path = File.join(root, "repository-activity", "#{Digest::SHA256.hexdigest(url)}.json")
      next unless File.file?(path)

      payload = File.binread(path, 4097)
      next if payload.bytesize > 4096

      row = JSON.parse(payload)
      next unless row.is_a?(Hash)
      # Older mirror receipts use the normalized source digest as their key.
      recorded_source = activity_repository(row.fetch("source", url))
      next unless recorded_source&.casecmp?(url) && row["revision"].to_s.match?(/\A[a-f0-9]{40}\z/)

      start, finish, observed = row.values_at("start", "end_exclusive", "observed_at")
      next unless [start, finish, observed].all? { |value| value.is_a?(String) }
      first = Date.iso8601(start)
      ending = Date.iso8601(finish)
      next unless first.monday? && ending == first + 84 && Time.iso8601(observed).utc.to_date >= ending

      weeks = row["weekly_commits"]
      next unless weeks.is_a?(Array) && weeks.size == 12 && weeks.all? { |count| count.is_a?(Integer) && count >= 0 }

      return row.merge("source" => url)
    rescue JSON::ParserError, ArgumentError, Errno::ENOENT
      next
    end
    nil
  end
  private :activity_repository, :publisher_identity_differs?

  def registry_deprecations
    catalog_metadata.fetch("registrations", []).filter_map do |registration|
      observation = registration["deprecation"]
      observation.merge("registry" => registration.fetch("registry")) if observation
    end
  end

  def catalog_build(version = catalog_metadata["latest_version"])
    julia = ENV.fetch("JULIAPACKAGES_CENSUS_JULIA", "1.13.5")
    if uuid && version.to_s.match?(/\A[\w.+-]+\z/) && julia.match?(/\A\d+\.\d+\.\d+\z/)
      root = ENV.fetch("JULIAPACKAGES_DATA", "${JULIAPACKAGES_DATA}")
      path = File.join(root, "build-census", "julia-#{julia}", "#{uuid}-#{version}.json")
      if File.file?(path)
        observation = JSON.parse(File.read(path))
        if observation.values_at("name", "uuid", "version", "julia") == [name, uuid, version, julia]
          return observation.merge("observed_at" => observation["observed_at"] || File.mtime(path).utc.iso8601)
        end
      end
    end
    build = catalog_metadata["build"]
    build if build && build["version"] == version
  rescue JSON::ParserError, Errno::ENOENT
    nil
  end

  def runtime_observations(version = catalog_metadata["latest_version"], registry: nil, tree: nil)
    return [] unless version

    catalog_metadata.fetch("runtime_observations", []).select do |row|
      row.values_at("uuid", "name", "version") == [uuid, name, version] &&
        (!registry || row.values_at("registry", "tree") == [registry, tree]) &&
        build_registrations(version).any? { |entry|
          row.values_at("registry", "tree") == [entry.dig("registry", "uuid"), entry.dig("versions", version, "git-tree-sha1")]
        }
    end
  end

  def verified_install_command(build = catalog_build)
    return if julia_runtime? || stdlib || reviewed_release_blocks_install?
    return unless build&.fetch("install", false) && build["version"] == catalog_metadata["latest_version"]
    return unless registered? && uuid

    registrations = catalog_metadata.fetch("registrations")
    trees = build_registrations(build["version"]).map { |entry| entry.dig("versions", build["version"], "git-tree-sha1") }.compact.uniq
    return if build_source_scope(build) == "tree_conflict" || trees.many?

    arguments = ["name=" + julia_literal(name), "uuid=" + julia_literal(uuid),
                 "version=v" + julia_literal(build.fetch("version"))]
    add = "Pkg.add(" + arguments.join(", ") + ")"
    return add if registrations.any? { |record| record.dig("registry", "name") == "General" }

    registry = build_registrations(build["version"]).first&.fetch("registry")
    return unless registry && build_source_scope(build) == "exact_tree_matched"

    runtime = runtime_observations(build["version"], registry: registry["uuid"], tree: trees.first).find do |entry|
      entry["runtime_status"] == "verified" && entry["environment_current"] &&
        build["platform"].present? && entry.values_at("julia", "platform") == build.values_at("julia", "platform")
    end
    "#{registry_setup(registry)}\n#{add}" if runtime && registry["url"].present?
  end

  def unresolved_source?
    catalog_metadata.dig("source_authority", "status") == "unresolved"
  end

  def matched_source_claim(query)
    return unless try(:search_reason) == "Exact disputed source claim"

    name = query.to_s.strip.downcase.delete_suffix(".jl")
    catalog_metadata.dig("source_authority", "claims").find do |claim|
      claim["name"].to_s.downcase == name && claim["revision"].to_s.match?(/\A[a-f0-9]{40}\z/)
    end
  end

  def verification_scope
    return "legacy" unless uuid
    return "registry" if registered?
    return "shipped_runtime" if stdlib
    return "observed_uuid" if unresolved_source? || repository_url.blank?

    "source_location"
  end

  def support_scope
    return "Julia runtime" if julia_runtime?

    paths = build_registrations(catalog_metadata["latest_version"]).pluck("subdir").uniq
    return unless paths.one?

    case paths.first.to_s.split("/").first
    when "example", "examples" then "Registered example project"
    when "test", "tests" then "Registered test project"
    end
  end

  def license_evidence
    version = catalog_metadata["latest_version"]
    registrations = build_registrations(version)
    releases = catalog_metadata.fetch("release_fields", []).select do |row|
      row["license_files"].present? && row["version"] == version &&
        !release_identity_conflict(*row.values_at("registry", "version", "tree")) && registrations.any? do |entry|
        row.values_at("registry", "tree") == [entry.dig("registry", "uuid"), entry.dig("versions", version, "git-tree-sha1")]
      end
    end
    declarations = releases.flat_map { |row| row.fetch("license_files").filter_map { |file|
      file["declaration"]&.merge(row.slice("registry", "version", "tree", "source"), file.slice("path", "blob"))
    } }
    identifiers = declarations.pluck("declared_identifier").uniq
    {
      forge: catalog_metadata.dig("forge", "licenseInfo"),
      releases: releases.map { |row| row.slice("registry", "version", "tree", "source", "license_files") },
      declaration: (declarations.first if identifiers.one?)
    }
  end

  def build_registrations(version)
    catalog_metadata.fetch("registrations", []).select do |entry|
      release = entry.dig("versions", version)
      release && release["git-tree-sha1"].present? && !release["yanked"]
    end
  end

  def selected_build_tree(version)
    registrations = build_registrations(version)
    selected = registrations.find { |entry| entry.dig("registry", "name") == "General" } || registrations.first
    selected&.dig("versions", version, "git-tree-sha1")
  end

  def build_source_scope(build, tree: selected_build_tree(build&.fetch("version", nil)))
    return "pending" unless build

    return "version_only" unless build["source_tree"].present? && tree.present?

    build["source_tree"] == tree ? "exact_tree_matched" : "tree_conflict"
  end

  def build_status(build)
    return "Pending" unless build
    return "Timed out" if build["failure_class"] == "timeout"
    return "Infrastructure error" if build["failure_class"].present? && build["failure_phase"].blank?
    return "Failed at #{build['failure_phase']}" if build["failure_phase"].present?
    return "Loaded" if build["load"] == true

    "Incomplete"
  end

  def build_phase_status(build, phase)
    return "Passed" if build&.fetch(phase, nil) == true
    return build["failure_class"] == "timeout" ? "Timed out" : "Failed" if build&.fetch("failure_phase", nil) == phase

    build ? "Unmeasured" : "Pending"
  end

  def reviewed_release_blocks_install?
    version = catalog_metadata["latest_version"]
    return catalog_metadata["readme_source_conflict"].present? if version.blank?

    selected_release_identity_conflict.present?
  end

  def selected_release_identity_conflict
    version = catalog_metadata["latest_version"]
    registrations = build_registrations(version)
    selected = registrations.find { |entry| entry.dig("registry", "name") == "General" } || registrations.first
    selected && release_identity_conflict(selected.dig("registry", "uuid"), version,
                                          selected.dig("versions", version, "git-tree-sha1"))
  end

  def catalog_package_declared_by_archive(conflict)
    declared_uuid = conflict&.fetch("declared_uuid", nil)
    return unless declared_uuid.is_a?(String) && PackageSearch::UUID.match?(declared_uuid)
    return if declared_uuid.casecmp?(uuid.to_s)

    Package.find_by(uuid: declared_uuid)
  end

  def release_identity_conflict(registry, version, tree)
    return unless registry.present? && version.present? && tree.present?

    catalog_metadata.fetch("release_identity_conflicts", []).find do |entry|
      entry.values_at("registry", "version", "tree") == [registry, version, tree]
    end || begin
      legacy = catalog_metadata.dig("readme_source_conflict", "release_project_conflict")
      if legacy&.values_at("registry", "release", "tree") == [registry, version, tree]
        legacy.merge("version" => version, "declared_uuid" => legacy["project_uuid"], "declared_name" => legacy["project_name"])
      end
    end
  end

  def self.release_identity_conflict_sql(owner, registry, version, tree)
    metadata = "#{owner}.catalog_metadata"
    <<~SQL.squish
      (#{metadata}->'release_identity_conflicts' @> jsonb_build_array(
        jsonb_build_object('registry', #{registry}, 'version', #{version}, 'tree', #{tree}))
       OR ARRAY[#{metadata} #>> '{readme_source_conflict,release_project_conflict,registry}',
                #{metadata} #>> '{readme_source_conflict,release_project_conflict,release}',
                #{metadata} #>> '{readme_source_conflict,release_project_conflict,tree}'] = ARRAY[#{registry}, #{version}, #{tree}])
    SQL
  end

  def documented_examples(include_history: false, runtime: nil, platform: nil)
    current = catalog_metadata["documented_example"]
    history = catalog_metadata["historical_documented_examples"] if include_history
    entries = [current, *history].compact.filter_map do |entry|
      next if release_identity_conflict(*entry.values_at("registry", "version", "tree"))

      example_observation(entry, runtime: runtime, platform: platform) ? entry : entry.except("observation")
    end
    entries.unshift(indexed_documented_example) if current.blank? && uuid.present? && persisted?
    entries.compact
  end

  def example_observation(example, runtime: nil, platform: nil)
    observation = example["observation"]
    return unless observation && observation["julia"].present? && observation["platform"].present?
    return if (runtime && observation["julia"] != runtime) || (platform && observation["platform"] != platform)

    if example["scope"] == "shipped_runtime"
      module_blob = stdlib&.fetch("module_blob", nil) || catalog_metadata.dig("description_evidence", "module_blob")
      return observation if stdlib && module_blob.present? && example["module_blob"] == module_blob &&
        observation.values_at("julia", "julia_runtime_commit") == stdlib.values_at("julia_version", "julia_commit")
      return
    end

    registry, version, tree = example.values_at("registry", "version", "tree")
    return unless (!example["uuid"] || example["uuid"] == uuid) && tree.to_s.match?(/\A[a-f0-9]{40}\z/) &&
      build_registrations(version).any? { |entry|
        entry.dig("registry", "uuid") == registry && entry.dig("versions", version, "git-tree-sha1") == tree
      }

    release = observation["release"]
    if release
      return unless observation["state"] == "verified" &&
        release.values_at("uuid", "version", "tree") == [uuid, version, tree] &&
        (!release["registry"] || release["registry"] == registry)
      return if observation["example_sha256"] && Digest::SHA256.hexdigest(example["code"].to_s) != observation["example_sha256"]
    else
      return unless observation["assertion"].present? && observation["observed_on"].present?
    end
    observation
  end

  def indexed_documented_example
    version = catalog_metadata["latest_version"]
    registrations = build_registrations(version)
    selected = registrations.find { |entry| entry.dig("registry", "name") == "General" } || registrations.first
    scope = if selected
      registry = selected.dig("registry", "uuid")
      tree = selected.dig("versions", version, "git-tree-sha1")
      EvidencePassage.attributable.where(package_uuid: uuid, tree: tree)
        .where("locator->>'registry' = ? AND locator->>'version' = ?", registry, version)
    elsif !registered?
      EvidencePassage.current_source_passages(self.class.where(id: id))
    else
      return
    end
    subdir = selected&.fetch("subdir", nil) || catalog_metadata["subdir"]
    order = [Arel.sql("locator->>'path', (locator->>'first_line')::integer, evidence_passages.id")]
    if subdir.present?
      order.unshift(Arel.sql("starts_with(locator->>'path', ?) DESC", "#{subdir}/"))
    end
    passage = scope.where(kind: "example")
      .where("locator->>'path' ~* ?", "(^|/)(docs/|README([.]|$))")
      .where("jsonb_typeof(locator->'first_line') = 'number' AND jsonb_typeof(locator->'last_line') = 'number'")
      .order(*order).limit(12).find do |entry|
      entry.evidence_kind == "example"
    end
    return unless passage

    locator = passage.locator
    locator.slice("registry", "version", "path", "blob", "commit").merge(
      "uuid" => uuid, "tree" => passage.tree, "code" => passage.excerpt,
      "source" => passage.public_source || Rails.application.routes.url_helpers.evidence_path(passage.id),
      "lines" => locator.values_at("first_line", "last_line"))
  end

  def registered_release_tag(registry: nil, version: catalog_metadata["latest_version"], tree: nil)
    evidence = catalog_metadata["registered_release_tag"]
    return unless evidence && evidence["version"] == version
    return if registry && evidence["registry"] != registry
    return if tree && evidence["tree"] != tree

    declaration = catalog_metadata.fetch("registrations", []).find do |entry|
      entry.dig("registry", "uuid") == evidence["registry"]
    end&.dig("versions", version)
    evidence if declaration && declaration["git-tree-sha1"] == evidence["tree"] && !declaration["yanked"]
  end

  def latest_repository_release_date
    return if catalog_metadata["subdir"].present?

    catalog_metadata.dig("forge", "latestRelease", "publishedAt").to_s[/\A\d{4}-\d{2}-\d{2}/]
  end

  def general_shortcut_commands
    return [] if stdlib || julia_runtime? || reviewed_release_blocks_install?
    return [] unless registered? && name.match?(/\A[A-Za-z][A-Za-z0-9_]*\z/)

    registrations = catalog_metadata.fetch("registrations", [])
    return [] unless registrations.empty? || registrations.any? { |record| record.dig("registry", "name") == "General" }

    ["] add #{name}", "using Pkg; Pkg.add(#{julia_literal(name)})"]
  end

  def install_command
    return if julia_runtime? || reviewed_release_blocks_install?

    if (shipped = stdlib)
      return "julia --startup-file=no -e '@assert VERSION == v\"#{shipped.fetch('julia_version')}\"; empty!(LOAD_PATH); push!(LOAD_PATH, \"@stdlib\"); using #{name}'"
    end

    registrations = catalog_metadata.fetch("registrations", [])
    general = registrations.any? { |record| record.dig("registry", "name") == "General" }
    return "Pkg.add(name=" + julia_literal(name) + ", uuid=" + julia_literal(uuid) + ")" if general && uuid
    return "Pkg.add(" + julia_literal(name) + ")" if registered && registrations.empty?

    if (registry = registrations.first&.fetch("registry", nil)) && registry["url"].present?
      return "#{registry_setup(registry)}\nPkg.add(name=#{julia_literal(name)}, uuid=#{julia_literal(uuid)})"
    end

    recipe = source_install_recipe
    return unless recipe

    arguments = recipe.slice("name", "uuid", "url", "rev", "subdir").compact.map { |key, value| "#{key}=#{julia_literal(value)}" }
    "Pkg.add(Pkg.PackageSpec(" + arguments.join(", ") + "))"
  end

  def registry_setup(registry)
    url = julia_literal(registry.fetch("url"))
    # GenAstro's published installation instructions add General for dependencies.
    if registry["uuid"] == "ddc933a4-c310-44a3-8ada-c87ff420b2dd"
      return "Pkg.Registry.add([Pkg.RegistrySpec(name=\"General\"), Pkg.RegistrySpec(url=#{url})])"
    end

    "Pkg.Registry.add(url=#{url})"
  end
  private :registry_setup

  def release_apps(fields, registration)
    declaration = fields&.fetch("pkg_apps", nil)
    return unless declaration.present?

    registry, version, tree = fields.values_at("registry", "version", "tree")
    return if release_identity_conflict(registry, version, tree)
    release = registration.fetch("versions").fetch(version)
    trees = build_registrations(version).map { |entry| entry.dig("versions", version, "git-tree-sha1") }.uniq
    recipe = if registry == "23338594-aafe-5451-b93e-139f81909106" && !release["yanked"] && trees == [tree]
      "import Pkg\nPkg.Apps.add(uuid=#{julia_literal(uuid)}, version=VersionNumber(#{julia_literal(version)}))"
    end
    declaration.merge("registry" => registry, "version" => version, "tree" => tree,
      "source" => fields.fetch("source"), "install_recipe" => recipe, "execution" => "unmeasured")
  end

  def current_apps
    version = catalog_metadata["latest_version"]
    catalog_metadata.fetch("release_fields", []).filter_map do |fields|
      next unless fields["version"] == version && fields["pkg_apps"]

      registration = catalog_metadata.fetch("registrations", []).find do |entry|
        release = entry.dig("versions", version)
        entry.dig("registry", "uuid") == fields["registry"] &&
          release&.fetch("git-tree-sha1") == fields["tree"] && !release["yanked"]
      end
      release_apps(fields, registration) if registration
    end
  end

  def source_install_recipe
    return if julia_runtime? || registered? || stdlib || fixture_excluded? || catalog_metadata.key?("fixture_exclusion")
    return if unresolved_source? || catalog_metadata.dig("project_declarations", "scope") == "verified_workspace_commit"
    origin = repository_url.to_s.match(%r{\Ahttps://([a-zA-Z0-9.-]+\.[a-zA-Z]{2,})/([a-zA-Z0-9_~./-]+)\z})
    return if !origin || origin[1].downcase.end_with?(".local", ".internal", ".localhost") ||
      origin[2].split("/", -1).any? { |part| ["", ".", "..", ".git"].include?(part.downcase) }

    subdir = catalog_metadata["subdir"].presence
    return if subdir && (!subdir.is_a?(String) || !subdir.match?(%r{\A[A-Za-z0-9_. /-]+\z}) ||
                         subdir.split("/", -1).any? { |part| ["", ".", "..", ".git"].include?(part.downcase) })

    proof = catalog_metadata["project_declarations"]
    revision = proof["revision"] if proof.is_a?(Hash) && proof["scope"] == "verified_repository_commit" &&
      proof.values_at("repository", "subdir") == [repository_url, subdir] && proof["revision"].to_s.match?(/\A(?:[0-9a-f]{40}|[0-9a-f]{64})\z/)
    url = repository_url
    if revision && url.match?(%r{\Ahttps://gitlab\.emse\.fr/pierrat/[a-zA-Z0-9_-]+\.jl\z})
      url += ".git"
    end
    { "name" => name, "uuid" => uuid, "url" => url, "rev" => revision, "subdir" => subdir,
      "status" => revision ? "verified_commit" : "moving_checkout" }
  end

  def stdlib
    catalog_metadata["stdlib"]
  end

  def documentation_url
    shipped_manual = stdlib&.fetch("documentation")
    return shipped_manual if shipped_manual && shipped_manual != stdlib["source"]

    catalog_metadata.fetch("documentation_evidence", []).find { |entry| entry["role"] == "manual" }&.fetch("url")
  end

  def official_advisory_status(registry, version, tree)
    feed = catalog_metadata["official_advisories"]
    release = feed&.dig("releases", version)
    return unless tree && release && release["tree"] == tree && registry == feed["registry"]

    {
      version: version, tree: tree, registry: registry, source: feed["source"], observed_at: feed["observed_at"],
      registry_generation: feed["registry_generation"], source_revision: feed["source_revision"],
      feed_sha256: feed["feed_sha256"],
      match_status: if release["advisory_ids"].present?
        "matched"
      elsif feed["identity_review"].present?
        "identity_review"
      elsif feed["unclassified"].present?
        "incomplete_ranges"
      else
        "no_matching_advisory"
      end,
      advisories: release["advisory_ids"].map { |id| feed.fetch("advisories").fetch(id).merge("id" => id) },
      withdrawn: feed.fetch("withdrawn").map { |id, value| value.merge("id" => id) },
      unsupported_ranges: feed.fetch("unclassified").map { |id, value| value.merge("id" => id) },
      identity_review: feed.fetch("identity_review", {}).map { |id, value| value.merge("id" => id) }
    }
  end

  def latest_official_advisory_status
    registry = catalog_metadata.dig("official_advisories", "registry")
    return unless registry

    version = catalog_metadata["latest_version"]
    entry = catalog_metadata.fetch("registrations").find { |item| item.dig("registry", "uuid") == registry }
    official_advisory_status(registry, version, entry&.dig("versions", version, "git-tree-sha1"))
  end

  def advisory_status(registry, version, tree)
    pilot = catalog_metadata["advisory_pilot"]
    release = pilot&.dig("releases", version)
    return unless tree && release && release["tree"] == tree && registry == pilot["registry"]

    { version: version, tree: tree, registry: registry, source: pilot["source"], observed_at: pilot["observed_at"],
      feed_sha256: pilot["feed_sha256"],
      advisories: release["advisory_ids"].map { |id| pilot.fetch("advisories").fetch(id).merge("id" => id) } }
  end

  def latest_advisory_status
    registry = catalog_metadata.dig("advisory_pilot", "registry")
    return unless registry

    version = catalog_metadata["latest_version"]
    registration = catalog_metadata.fetch("registrations").find { |entry| entry.dig("registry", "uuid") == registry }
    advisory_status(registry, version, registration&.dig("versions", version, "git-tree-sha1"))
  end

  def stdlib_match
    return unless has_attribute?(:stdlib_symbol_key) && stdlib_symbol_key

    stdlib_symbol(stdlib_symbol_key)
  end

  def self.with_stdlib_symbol(query)
    return none unless query.match?(/\A[\p{L}_][\p{L}\p{N}_]*\.(?:@?[\p{L}_][\p{L}\p{N}_]*!?|:[^\s]+?)(?:-tuple\{.*\})?\z/i)

    binding = query.downcase.split("-tuple{", 2).first
    records = where("packages.catalog_metadata->'stdlib'->'symbols'->? IS NOT NULL", binding)
    namespace = binding.split(".", 2).first
    records = records.where("lower(packages.name) = ?", namespace) unless %w[base core].include?(namespace)
    if binding != query.downcase
      records = records.where(<<~SQL.squish, binding, binding, query.downcase)
        EXISTS (SELECT 1 FROM jsonb_array_elements(
          COALESCE(packages.catalog_metadata->'stdlib'->'symbols'->?->'overloads', '[]'::jsonb) ||
          jsonb_path_query_array(packages.catalog_metadata->'stdlib'->'symbols'->?, '$.case_variants[*].overloads[*]')
        ) AS overload
                WHERE lower(overload->>'anchor') = ?)
      SQL
    end
    records
  end

  def stdlib_symbol(query)
    binding = query.sub(/-tuple\{.*\}\z/i, "")
    record = stdlib&.dig("symbols", binding.downcase)
    return unless record

    record = record.fetch("case_variants", []).find { |variant| variant["symbol"] == binding } || record
    if binding != query
      selected = record.fetch("overloads", []).find { |overload| overload["anchor"].casecmp?(query) }
      return unless selected

      record = record.merge("source" => selected["url"], "signature" => selected["signature"])
    end
    record.merge("uuid" => uuid, "name" => name, "url" => record["source"])
  end

  private

  def julia_literal(value)
    value.to_json.gsub("$") { '\$' }
  end
end
