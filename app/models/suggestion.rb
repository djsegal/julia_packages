require "csv"

class Suggestion < ApplicationRecord
  ARCHIVE = Rails.root.join("db/legacy_suggestions.json")
  CSV_FIELDS = %w[package category sub_category].freeze
  PROVENANCE_FIELDS = %w[date scope uuid observation_source package_path category_path sub_category_path].freeze

  validates :package_slug, :category_slug, presence: true
  validates :package_slug, uniqueness: { scope: [:category_slug, :sub_category_slug] }, unless: :correction_evidence

  scope :pending_review, -> { where.not(correction_evidence: nil).order(:id) }

  def self.list_rows
    archive = JSON.parse(ARCHIVE.read).fetch("records").map do |row|
      row.except("subcategory", "subcategory_path").merge(
        "sub_category" => row["subcategory"], "sub_category_path" => row["subcategory_path"]
      )
    end
    packages = Package.where(uuid: archive.filter_map { |row| row["uuid"] }).index_by(&:uuid)
    archive.each do |row|
      if (package = packages[row["uuid"]])
        row["package_path"] = "/p/#{package.slug}" unless row["package_path"] == "/p/lina"
      end
    end

    submissions = all.to_a
    by_uuid = Package.where(uuid: submissions.filter_map { |row| row.correction_evidence&.[]("uuid") }).index_by(&:uuid)
    by_slug = Package.where(slug: submissions.map(&:package_slug)).index_by(&:slug)
    categories = Category.where(slug: submissions.flat_map { |row| [row.category_slug, row.sub_category_slug] }.compact).index_by(&:slug)
    archive + submissions.map do |row|
      uuid = row.correction_evidence&.[]("uuid")
      package = uuid ? by_uuid[uuid] : by_slug[row.package_slug]
      {
        "date" => row.created_at.in_time_zone("Central Time (US & Canada)").to_date.iso8601,
        "package" => package&.name || row.package_slug,
        "uuid" => uuid || package&.uuid, "scope" => "package",
        "package_path" => ("/p/#{package.slug}" if package),
        "category" => categories[row.category_slug]&.name || row.category_slug,
        "category_path" => ("/c/#{row.category_slug}" if categories[row.category_slug]),
        "sub_category" => categories[row.sub_category_slug]&.name || row.sub_category_slug,
        "sub_category_path" => ("/c/#{row.sub_category_slug}" if categories[row.sub_category_slug])
      }
    end
  end

  def self.to_csv(rows, provenance: false)
    fields = provenance ? CSV_FIELDS + PROVENANCE_FIELDS : CSV_FIELDS
    CSV.generate do |csv|
      csv << fields
      rows.each { |row| csv << row.values_at(*fields).map { |value| value || "" } }
    end
  end
end
