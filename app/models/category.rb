# == Schema Information
#
# Table name: categories
#
#  id           :bigint           not null, primary key
#  labels_count :integer
#  name         :string
#  slug         :string
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#
# Indexes
#
#  index_categories_on_labels_count  (labels_count)
#  index_categories_on_slug          (slug) UNIQUE
#
class Category < ApplicationRecord

  extend FriendlyId
  friendly_id :name, use: :slugged

  has_many :labels, dependent: :destroy
  has_many :packages, through: :labels

  def self.taxonomy_names_by_slug
    @taxonomy_names_by_slug ||= ($category_map.keys + $sub_category_map.keys).index_by(&:parameterize).freeze
  end

  def self.taxonomy_package_counts
    snapshot = CatalogCacheVersion.read&.first if Rails.application.config.action_controller.perform_caching
    Rails.cache.fetch(["taxonomy-package-counts", snapshot, Rails.application.config.taxonomy_revision],
                      expires_in: 1.minute, race_condition_ttl: 15.seconds) do
      prepared = taxonomy_counts_path(snapshot) if snapshot
      prepared&.file? ? JSON.parse(prepared.read) : query_taxonomy_package_counts
    end
  end

  def self.precompute_taxonomy_package_counts!(snapshot)
    path = taxonomy_counts_path(snapshot)
    File.atomic_write(path, path.dirname) { |file| file.write(JSON.generate(query_taxonomy_package_counts)) }
  end

  def self.reviewed_package_ids(topic)
    Label.where(category_id: where(name: topic).select(:id)).where.not(catalog_evidence: nil).select(:package_id)
  end

  def self.taxonomy_counts_path(snapshot)
    CatalogCacheVersion.data_root.join("snapshots", snapshot, "taxonomy-counts-#{Rails.application.config.taxonomy_revision}.json")
  end

  def self.query_taxonomy_package_counts
    where(name: taxonomy_names_by_slug.values).joins(:labels)
      .where.not(labels: { catalog_evidence: nil })
      .where(labels: { package_id: Package.select(:id) })
      .group(:name).distinct.count("labels.package_id")
  end

  private_class_method :taxonomy_counts_path, :query_taxonomy_package_counts

end
