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
  friendly_id :name, use: :slugged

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
    unscoped.find_by(slug: slug) || unscoped.find_by(slug: slug.delete_suffix(".jl"))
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

  def documented_examples(include_history: false)
    current = catalog_metadata["documented_example"]
    history = catalog_metadata["historical_documented_examples"] if include_history
    [current, *history].compact.reject do |entry|
      release_identity_conflict(*entry.values_at("registry", "version", "tree"))
    end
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
      elsif feed["unclassified"].present?
        "incomplete_ranges"
      else
        "no_matching_advisory"
      end,
      advisories: release["advisory_ids"].map { |id| feed.fetch("advisories").fetch(id).merge("id" => id) },
      withdrawn: feed.fetch("withdrawn").map { |id, value| value.merge("id" => id) },
      unsupported_ranges: feed.fetch("unclassified").map { |id, value| value.merge("id" => id) }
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
