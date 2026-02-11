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

  def self.find_permalink!(value)
    find_permalink(value) || friendly.find(value.downcase.delete_suffix(".jl"))
  end

  def repository_activity
    root = ENV.fetch("JULIAPACKAGES_DATA", "${JULIAPACKAGES_DATA}")
    catalog_metadata.fetch("registrations", []).each do |registration|
      url = registration["repository"].to_s.sub(%r{/+\z}, "").delete_suffix(".git")
      next unless url.start_with?("https://")

      path = File.join(root, "repository-activity", "#{Digest::SHA256.hexdigest(url)}.json")
      return JSON.parse(File.read(path)) if File.file?(path)
    end
    nil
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

  def verified_install_command(build = catalog_build)
    return if stdlib
    return unless build&.fetch("install", false) && build["version"] == catalog_metadata["latest_version"]
    return unless registered? && uuid

    registrations = catalog_metadata.fetch("registrations")
    trees = build_registrations(build["version"]).map { |entry| entry.dig("versions", build["version"], "git-tree-sha1") }.compact.uniq
    return if build_source_scope(build) == "tree_conflict" || trees.many?

    arguments = ["name=" + julia_literal(name), "uuid=" + julia_literal(uuid),
                 "version=" + julia_literal(build.fetch("version"))]
    add = "Pkg.add(" + arguments.join(", ") + ")"
    return add if registrations.any? { |record| record.dig("registry", "name") == "General" }

    if (url = registrations.first&.dig("registry", "url")).present?
      "Pkg.Registry.add(url=" + julia_literal(url) + ")\n" + add
    end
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

  def install_command
    if (shipped = stdlib)
      return "julia --startup-file=no -e '@assert VERSION == v\"#{shipped.fetch('julia_version')}\"; empty!(LOAD_PATH); push!(LOAD_PATH, \"@stdlib\"); using #{name}'"
    end

    registrations = catalog_metadata.fetch("registrations", [])
    general = registrations.any? { |record| record.dig("registry", "name") == "General" }
    return "Pkg.add(name=" + julia_literal(name) + ", uuid=" + julia_literal(uuid) + ")" if general && uuid
    return "Pkg.add(" + julia_literal(name) + ")" if registered && registrations.empty?

    if (registry_url = registrations.first&.dig("registry", "url")).present?
      return "Pkg.Registry.add(url=" + julia_literal(registry_url) + ")\nPkg.add(name=" + julia_literal(name) + ", uuid=" + julia_literal(uuid) + ")"
    end

    recipe = source_install_recipe
    return unless recipe

    arguments = recipe.slice("name", "uuid", "url", "rev", "subdir").compact.map { |key, value| "#{key}=#{julia_literal(value)}" }
    "Pkg.add(Pkg.PackageSpec(" + arguments.join(", ") + "))"
  end

  def source_install_recipe
    return if registered? || stdlib || fixture_excluded? || catalog_metadata.key?("fixture_exclusion")
    return if catalog_metadata.dig("source_authority", "status") == "unresolved"
    origin = repository_url.to_s.match(%r{\Ahttps://([a-zA-Z0-9.-]+\.[a-zA-Z]{2,})/([a-zA-Z0-9_~./-]+)\z})
    return if !origin || origin[1].downcase.end_with?(".local", ".internal", ".localhost") ||
      origin[2].split("/", -1).any? { |part| ["", ".", "..", ".git"].include?(part.downcase) }

    subdir = catalog_metadata["subdir"].presence
    return if subdir && (!subdir.is_a?(String) || !subdir.match?(%r{\A[A-Za-z0-9_. /-]+\z}) ||
                         subdir.split("/", -1).any? { |part| ["", ".", "..", ".git"].include?(part.downcase) })

    proof = catalog_metadata["project_declarations"]
    revision = proof["revision"] if proof.is_a?(Hash) && proof["scope"] == "verified_repository_commit" &&
      proof.values_at("repository", "subdir") == [repository_url, subdir] && proof["revision"].to_s.match?(/\A(?:[0-9a-f]{40}|[0-9a-f]{64})\z/)
    { "name" => name, "uuid" => uuid, "url" => repository_url, "rev" => revision, "subdir" => subdir,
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

    stdlib.fetch("symbols").fetch(stdlib_symbol_key).merge("uuid" => uuid)
  end

  private

  def julia_literal(value)
    value.to_json.gsub("$") { '\$' }
  end
end
