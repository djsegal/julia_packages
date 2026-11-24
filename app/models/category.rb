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
    Rails.cache.fetch(["taxonomy-package-counts", Rails.application.config.taxonomy_revision],
                      expires_in: 1.minute, race_condition_ttl: 15.seconds) do
      where(name: taxonomy_names_by_slug.values).joins(:labels)
        .where.not(labels: { catalog_evidence: nil })
        .where(labels: { package_id: Package.select(:id) })
        .group(:name).distinct.count("labels.package_id")
    end
  end

  def self.reviewed_package_ids(topic)
    Label.where(category_id: where(name: topic).select(:id)).where.not(catalog_evidence: nil).select(:package_id)
  end

end
